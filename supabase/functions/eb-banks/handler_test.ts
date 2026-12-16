import { assertEquals } from "@std/assert";
import { createHandler } from "./handler.ts";
import type {
  EbHandler,
  RpcHandler,
} from "../_shared/testing/fake_supabase.ts";
import {
  ANNA,
  assertNothingSensitive,
  BRUNO,
  credentialsRpc,
  fakeProject,
  GLOBAL_APP_ID,
  JWT_ANNA,
  PUBLISHABLE_KEY,
  SECRET_KEY,
  SUPABASE_URL,
  testEnv,
} from "../_shared/testing/fake_supabase.ts";
import { json, testdata } from "../_shared/testing/fake_fetch.ts";
import { generateTestKeys, verifyJwt } from "../_shared/testing/rsa.ts";
import { capturedHandler } from "../_shared/testing/console.ts";

const annaKeys = await generateTestKeys();
const globalKeys = await generateTestKeys();
const aspsps = await testdata("aspsps.json");
const errors = await testdata("errors.json") as Record<string, unknown>;

const URL_ = `${SUPABASE_URL}/functions/v1/eb-banks`;
const AS_ANNA = {
  apikey: PUBLISHABLE_KEY,
  Authorization: `Bearer ${JWT_ANNA}`,
};

function setup(options: {
  eb?: Record<string, EbHandler>;
  rpc?: Record<string, RpcHandler>;
  env?: Record<string, string | undefined>;
} = {}) {
  const project = fakeProject({
    eb: { "GET /aspsps": () => json(aspsps), ...options.eb },
    rpc: {
      eb_get_credentials: credentialsRpc({
        [ANNA.userId]: { appId: ANNA.appId, keys: annaKeys },
      }),
      ...options.rpc,
    },
  });
  const { handler, lines } = capturedHandler(createHandler({
    env: testEnv(options.env),
    fetch: project.fetch,
  }));
  return { handler, project, lines };
}

function post(body: unknown, headers: Record<string, string> = AS_ANNA) {
  return new Request(URL_, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: JSON.stringify(body),
  });
}

Deno.test("user: the Italian banks of her application, sorted by name", async () => {
  const { handler, project, lines } = setup();
  const response = await handler(post({}));
  assertEquals(response.status, 200);
  assertEquals(response.headers.get("Cache-Control"), "no-store");
  const body = await response.json();
  assertEquals(body, {
    ok: true,
    banks: [
      {
        name: "Banca di Prova",
        country: "IT",
        logo: "https://example.com/logo/banca-di-prova.png",
        maximum_consent_validity: 7776000,
        beta: false,
      },
      {
        name: "Mock ASPSP",
        country: "IT",
        logo: "https://example.com/logo/mock-aspsp.png",
        maximum_consent_validity: 15552000,
        beta: false,
      },
    ],
  });
  const request = project.ebRequests[0]!;
  const url = new URL(request.url);
  assertEquals(url.pathname, "/aspsps");
  assertEquals(url.searchParams.get("country"), "IT");
  const token = request.headers.get("Authorization")!.slice("Bearer ".length);
  assertEquals(
    (await verifyJwt(token, annaKeys.publicKey)).header.kid,
    ANNA.appId,
  );
  assertNothingSensitive(lines, [
    ANNA.appId,
    ANNA.userId,
    JWT_ANNA,
    "Banca di Prova",
  ]);
});

Deno.test("banks that cannot be linked by a private person are left out", async () => {
  const { handler } = setup({
    eb: {
      "GET /aspsps": () =>
        json({
          aspsps: [
            {
              name: "Banca Aziende",
              country: "IT",
              psu_types: ["business"],
              maximum_consent_validity: 7776000,
            },
            {
              name: "Banca Breve",
              country: "IT",
              psu_types: ["personal"],
              maximum_consent_validity: 600,
            },
            {
              name: "Banca Senza Durata",
              country: "IT",
              psu_types: ["personal"],
            },
            {
              name: "",
              country: "IT",
              psu_types: ["personal"],
              maximum_consent_validity: 7776000,
            },
            {
              name: "Banca Estera",
              country: "FI",
              psu_types: ["personal"],
              maximum_consent_validity: 7776000,
            },
            {
              name: "Banca Beta",
              country: "IT",
              logo: "http://example.com/logo.png",
              psu_types: ["personal"],
              maximum_consent_validity: 7776000.5,
              beta: true,
            },
          ],
        }),
    },
  });
  const response = await handler(post({}));
  assertEquals(await response.json(), {
    ok: true,
    banks: [{
      name: "Banca Beta",
      country: "IT",
      logo: null,
      maximum_consent_validity: 7776000,
      beta: true,
    }],
  });
});

Deno.test("another country, for the Mock ASPSP of dev", async () => {
  const { handler, project } = setup({
    eb: { "GET /aspsps": () => json({ aspsps: [] }) },
  });
  const response = await handler(post({ aspsp_country: "FI" }));
  assertEquals(await response.json(), { ok: true, banks: [] });
  assertEquals(
    new URL(project.ebRequests[0]!.url).searchParams.get("country"),
    "FI",
  );

  const wrong = await setup().handler(post({ aspsp_country: "it" }));
  assertEquals(wrong.status, 400);
  assertEquals(await wrong.json(), { error: "invalid_request" });
});

Deno.test("without own credentials: the global application, else no_credentials", async () => {
  const withGlobal = setup({
    env: {
      EB_GLOBAL_APP_ID: GLOBAL_APP_ID,
      EB_GLOBAL_PRIVATE_KEY: globalKeys.pkcs8Pem,
    },
  });
  const ok = await withGlobal.handler(
    post({ member_id: BRUNO.memberId }, { apikey: SECRET_KEY }),
  );
  assertEquals(ok.status, 200);
  const token = withGlobal.project.ebRequests[0]!.headers.get("Authorization")!
    .slice(7);
  assertEquals(
    (await verifyJwt(token, globalKeys.publicKey)).header.kid,
    GLOBAL_APP_ID,
  );

  const without = setup();
  const refused = await without.handler(
    post({ member_id: BRUNO.memberId }, { apikey: SECRET_KEY }),
  );
  assertEquals(refused.status, 409);
  assertEquals(await refused.json(), { error: "no_credentials" });
  assertEquals(without.project.ebRequests.length, 0);
});

Deno.test("errors: credentials refused, Enable Banking down, caller, member", async () => {
  const refused = await setup({
    eb: { "GET /aspsps": () => json(errors.unauthorized, 401) },
  }).handler(post({}));
  assertEquals(refused.status, 502);
  assertEquals(await refused.json(), { error: "invalid_credentials" });

  const down = await setup({
    eb: { "GET /aspsps": () => json(errors.aspsp_error, 500) },
  }).handler(post({}));
  assertEquals(down.status, 502);
  assertEquals(await down.json(), { error: "bank_unavailable" });

  const anonymous = await setup().handler(
    post({}, { apikey: PUBLISHABLE_KEY }),
  );
  assertEquals(anonymous.status, 401);

  const named = await setup().handler(post({ member_id: BRUNO.memberId }));
  assertEquals(named.status, 400);
  assertEquals(await named.json(), { error: "invalid_request" });

  const former = await setup().handler(
    post({ member_id: "00000000-0000-4000-8000-0000000000e9" }, {
      apikey: SECRET_KEY,
    }),
  );
  assertEquals(former.status, 403);
  assertEquals(await former.json(), { error: "member_not_eligible" });
});

Deno.test("other methods: 405", async () => {
  const response = await setup().handler(new Request(URL_, { method: "GET" }));
  assertEquals(response.status, 405);
  assertEquals(response.headers.get("Allow"), "POST");
});
