import { assert, assertEquals, assertFalse } from "@std/assert";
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
  JWT_ANNA,
  pemPieces,
  PUBLISHABLE_KEY,
  SECRET_KEY,
  SUPABASE_URL,
  testEnv,
} from "../_shared/testing/fake_supabase.ts";
import { json, testdata } from "../_shared/testing/fake_fetch.ts";
import { armor, generateTestKeys, verifyJwt } from "../_shared/testing/rsa.ts";
import { capturedHandler } from "../_shared/testing/console.ts";

const keys = await generateTestKeys();
const aspsps = await testdata("aspsps.json");
const errors = await testdata("errors.json") as Record<string, unknown>;
const APP_ID = "00000000-0000-4000-8000-00000000d99d";
const URL_ = `${SUPABASE_URL}/functions/v1/eb-credentials`;

function setup(options: {
  eb?: Record<string, EbHandler>;
  rpc?: Record<string, RpcHandler>;
  env?: Record<string, string | undefined>;
  /** Credentials already saved, by user id. */
  current?: Record<string, { appId: string; keys: { pkcs8Pem: string } }>;
  /** Sessions of the own application, by user id. */
  sessions?: Record<string, string[]>;
  stopped?: number;
} = {}) {
  const saved: Record<string, unknown>[] = [];
  const deleted: Record<string, unknown>[] = [];
  const project = fakeProject({
    eb: {
      "GET /aspsps": () => json(aspsps),
      ...options.eb,
    },
    rpc: {
      eb_get_credentials: credentialsRpc(options.current ?? {}),
      eb_credential_sessions: (args) =>
        (options.sessions?.[String(args.user_id)] ?? []).map((session_id) => ({
          session_id,
        })),
      eb_save_credentials: (args) => {
        saved.push(args);
        return options.stopped ?? 0;
      },
      eb_delete_credentials: (args) => {
        deleted.push(args);
        return options.current?.[String(args.user_id)] !== undefined;
      },
      ...options.rpc,
    },
  });
  const { handler, lines } = capturedHandler(createHandler({
    env: testEnv(options.env),
    fetch: project.fetch,
  }));
  return { handler, project, saved, deleted, lines };
}

function post(body: unknown, headers: Record<string, string> = {
  apikey: SECRET_KEY,
}, method = "POST") {
  return new Request(URL_, {
    method,
    headers: { "Content-Type": "application/json", ...headers },
    body: JSON.stringify(body),
  });
}

const valid = {
  member_id: ANNA.memberId,
  app_id: APP_ID,
  private_key: keys.pkcs8Pem,
};

/** Nothing of the key, the IDs or the secrets in the logs or the body. */
function assertClean(lines: string[], body: unknown) {
  assertNothingSensitive([...lines, JSON.stringify(body)], [
    ...pemPieces(keys.pkcs8Pem),
    APP_ID,
    ANNA.memberId,
    ANNA.userId,
    SECRET_KEY,
    PUBLISHABLE_KEY,
    JWT_ANNA,
  ]);
}

Deno.test("service: a valid key is proved, then saved for the person", async () => {
  const { handler, project, saved, lines } = setup();
  const response = await handler(post(valid));
  assertEquals(response.status, 200);
  assertEquals(response.headers.get("Cache-Control"), "no-store");
  const body = await response.json();
  assertEquals(body, { ok: true, connections_stopped: 0 });

  const ebRequest = project.ebRequests[0]!;
  assertEquals(new URL(ebRequest.url).pathname, "/aspsps");
  const token = ebRequest.headers.get("Authorization")!.slice("Bearer ".length);
  const { header } = await verifyJwt(token, keys.publicKey);
  assertEquals(header.kid, APP_ID);

  assertEquals(saved, [{
    user_id: ANNA.userId,
    app_id: APP_ID,
    private_key: keys.pkcs8Pem,
  }]);
  assertEquals(
    project.rpcCalls.map((call) => [call.name, call.apikey]),
    [
      ["eb_service_member", SECRET_KEY],
      ["eb_get_credentials", SECRET_KEY],
      ["eb_save_credentials", SECRET_KEY],
    ],
  );
  assertClean(lines, body);
  assert(lines.length > 0);
});

Deno.test("user: the member comes from the JWT, never from the body", async () => {
  const { handler, saved } = setup();
  const response = await handler(post(
    { app_id: APP_ID, private_key: keys.pkcs8Pem },
    { apikey: PUBLISHABLE_KEY, Authorization: `Bearer ${JWT_ANNA}` },
  ));
  assertEquals(response.status, 200);
  assertEquals(saved[0]?.user_id, ANNA.userId);

  const other = setup();
  const refused = await other.handler(post(
    { ...valid, member_id: BRUNO.memberId },
    { apikey: PUBLISHABLE_KEY, Authorization: `Bearer ${JWT_ANNA}` },
  ));
  assertEquals(refused.status, 400);
  assertEquals(await refused.json(), { error: "invalid_request" });
  assertEquals(other.saved, []);
});

Deno.test("a key refused by Enable Banking saves nothing", async () => {
  const { handler, saved, lines } = setup({
    eb: { "GET /aspsps": () => json(errors.unauthorized, 401) },
  });
  const response = await handler(post(valid));
  assertEquals(response.status, 400);
  const body = await response.json();
  assertEquals(body, { error: "invalid_credentials" });
  assertEquals(saved, []);
  assertClean(lines, body);
});

Deno.test("a PEM that is not a usable key saves nothing and calls nobody", async () => {
  const { handler, project, saved, lines } = setup();
  // Base64 of three zero bytes: a PEM block that holds no key.
  const broken = armor("PRIVATE KEY", "AAAA");
  const response = await handler(post({ ...valid, private_key: broken }));
  assertEquals(response.status, 400);
  assertEquals(await response.json(), { error: "invalid_credentials" });
  assertEquals(project.ebRequests.length, 0);
  assertEquals(saved, []);
  assertNothingSensitive(lines, ["PRIVATE KEY", APP_ID]);
});

Deno.test("wrong shapes are invalid requests", async () => {
  const cases: unknown[] = [
    { ...valid, app_id: " " },
    { ...valid, app_id: 12 },
    { ...valid, app_id: "a".repeat(201) },
    { ...valid, private_key: "chiave-di-prova" },
    { ...valid, private_key: undefined },
    { ...valid, private_key: `${keys.pkcs8Pem}${"a".repeat(16 * 1024)}` },
    { ...valid, member_id: "anna" },
    { app_id: APP_ID, private_key: keys.pkcs8Pem },
    [valid],
  ];
  for (const body of cases) {
    const { handler, project, saved } = setup();
    const response = await handler(post(body));
    assertEquals(response.status, 400);
    assertEquals(await response.json(), { error: "invalid_request" });
    assertEquals(project.ebRequests.length, 0);
    assertEquals(saved, []);
  }
});

Deno.test("Enable Banking unavailable: 502 with the code, nothing saved", async () => {
  const { handler, saved } = setup({
    eb: { "GET /aspsps": () => json(errors.aspsp_error, 500) },
  });
  const response = await handler(post(valid));
  assertEquals(response.status, 502);
  assertEquals(await response.json(), { error: "bank_unavailable" });
  assertEquals(saved, []);
});

Deno.test("a member not eligible is refused before any check", async () => {
  const { handler, project } = setup();
  const response = await handler(
    post({ ...valid, member_id: "00000000-0000-4000-8000-0000000000e9" }),
  );
  assertEquals(response.status, 403);
  assertEquals(await response.json(), { error: "member_not_eligible" });
  assertEquals(project.ebRequests.length, 0);
});

Deno.test("no credentials of the caller: 401", async () => {
  const { handler, project } = setup();
  const response = await handler(post(valid, { apikey: "chiave-sbagliata" }));
  assertEquals(response.status, 401);
  assertEquals(await response.json(), { error: "unauthorized" });
  assertEquals(project.rpcCalls.length, 0);
});

Deno.test("a missing variable is internal, without its name", async () => {
  for (
    const missing of [
      "SUPABASE_URL",
      "SUPABASE_SECRET_KEYS",
      "SUPABASE_PUBLISHABLE_KEYS",
    ]
  ) {
    const { handler, lines } = setup({ env: { [missing]: undefined } });
    const response = await handler(post(valid));
    assertEquals(response.status, 500);
    const text = await response.text();
    assertEquals(JSON.parse(text), { error: "internal" });
    assertNothingSensitive([text, ...lines], [missing]);
  }
  const { handler } = setup({ env: { SUPABASE_SECRET_KEYS: "non json" } });
  assertEquals((await handler(post(valid))).status, 500);
});

Deno.test("other methods: 405", async () => {
  const { handler } = setup();
  const response = await handler(new Request(URL_, { method: "GET" }));
  assertEquals(response.status, 405);
  assertEquals(response.headers.get("Allow"), "POST, DELETE");
  assertEquals(await response.json(), { error: "method_not_allowed" });
});

// Replacement and deletion (iteration 7, it7-4 and it7-5).

const oldKeys = await generateTestKeys();
const OLD_APP_ID = "00000000-0000-4000-8000-00000000d00d";
const SESSIONS = ["sessione-di-prova-1", "sessione-di-prova-2"];
const AS_ANNA = {
  apikey: PUBLISHABLE_KEY,
  Authorization: `Bearer ${JWT_ANNA}`,
};

/** The DELETE /sessions requests: session and `kid` of their JWT. */
async function revocations(requests: Request[]) {
  const found: [string, string][] = [];
  for (const request of requests) {
    if (request.method !== "DELETE") continue;
    const token = request.headers.get("Authorization")!.slice("Bearer ".length);
    const { header } = await verifyJwt(token, oldKeys.publicKey);
    found.push([
      decodeURIComponent(new URL(request.url).pathname.split("/").pop()!),
      String(header.kid),
    ]);
  }
  return found;
}

Deno.test("another application: old sessions revoked with the old key, then saved", async () => {
  const { handler, project, saved, lines } = setup({
    eb: {
      "DELETE /sessions/sessione-di-prova-1": () => json({ message: "OK" }),
      "DELETE /sessions/sessione-di-prova-2": () => json({ message: "OK" }),
    },
    current: { [ANNA.userId]: { appId: OLD_APP_ID, keys: oldKeys } },
    sessions: { [ANNA.userId]: SESSIONS },
    stopped: 2,
  });
  const response = await handler(post(
    { app_id: APP_ID, private_key: keys.pkcs8Pem },
    AS_ANNA,
  ));
  assertEquals(response.status, 200);
  const body = await response.json();
  assertEquals(body, { ok: true, connections_stopped: 2 });
  assertEquals(await revocations(project.ebRequests), [
    ["sessione-di-prova-1", OLD_APP_ID],
    ["sessione-di-prova-2", OLD_APP_ID],
  ]);
  assertEquals(saved.length, 1);
  assertEquals(saved[0]?.app_id, APP_ID);
  assertClean(lines, body);
  assertNothingSensitive(lines, [
    ...SESSIONS,
    OLD_APP_ID,
    ...pemPieces(oldKeys.pkcs8Pem),
  ]);
});

Deno.test("the same application with a new key revokes nothing", async () => {
  const { handler, project, saved } = setup({
    current: { [ANNA.userId]: { appId: APP_ID, keys: oldKeys } },
    sessions: { [ANNA.userId]: SESSIONS },
  });
  const response = await handler(post(
    { app_id: APP_ID, private_key: keys.pkcs8Pem },
    AS_ANNA,
  ));
  assertEquals(response.status, 200);
  assertEquals(project.ebRequests.map((r) => r.method), ["GET"]);
  assertFalse(
    project.rpcCalls.some((c) => c.name === "eb_credential_sessions"),
  );
  assertEquals(saved.length, 1);
});

Deno.test("a revocation that fails leaves its code in the log and saves anyway", async () => {
  const { handler, project, saved, lines } = setup({
    eb: {
      "DELETE /sessions/sessione-di-prova-1": () =>
        json(errors.aspsp_error, 500),
      "DELETE /sessions/sessione-di-prova-2": () => json({ message: "OK" }),
    },
    current: { [ANNA.userId]: { appId: OLD_APP_ID, keys: oldKeys } },
    sessions: { [ANNA.userId]: SESSIONS },
  });
  const response = await handler(post(
    { app_id: APP_ID, private_key: keys.pkcs8Pem },
    AS_ANNA,
  ));
  assertEquals(response.status, 200);
  assertEquals((await revocations(project.ebRequests)).length, 2);
  assertEquals(saved.length, 1);
  assert(
    lines.some((line) =>
      line.includes("revoke") && line.includes("bank_unavailable")
    ),
  );
  assertNothingSensitive(lines, SESSIONS);
});

Deno.test("delete: sessions revoked with the current key, then deleted", async () => {
  const { handler, project, deleted, saved, lines } = setup({
    eb: {
      "DELETE /sessions/sessione-di-prova-1": () => json({ message: "OK" }),
      "DELETE /sessions/sessione-di-prova-2": () =>
        new Response("", { status: 200 }),
    },
    current: { [ANNA.userId]: { appId: OLD_APP_ID, keys: oldKeys } },
    sessions: { [ANNA.userId]: SESSIONS },
  });
  const response = await handler(post({}, AS_ANNA, "DELETE"));
  assertEquals(response.status, 200);
  assertEquals(response.headers.get("Cache-Control"), "no-store");
  const body = await response.json();
  assertEquals(body, { ok: true, deleted: true });
  assertEquals(await revocations(project.ebRequests), [
    ["sessione-di-prova-1", OLD_APP_ID],
    ["sessione-di-prova-2", OLD_APP_ID],
  ]);
  assertEquals(deleted, [{ user_id: ANNA.userId }]);
  assertEquals(saved, []);
  assertNothingSensitive([...lines, JSON.stringify(body)], [
    ...SESSIONS,
    OLD_APP_ID,
    ANNA.userId,
    JWT_ANNA,
    ...pemPieces(oldKeys.pkcs8Pem),
  ]);
});

Deno.test("delete without credentials: nothing to revoke, deleted false", async () => {
  const { handler, project, deleted } = setup();
  const response = await handler(post({}, AS_ANNA, "DELETE"));
  assertEquals(response.status, 200);
  assertEquals(await response.json(), { ok: true, deleted: false });
  assertEquals(project.ebRequests.length, 0);
  assertEquals(deleted, [{ user_id: ANNA.userId }]);
});

Deno.test("delete: the service names the member, a user never does", async () => {
  const service = setup({
    current: { [BRUNO.userId]: { appId: OLD_APP_ID, keys: oldKeys } },
  });
  const ok = await service.handler(
    post({ member_id: BRUNO.memberId }, { apikey: SECRET_KEY }, "DELETE"),
  );
  assertEquals(ok.status, 200);
  assertEquals(service.deleted, [{ user_id: BRUNO.userId }]);

  const user = setup();
  const refused = await user.handler(
    post({ member_id: BRUNO.memberId }, AS_ANNA, "DELETE"),
  );
  assertEquals(refused.status, 400);
  assertEquals(await refused.json(), { error: "invalid_request" });
  assertEquals(user.deleted, []);

  const anonymous = setup();
  const unauthorized = await anonymous.handler(
    post({}, { apikey: PUBLISHABLE_KEY }, "DELETE"),
  );
  assertEquals(unauthorized.status, 401);
  assertEquals(anonymous.deleted, []);
});

Deno.test("delete: a database failure is internal and keeps nothing secret", async () => {
  const { handler, lines } = setup({
    rpc: { eb_delete_credentials: () => new Response("{}", { status: 500 }) },
  });
  const response = await handler(post({}, AS_ANNA, "DELETE"));
  assertEquals(response.status, 500);
  assertEquals(await response.json(), { error: "internal" });
  assertNothingSensitive(lines, [ANNA.userId, JWT_ANNA]);
});
