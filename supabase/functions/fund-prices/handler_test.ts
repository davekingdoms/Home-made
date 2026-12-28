import { assertEquals } from "@std/assert";
import type { LogEntry } from "../_shared/log.ts";
import {
  assertNothingSensitive,
  fakeProject,
  JWT_ANNA,
  pgError,
  type RpcHandler,
  SECRET_KEY,
  SUPABASE_URL,
  testEnv,
} from "../_shared/testing/fake_supabase.ts";
import {
  dateOf,
  fundUrl,
  isinOf,
  priceOf,
  QUOTES_URL,
  quotesOf,
} from "./euromobiliare.ts";
import { createHandler } from "./handler.ts";

const URL_ = `${SUPABASE_URL}/functions/v1/fund-prices`;
const JOB_SECRET = "segreto-dei-job-di-prova";
const F1 = "00000000-0000-4000-8000-0000000000f1";
const F2 = "00000000-0000-4000-8000-0000000000f2";
const ISIN = "ZZ0000000016";

/** A row as the site writes it, with invented values. */
const row = (ref: string, name: string, price: string, date: string) =>
  `<tr>\r\n  <td>\r\n    <a href="/it/fondo/${ref}" target="_self" title="${name}">${name}</a>\r\n  </td>
  <td>   </td>\r\n  <td>\r\n   ${price} &#x20AC;\r\n   </td>
  <td class="hidden-xs">\r\n ${date}\r\n </td>
  <td><img src="/icons/arrow.png" alt="valore invariato" /></td>\r\n</tr>`;

const table = (...rows: string[]) =>
  `<!DOCTYPE html><html><body><a href="/it/fondo/fondo-in-evidenza">Fondo</a>
  <table><thead><tr><th class="header">Prodotto</th><th>&nbsp;</th></tr></thead>
  <tbody>${rows.join("\n")}</tbody></table></body></html>`;

const fundPage = (isin: string) =>
  `<html><table><tr><td>ISIN al portatore</td> <td>${isin}</td></tr></table></html>`;

const PAGE = table(
  row(
    "fondo-esempio-azioni-a",
    "Fondo Esempio Azioni A",
    "8,4200",
    "11/02/2031",
  ),
  row(
    "fondo-esempio-azioni-d",
    "Fondo Esempio Azioni D",
    "7,1000",
    "11/02/2031",
  ),
  row("altro-fondo", "Altro Prodotto", "1.234,5600", "10/02/2031"),
);

const PAGES: Record<string, string> = {
  [QUOTES_URL]: PAGE,
  [fundUrl("fondo-esempio-azioni-a")]: fundPage(ISIN),
  [fundUrl("fondo-esempio-azioni-d")]: fundPage("ZZ0000000024"),
};

function setup(options: {
  pages?: Record<string, string>;
  rpc?: Record<string, RpcHandler>;
  waitUntil?: (promise: Promise<unknown>) => void;
} = {}) {
  const project = fakeProject({
    rpc: {
      sync_secret_matches: ({ secret }) => secret === JOB_SECRET,
      auto_prices_to_read: () => [
        {
          investment_id: F1,
          source: "euromobiliare",
          source_ref: "fondo-esempio-azioni-a",
        },
        { investment_id: F2, source: "euromobiliare", source_ref: "sparito" },
      ],
      record_auto_price: ({ error }) => error === null ? "saved" : "failed",
      auto_price_request: () => ({ name: "Esempio Azioni cl. A", isin: ISIN }),
      start_auto_price: () => "saved",
      ...options.rpc,
    },
  });
  const opened: string[] = [];
  const logs: LogEntry[] = [];
  const fetch: typeof globalThis.fetch = (input, init) => {
    const request = new Request(input, init);
    if (request.url.startsWith(SUPABASE_URL)) return project.fetch(request);
    opened.push(request.url);
    const text = (options.pages ?? PAGES)[request.url];
    return Promise.resolve(
      new Response(text ?? "Not found", { status: text ? 200 : 404 }),
    );
  };
  const handler = createHandler({
    env: testEnv(),
    fetch,
    waitUntil: options.waitUntil,
    log: (entry) => logs.push(entry),
  });
  const call = (headers: Record<string, string>, body: unknown = {}) =>
    handler(
      new Request(URL_, {
        method: "POST",
        headers,
        body: JSON.stringify(body),
      }),
    );
  const job = () => call({ "x-sync-secret": JOB_SECRET });
  const start = (body: unknown = { investment_id: F1 }) =>
    call({ Authorization: `Bearer ${JWT_ANNA}` }, body);
  const args = (name: string) =>
    project.rpcCalls.filter((one) => one.name === name).map((one) => one.args);
  return { handler, call, job, start, opened, logs, args, project };
}

Deno.test("fund-prices: the rows of the page", () => {
  assertEquals(quotesOf(PAGE).get("fondo-esempio-azioni-a"), {
    ref: "fondo-esempio-azioni-a",
    name: "Fondo Esempio Azioni A",
    date: "2031-02-11",
    price: 8420000,
  });
  assertEquals(quotesOf(PAGE).get("altro-fondo")?.price, 1234560000);
  assertEquals(quotesOf(PAGE).size, 3);
  assertEquals(quotesOf("<html>Accesso negato</html>").size, 0);
});

Deno.test("fund-prices: a row that is not sure is left out", () => {
  const same = row("doppio", "Doppio", "1,0000", "11/02/2031");
  assertEquals(quotesOf(table(same, same)).size, 1);
  const other = row("doppio", "Doppio", "2,0000", "11/02/2031");
  assertEquals(quotesOf(table(same, other, same)).size, 0);
  for (
    const [price, date] of [
      ["n.d.", "11/02/2031"],
      ["1,0000", ""],
      ["1,0000", "31/02/2031"],
      ["0,0000", "11/02/2031"],
    ] as const
  ) {
    assertEquals(quotesOf(table(row("x", "X", price, date))).size, 0);
  }
});

Deno.test("fund-prices: prices, dates and ISIN", () => {
  assertEquals(priceOf("8,4 €"), 8400000);
  assertEquals(priceOf("12.345,678901 €"), 12345678901);
  assertEquals(priceOf("8.42 €"), null);
  assertEquals(priceOf("8,42 $"), null);
  assertEquals(priceOf("8,42"), null);
  assertEquals(dateOf("11/02/2031"), "2031-02-11");
  assertEquals(dateOf("2/11/2031"), null);
  assertEquals(isinOf(fundPage(ISIN)), ISIN);
  assertEquals(isinOf(fundPage(ISIN) + fundPage("ZZ0000000024")), null);
  assertEquals(isinOf("<p>nessuno</p>"), null);
});

Deno.test("fund-prices: the job reads one page for all", async () => {
  const { job, opened, args, logs } = setup();
  const response = await job();
  assertEquals(response.status, 200);
  assertEquals(await response.json(), {
    ok: true,
    saved: 1,
    waiting: 0,
    unchanged: 0,
    failed: 1,
  });
  assertEquals(opened, [QUOTES_URL]);
  assertEquals(args("record_auto_price"), [
    {
      investment_id: F1,
      source_ref: "fondo-esempio-azioni-a",
      price_date: "2031-02-11",
      price: 8420000,
      error: null,
    },
    {
      investment_id: F2,
      source_ref: "sparito",
      price_date: null,
      price: null,
      error: "fund_missing",
    },
  ]);
  assertNothingSensitive([JSON.stringify(logs)], [
    "fondo-esempio",
    "8420000",
    ISIN,
    F1,
    JOB_SECRET,
  ]);
});

Deno.test("fund-prices: the page does not answer, or is another", async () => {
  const others: Record<string, string>[] = [{}, {
    [QUOTES_URL]: "<html>Attendi</html>",
  }];
  for (const pages of others) {
    const { job, args } = setup({ pages });
    assertEquals((await (await job()).json()).failed, 2);
    assertEquals(args("record_auto_price").map((one) => one.error), [
      "unavailable",
      "unavailable",
    ]);
  }
});

Deno.test("fund-prices: one that cannot be saved does not stop the others", async () => {
  const { job, args } = setup({
    rpc: {
      record_auto_price: ({ investment_id: id }) =>
        id === F1 ? pgError(400, "P0001", "invalid_price") : "failed",
    },
  });
  assertEquals((await (await job()).json()).failed, 2);
  assertEquals(args("record_auto_price").length, 2);
});

Deno.test("fund-prices: nothing to read, no page opened", async () => {
  const { job, opened } = setup({ rpc: { auto_prices_to_read: () => [] } });
  assertEquals((await job()).status, 200);
  assertEquals(opened, []);
});

Deno.test("fund-prices: on the platform the job does not wait", async () => {
  const work: Promise<unknown>[] = [];
  const { job, args } = setup({ waitUntil: (promise) => work.push(promise) });
  assertEquals((await job()).status, 202);
  await Promise.all(work);
  assertEquals(args("record_auto_price").length, 2);
});

Deno.test("fund-prices: the owner turns it on, found by its ISIN", async () => {
  const { start, opened, args, project, logs } = setup();
  const response = await start();
  assertEquals(response.status, 200);
  assertEquals(await response.json(), { ok: true, result: "saved" });
  assertEquals(opened, [QUOTES_URL, fundUrl("fondo-esempio-azioni-a")]);
  assertEquals(args("start_auto_price"), [{
    investment_id: F1,
    isin: ISIN,
    source: "euromobiliare",
    source_ref: "fondo-esempio-azioni-a",
    price_date: "2031-02-11",
    price: 8420000,
  }]);
  const asked = project.rpcCalls.find((one) =>
    one.name === "auto_price_request"
  );
  assertEquals(asked?.authorization, `Bearer ${JWT_ANNA}`);
  const started = project.rpcCalls.find((one) =>
    one.name === "start_auto_price"
  );
  assertEquals(started?.apikey, SECRET_KEY);
  assertNothingSensitive([JSON.stringify(logs)], [
    ISIN,
    F1,
    JWT_ANNA,
    "Azioni",
  ]);
});

Deno.test("fund-prices: the name can be written without spaces", async () => {
  const others = Array.from(
    { length: 30 },
    (_, i) =>
      row(
        `fondo-altro-${i}`,
        `Fondo Esempio Altro ${i} A`,
        "5,0000",
        "11/02/2031",
      ),
  );
  const { start, opened } = setup({
    rpc: {
      auto_price_request: () => ({
        name: "Fondo Esempio Alfabeto30",
        isin: ISIN,
      }),
    },
    pages: {
      [QUOTES_URL]: table(
        ...others,
        row(
          "alfabeto-30-a",
          "Fondo Esempio Alfabeto 30 A",
          "6,0000",
          "11/02/2031",
        ),
      ),
      [fundUrl("alfabeto-30-a")]: fundPage(ISIN),
    },
  });
  assertEquals((await start()).status, 200);
  assertEquals(opened, [QUOTES_URL, fundUrl("alfabeto-30-a")]);
});

Deno.test("fund-prices: a similar name with another ISIN is not it", async () => {
  const { start, args } = setup({
    rpc: {
      auto_price_request: () => ({
        name: "Fondo Esempio Azioni A",
        isin: "ZZ0000000032",
      }),
    },
    pages: {
      ...PAGES,
      [fundUrl("altro-fondo")]: fundPage("ZZ0000000040"),
    },
  });
  const response = await start();
  assertEquals(response.status, 404);
  assertEquals(await response.json(), { error: "fund_not_found" });
  assertEquals(args("start_auto_price"), []);
});

Deno.test("fund-prices: a page that does not come is skipped", async () => {
  const wanted = (isin: string) => ({
    auto_price_request: () => ({ name: "Fondo Esempio Azioni D", isin }),
  });
  const pages = { ...PAGES, [fundUrl("fondo-esempio-azioni-d")]: "" };
  const found = setup({ rpc: wanted(ISIN), pages });
  assertEquals((await found.start()).status, 200);
  assertEquals(
    found.args("start_auto_price")[0]?.source_ref,
    "fondo-esempio-azioni-a",
  );
  // On none of the others: it may be on the page that did not come.
  const missing = setup({ rpc: wanted("ZZ0000000024"), pages });
  const response = await missing.start();
  assertEquals(response.status, 502);
  assertEquals(await response.json(), { error: "price_unavailable" });
});

Deno.test("fund-prices: already on, it is read again under any name", async () => {
  const { start, opened, args } = setup({
    rpc: {
      auto_price_request: () => ({
        name: "Per la pensione",
        isin: ISIN,
        source_ref: "fondo-esempio-azioni-a",
      }),
    },
  });
  assertEquals((await start()).status, 200);
  assertEquals(opened, [QUOTES_URL]);
  assertEquals(args("start_auto_price")[0]?.price, 8420000);
});

Deno.test("fund-prices: the refusals and the failures for the app", async () => {
  const refused = async (rpc: Record<string, RpcHandler>, pages = PAGES) => {
    const response = await setup({ rpc, pages }).start();
    return [response.status, (await response.json()).error];
  };
  const raise = (key: string) => () => pgError(400, "P0001", key);
  assertEquals(
    await refused({ auto_price_request: raise("auto_price_not_allowed") }),
    [403, "auto_price_not_allowed"],
  );
  assertEquals(await refused({ auto_price_request: raise("not_found") }), [
    404,
    "not_found",
  ]);
  assertEquals(await refused({ start_auto_price: raise("isin_changed") }), [
    409,
    "isin_changed",
  ]);
  assertEquals(await refused({}, {}), [502, "price_unavailable"]);
  assertEquals(
    await refused({ start_auto_price: () => pgError(500, "XX000", "boom") }),
    [502, "database_unavailable"],
  );
});

Deno.test("fund-prices: who and what is refused", async () => {
  const { handler, call, start, opened } = setup();
  assertEquals((await handler(new Request(URL_))).status, 405);
  assertEquals((await call({})).status, 401);
  assertEquals((await call({ "x-sync-secret": "sbagliato" })).status, 401);
  assertEquals((await start({})).status, 400);
  assertEquals((await start({ investment_id: "f1" })).status, 400);
  assertEquals((await start({ investment_id: F1, altro: 1 })).status, 400);
  assertEquals(opened, []);
});
