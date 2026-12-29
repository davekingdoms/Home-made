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
import { FCM_URL, GOOGLE_TOKEN_URL, messageOf } from "./fcm.ts";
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
    data: { link: "/finance/transactions?view=inbox" },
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

Deno.test("texts: what the other members do", () => {
  const transaction = "00000000-0000-4000-8000-0000000000a1";
  const cases: [string, Record<string, unknown>, string, string][] = [
    [
      "share_added",
      { cents: 4120, payee: "Bar Finto", transaction },
      "Anna ti ha aggiunto a una spesa: Bar Finto, tua quota 41,20 €",
      `/finance/transactions/${transaction}`,
    ],
    [
      "share_added",
      { cents: 123450, income: true, transaction },
      "Anna ti ha aggiunto a un'entrata: tua quota 1.234,50 €",
      `/finance/transactions/${transaction}`,
    ],
    [
      "share_added",
      { count: 12 },
      "Anna ti ha aggiunto a 12 spese.",
      "/finance/transactions",
    ],
    [
      "share_added",
      { count: 2, mixed: true },
      "Anna ti ha aggiunto a 2 movimenti.",
      "/finance/transactions",
    ],
    [
      "share_removed",
      { date: "2031-11-18" },
      "Anna ti ha tolto da una spesa del 18 nov.",
      "/finance/transactions",
    ],
    [
      "share_removed",
      { date: "2031-11-08" },
      "Anna ti ha tolto da una spesa dell'8 nov.",
      "/finance/transactions",
    ],
    [
      "share_changed",
      { cents: 3000, payee: "Bar Finto", transaction },
      "Anna ha cambiato la tua quota di Bar Finto: ora 30,00 €",
      `/finance/transactions/${transaction}`,
    ],
    [
      "expense_entered",
      { cents: 5890, payee: "Tende Finte", transaction },
      "Anna ha inserito una tua spesa: Tende Finte, 58,90 €",
      `/finance/transactions/${transaction}`,
    ],
    [
      "settlement_paid",
      { cents: 5000 },
      "Anna ha segnato un pagamento a te: 50,00 €",
      "/finance/summary/balances",
    ],
    [
      "settlement_received",
      { cents: 5000 },
      "Anna ha segnato come ricevuto il tuo pagamento di 50,00 €",
      "/finance/summary/balances",
    ],
    [
      "settlement_changed",
      { cents: 4500, date: "2031-01-03" },
      "Anna ha modificato il pagamento del 3 gen: ora 45,00 €",
      "/finance/summary/balances",
    ],
    [
      "settlement_changed",
      { cents: 4500, date: "2031-01-03", new_date: "2031-01-05" },
      "Anna ha modificato il pagamento del 3 gen: ora 45,00 €, 5 gen",
      "/finance/summary/balances",
    ],
    [
      "settlement_deleted",
      { cents: 5000, date: "2031-01-03" },
      "Anna ha eliminato il pagamento di 50,00 € del 3 gen.",
      "/finance/summary/balances",
    ],
    [
      "settlement_cancelled",
      { cents: 2000, date: "2031-01-03", transaction },
      "Anna ha indicato che il pagamento di 20,00 € del 3 gen non era un conguaglio. Classificalo di nuovo.",
      `/finance/transactions/${transaction}`,
    ],
    [
      "initial_balance_set",
      { cents: -15240 },
      "Anna ha inserito il saldo iniziale: il tuo è −152,40 €",
      "/finance/summary/balances",
    ],
    [
      "initial_balance_none",
      { cents: 0 },
      "Anna ha indicato che non c'è nessun saldo da riportare.",
      "/finance/summary/balances",
    ],
    [
      "member_joined",
      {},
      "Anna ora fa parte della casa. Le quote predefinite sono uguali per tutti.",
      "/settings/shares",
    ],
    [
      "member_left",
      {},
      "Anna ha lasciato la casa.",
      "/settings/household",
    ],
    [
      "default_shares_changed",
      { date: "2031-02-01" },
      "Anna ha cambiato le quote predefinite dal 1° feb.",
      "/settings/shares",
    ],
    [
      "household_renamed",
      { name: "Casa nuova" },
      "Anna ha rinominato la casa in «Casa nuova».",
      "/settings/household",
    ],
    [
      "category_renamed",
      { name: "Film", old_name: "Cinema" },
      "Anna ha rinominato «Cinema» in «Film».",
      "/settings/finance/categories",
    ],
    [
      "category_shared",
      { name: "Film" },
      "Anna ha reso condivisa «Film».",
      "/settings/finance/categories",
    ],
    [
      "tag_merged",
      { name: "mare", into: "vacanze" },
      "Anna ha unito il tag «mare» in «vacanze».",
      "/settings/finance/tags",
    ],
    [
      "tag_archived",
      { count: 3 },
      "Anna ha archiviato 3 tag.",
      "/settings/finance/tags",
    ],
  ];
  for (const [kind, data, body, link] of cases) {
    const text = textOf(kind, { actor: "Anna", count: 1, ...data });
    assertEquals([text?.body, text?.link], [body, link]);
  }
  assertEquals(textOf("share_added", { actor: "Anna", count: 1 }), null);
  assertEquals(textOf("altro", { actor: "Anna", count: 1 }), null);
});

Deno.test("texts: the consents of the banks", () => {
  const body = (kind: string, days?: number) =>
    textOf(kind, { bank: "Banca Finta", days })?.body;
  assertEquals(
    body("consent_expiring", 7),
    "Il consenso di Banca Finta scade tra 7 giorni. Rinnovalo per continuare a ricevere i movimenti.",
  );
  assertEquals(
    body("consent_expiring", 1),
    "Il consenso di Banca Finta scade domani. Rinnovalo per continuare a ricevere i movimenti.",
  );
  assertEquals(
    body("consent_expired"),
    "Il consenso di Banca Finta è scaduto: i movimenti non arrivano più.",
  );
});

Deno.test("texts: the analysis and the piggy banks", () => {
  assertEquals(textOf("month_closed", { month: "2031-09" }), {
    title: "Settembre è chiuso",
    body: "Guarda quanto hai speso e in cosa.",
    channel: "month",
    link: "/finance/analytics?month=2031-09&view=personal",
  });
  assertEquals(textOf("month_closed", { month: "2031-13" }), null);
  assertEquals(textOf("month_closed", {}), null);

  const above = (...names: string[]) =>
    textOf("spending_above", { categories: names.map((name) => ({ name })) });
  assertEquals(above("Cibo"), {
    title: "Categoria sopra il solito",
    body: "«Cibo» ha già superato la tua media mensile.",
    channel: "spending",
    link: "/finance/analytics?view=personal",
  });
  assertEquals(
    above("Cibo", "Casa", "Viaggi")?.body,
    "«Cibo», «Casa» e «Viaggi» hanno già superato la tua media mensile.",
  );
  assertEquals(
    above("Cibo", "Casa", "Viaggi", "Salute")?.body,
    "4 categorie hanno già superato la tua media mensile.",
  );
  assertEquals(above(), null);
  assertEquals(textOf("spending_above", { categories: [{}] }), null);

  const bank = "00000000-0000-4000-8000-0000000000b1";
  assertEquals(
    textOf("piggy_bank_added", {
      actor: "Bruno",
      count: 1,
      name: "Vacanze",
      piggy_bank: bank,
    }),
    {
      title: "Salvadanai",
      body: "Bruno ti ha aggiunto al salvadanaio «Vacanze».",
      channel: "shared",
      link: `/finance/summary/savings/${bank}`,
    },
  );
  const more = textOf("piggy_bank_added", { actor: "Bruno", count: 2 });
  assertEquals(
    [more?.body, more?.link],
    ["Bruno ti ha aggiunto a 2 salvadanai.", "/finance/summary/savings"],
  );
});

Deno.test("texts: the reminders of the animals", () => {
  const pet = "00000000-0000-4000-8000-0000000000e1";
  const one = (days: number, time?: string) =>
    textOf("pet_reminders", {
      date: "2031-05-10",
      count: 1,
      pet,
      pet_name: "Micia",
      name: "Vaccino annuale",
      days,
      ...(time === undefined ? {} : { time }),
    });
  assertEquals(one(3, "10:30"), {
    title: "Animali",
    body: "Micia: Vaccino annuale, tra 3 giorni.",
    channel: "pets",
    link: `/pets/${pet}`,
  });
  assertEquals(one(1)?.body, "Micia: Vaccino annuale, domani.");
  assertEquals(
    one(0, "10:30")?.body,
    "Micia: Vaccino annuale, oggi alle 10:30.",
  );

  const more = (count: number, today: number) =>
    textOf("pet_reminders", { date: "2031-05-10", count, today });
  assertEquals(more(2, 2), {
    title: "Animali",
    body: "2 promemoria per oggi.",
    channel: "pets",
    link: "/pets",
  });
  assertEquals(more(2, 0)?.body, "2 promemoria nei prossimi giorni.");
  assertEquals(
    more(3, 1)?.body,
    "1 promemoria per oggi, 2 nei prossimi giorni.",
  );
  assertEquals(textOf("pet_reminders", { count: 1 }), null);
  assertEquals(textOf("pet_reminders", { count: 2 }), null);
  assertEquals(textOf("pet_reminders", {}), null);
});

Deno.test("texts: the doses of the medicines, worth two hours", () => {
  const one = (more: Record<string, unknown> = {}) =>
    textOf("pet_doses", {
      slot: "2031-05-10 08:00:00",
      count: 1,
      pet: "00000000-0000-4000-8000-0000000000e1",
      pet_name: "Micia",
      name: "Sciroppo Finto",
      ...more,
    });
  assertEquals(one({ dose: "5 ml" }), {
    title: "Animali",
    body: "Micia: Sciroppo Finto, 5 ml, alle 08:00.",
    channel: "pets",
    link: "/pets",
    ttl: 7200,
  });
  assertEquals(one()?.body, "Micia: Sciroppo Finto, alle 08:00.");
  assertEquals(messageOf("token-uno", one()!).android.ttl, "7200s");
  assertEquals(
    textOf("pet_doses", { slot: "2031-05-10 08:00:00", count: 2 })?.body,
    "2 medicine da dare alle 08:00.",
  );
  assertEquals(textOf("pet_doses", { count: 2 }), null);
  assertEquals(textOf("pet_doses", { count: 1, name: "Sciroppo" }), null);
});
