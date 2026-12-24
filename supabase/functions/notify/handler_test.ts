import { assertEquals } from "@std/assert";
import type { LogEntry } from "../_shared/log.ts";
import {
  assertNothingSensitive,
  fakeProject,
  SECRET_KEY,
  SUPABASE_URL,
  testEnv,
} from "../_shared/testing/fake_supabase.ts";
import { json } from "../_shared/testing/fake_fetch.ts";
import { generateTestKeys, verifyJwt } from "../_shared/testing/rsa.ts";
import { FCM_URL, GOOGLE_TOKEN_URL } from "./fcm.ts";
import { createHandler } from "./handler.ts";
import { textOf } from "./texts.ts";

const URL_ = `${SUPABASE_URL}/functions/v1/notify`;
const T0 = Date.parse("2031-03-01T07:35:00Z");
const PROJECT = "progetto-di-prova";
const EMAIL = "invio@progetto-di-prova.example.com";
const JOB_SECRET = "segreto-dei-job-di-prova";
const keys = await generateTestKeys();

const MOVEMENTS = {
  id: "00000000-0000-4000-8000-0000000000e1",
  kind: "new_movements",
  data: { count: 5 },
  devices: [
    { id: "00000000-0000-4000-8000-0000000000d1", token: "token-uno" },
    { id: "00000000-0000-4000-8000-0000000000d2", token: "token-due" },
  ],
};

function setup(options: {
  claimed?: unknown[];
  send?: (token: string) => Response;
  signIn?: () => Response;
  account?: string;
  waitUntil?: (promise: Promise<unknown>) => void;
} = {}) {
  const project = fakeProject({
    rpc: {
      sync_secret_matches: ({ secret }) => secret === JOB_SECRET,
      claim_notifications: () => options.claimed ?? [MOVEMENTS],
      finish_notification: () => null,
    },
  });
  const messages: Record<string, unknown>[] = [];
  const assertions: string[] = [];
  const logs: LogEntry[] = [];
  const fetch: typeof globalThis.fetch = async (input, init) => {
    const request = new Request(input, init);
    if (request.url === GOOGLE_TOKEN_URL) {
      assertions.push(
        new URLSearchParams(await request.text()).get("assertion") ?? "",
      );
      return options.signIn?.() ?? json({ access_token: "accesso-di-prova" });
    }
    if (request.url === `${FCM_URL}/${PROJECT}/messages:send`) {
      assertEquals(
        request.headers.get("Authorization"),
        "Bearer accesso-di-prova",
      );
      const { message } = await request.json();
      messages.push(message);
      return options.send?.(message.fid) ?? json({ name: "ok" });
    }
    return project.fetch(request);
  };
  const env = testEnv({
    FCM_SERVICE_ACCOUNT: options.account ?? JSON.stringify({
      project_id: PROJECT,
      client_email: EMAIL,
      private_key: keys.pkcs8Pem,
    }),
  });
  const handler = createHandler({
    env,
    fetch,
    now: () => T0,
    waitUntil: options.waitUntil,
    log: (entry) => logs.push(entry),
  });
  const call = (headers: Record<string, string> = { apikey: SECRET_KEY }) =>
    handler(new Request(URL_, { method: "POST", headers, body: "{}" }));
  const finished = () =>
    project.rpcCalls.filter((one) => one.name === "finish_notification")
      .map((one) => one.args);
  return { call, messages, assertions, logs, finished, project };
}

const unregistered = () =>
  json({ error: { details: [{ errorCode: "UNREGISTERED" }] } }, 404);

Deno.test("notify: one message for each device, then sent", async () => {
  const { call, messages, assertions, logs, finished } = setup();
  const response = await call();
  assertEquals(response.status, 200);
  assertEquals((await response.json()).sent, 1);
  assertEquals(messages.map((one) => one.fid), ["token-uno", "token-due"]);
  assertEquals(messages[0], {
    fid: "token-uno",
    notification: {
      title: "5 nuovi movimenti",
      body: "Tocca per classificarli.",
    },
    data: { link: "/finance/transactions" },
    android: {
      priority: "HIGH",
      ttl: "86400s",
      notification: { channel_id: "movements", visibility: "PRIVATE" },
    },
  });
  assertEquals(finished(), [{
    notification_id: MOVEMENTS.id,
    status: "sent",
    dead_devices: [],
  }]);
  const { payload } = await verifyJwt(assertions[0]!, keys.publicKey);
  assertEquals(payload.iss, EMAIL);
  assertEquals(payload.exp, T0 / 1000 + 3600);
  assertNothingSensitive([JSON.stringify(logs)], [
    "token-uno",
    EMAIL,
    PROJECT,
    "nuovi movimenti",
    "accesso-di-prova",
  ]);
});

Deno.test("notify: on the platform it answers before sending", async () => {
  const pending: Promise<unknown>[] = [];
  const { call, finished } = setup({
    waitUntil: (promise) => pending.push(promise),
  });
  assertEquals((await call()).status, 202);
  await Promise.all(pending);
  assertEquals(finished()[0]?.status, "sent");
});

Deno.test("notify: a token FCM no longer knows is removed", async () => {
  const { call, finished } = setup({
    send: (token) =>
      token === "token-uno" ? unregistered() : json({ name: "ok" }),
  });
  await call();
  assertEquals(finished()[0]?.status, "sent");
  assertEquals(finished()[0]?.dead_devices, [MOVEMENTS.devices[0]]);
});

Deno.test("notify: only dead tokens, no device", async () => {
  const { call, finished } = setup({ send: unregistered });
  await call();
  assertEquals(finished()[0]?.status, "no_device");
});

Deno.test("notify: FCM unavailable, it stays in the queue", async () => {
  const { call, finished, logs } = setup({
    send: () => json({ error: {} }, 503),
  });
  assertEquals((await (await call()).json()).waiting, 1);
  assertEquals(
    logs.filter((one) => one.step === "send").map((one) => one.code),
    [
      "fcm_503",
      "fcm_503",
    ],
  );
  assertEquals(finished(), []);
});

Deno.test("notify: a person without devices", async () => {
  const { call, messages, finished } = setup({
    claimed: [{ ...MOVEMENTS, devices: [] }],
  });
  await call();
  assertEquals(messages, []);
  assertEquals(finished()[0]?.status, "no_device");
});

Deno.test("notify: a kind it does not know fails", async () => {
  const { call, messages, finished } = setup({
    claimed: [{ ...MOVEMENTS, kind: "other" }],
  });
  await call();
  assertEquals(messages, []);
  assertEquals(finished()[0]?.status, "failed");
});

Deno.test("notify: without the key nothing is claimed", async () => {
  const { call, project } = setup({ account: "{}" });
  const response = await call();
  assertEquals(response.status, 500);
  assertEquals(await response.json(), { error: "fcm_not_configured" });
  assertEquals(project.rpcCalls, []);
});

Deno.test("notify: Google refuses the key", async () => {
  const { call, project } = setup({
    signIn: () => json({ error: "invalid_grant" }, 400),
  });
  assertEquals((await call()).status, 502);
  // Nothing claimed: no attempt is spent.
  assertEquals(project.rpcCalls, []);
});

Deno.test("notify: only the jobs and the service", async () => {
  const { call } = setup();
  assertEquals((await call({ "x-sync-secret": JOB_SECRET })).status, 200);
  assertEquals((await call({ "x-sync-secret": "altro" })).status, 401);
  assertEquals((await call({})).status, 401);
});

Deno.test("texts: one movement, a new version", () => {
  assertEquals(
    textOf("new_movements", { count: 1 })?.title,
    "1 nuovo movimento",
  );
  assertEquals(textOf("new_movements", { count: 0 }), null);
  assertEquals(
    textOf("app_release", {
      version: "0.7.0",
      url: "https://example.com/app",
    }),
    {
      title: "Nuova versione di Home-made",
      body: "La versione 0.7.0 è pronta da installare.",
      channel: "updates",
      link: "https://example.com/app",
    },
  );
});
