import { assert, assertEquals } from "@std/assert";
import {
  createHandler,
  MAX_CELLS,
  MET_URL,
  type WeatherCache,
} from "./handler.ts";
import {
  assertNothingSensitive,
  fakeProject,
  JWT_ANNA,
  JWT_FORMER,
  PUBLISHABLE_KEY,
  SECRET_KEY,
  SUPABASE_URL,
  testEnv,
} from "../_shared/testing/fake_supabase.ts";
import { json } from "../_shared/testing/fake_fetch.ts";
import { capturedHandler } from "../_shared/testing/console.ts";

const URL_ = `${SUPABASE_URL}/functions/v1/weather`;
const AS_ANNA = {
  apikey: PUBLISHABLE_KEY,
  Authorization: `Bearer ${JWT_ANNA}`,
};
const USER_AGENT = "home-made-di-prova/1.0 contatto-di-prova.example.com";
const MET_HOST = new URL(MET_URL).host;

const HOUR = 60 * 60 * 1000;
const T0 = Date.parse("2031-03-01T10:00:00Z");

function forecast(symbols: string[]) {
  return {
    type: "Feature",
    properties: {
      timeseries: symbols.map((symbol, i) => ({
        time: new Date(T0 + i * HOUR).toISOString(),
        data: { next_1_hours: { summary: { symbol_code: symbol } } },
      })),
    },
  };
}

type MetHandler = (request: Request) => Response | Promise<Response>;

function setup(options: {
  met?: MetHandler;
  env?: Record<string, string | undefined>;
  cache?: WeatherCache;
} = {}) {
  const project = fakeProject({});
  const metRequests: Request[] = [];
  const met = options.met ??
    (() =>
      new Response(JSON.stringify(forecast(["rain", "clearsky_day"])), {
        status: 200,
        headers: {
          "Content-Type": "application/json",
          Expires: new Date(T0 + HOUR / 2).toUTCString(),
          "Last-Modified": new Date(T0 - HOUR).toUTCString(),
        },
      }));
  let clock = T0;
  const fetch: typeof globalThis.fetch = (input, init) => {
    const request = new Request(input, init);
    if (new URL(request.url).host === MET_HOST) {
      metRequests.push(request.clone());
      return Promise.resolve(met(request));
    }
    return project.fetch(request);
  };
  const cache: WeatherCache = options.cache ?? new Map();
  const { handler, lines } = capturedHandler(createHandler({
    env: testEnv({ MET_USER_AGENT: USER_AGENT, ...options.env }),
    fetch,
    now: () => clock,
    cache,
  }));
  return {
    handler,
    lines,
    metRequests,
    cache,
    project,
    setClock: (value: number) => clock = value,
  };
}

function post(body: unknown, headers: Record<string, string> = AS_ANNA) {
  return new Request(URL_, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...headers },
    body: JSON.stringify(body),
  });
}

Deno.test("member: the weather of the hour, from MET with one decimal", async () => {
  const { handler, metRequests, lines } = setup();
  const response = await handler(post({ latitude: 40.16, longitude: -20.04 }));
  assertEquals(response.status, 200);
  assertEquals(response.headers.get("Cache-Control"), "no-store");
  assertEquals(await response.json(), { ok: true, weather: "rain" });

  assertEquals(metRequests.length, 1);
  const request = metRequests[0]!;
  const url = new URL(request.url);
  assertEquals(url.origin + url.pathname, MET_URL);
  assertEquals(url.searchParams.get("lat"), "40.2");
  assertEquals(url.searchParams.get("lon"), "-20.0");
  assertEquals(request.headers.get("User-Agent"), USER_AGENT);
  assertEquals(request.headers.get("If-Modified-Since"), null);
  // Neither the position nor the contact in the log.
  assertNothingSensitive(lines, ["40.1", "40.2", "20.0", USER_AGENT, JWT_ANNA]);
});

Deno.test("cache: one request to MET for each cell until Expires", async () => {
  const { handler, metRequests, setClock } = setup();
  await handler(post({ latitude: 40.12, longitude: 20.12 }));
  // The same cell, another hour of the forecast.
  setClock(T0 + 20 * 60 * 1000);
  const same = await handler(post({ latitude: 40.08, longitude: 20.14 }));
  assertEquals(await same.json(), { ok: true, weather: "rain" });
  assertEquals(metRequests.length, 1);
  // Another cell.
  await handler(post({ latitude: 41, longitude: 20.1 }));
  assertEquals(metRequests.length, 2);
});

Deno.test("cache: after Expires, If-Modified-Since; 304 keeps the forecast", async () => {
  let status = 200;
  const { handler, metRequests, setClock } = setup({
    met: () =>
      status === 304
        ? new Response(null, {
          status: 304,
          headers: { Expires: new Date(T0 + 2 * HOUR).toUTCString() },
        })
        : new Response(JSON.stringify(forecast(["rain", "clearsky_day"])), {
          headers: {
            Expires: new Date(T0 + HOUR / 2).toUTCString(),
            "Last-Modified": new Date(T0 - HOUR).toUTCString(),
          },
        }),
  });
  await handler(post({ latitude: 40, longitude: 20 }));
  status = 304;
  setClock(T0 + HOUR + 60 * 1000);
  const later = await handler(post({ latitude: 40, longitude: 20 }));
  assertEquals(await later.json(), { ok: true, weather: "clear" });
  assertEquals(metRequests.length, 2);
  assertEquals(
    metRequests[1]!.headers.get("If-Modified-Since"),
    new Date(T0 - HOUR).toUTCString(),
  );
  // Fresh again until the new Expires.
  await handler(post({ latitude: 40, longitude: 20 }));
  assertEquals(metRequests.length, 2);
});

Deno.test("MET down: the last forecast for ten minutes, else 502", async () => {
  let down = false;
  const { handler, metRequests, setClock } = setup({
    met: () =>
      down
        ? json({ error: "busy" }, 429)
        : new Response(JSON.stringify(forecast(["fog", "fog"]))),
  });
  // Nothing kept yet.
  down = true;
  const none = await handler(post({ latitude: 40, longitude: 20 }));
  assertEquals(none.status, 502);
  assertEquals(await none.json(), { error: "weather_unavailable" });

  down = false;
  await handler(post({ latitude: 40, longitude: 20 }));
  down = true;
  setClock(T0 + HOUR);
  const kept = await handler(post({ latitude: 40, longitude: 20 }));
  assertEquals(await kept.json(), { ok: true, weather: "fog" });
  const before = metRequests.length;
  setClock(T0 + HOUR + 5 * 60 * 1000);
  await handler(post({ latitude: 40, longitude: 20 }));
  assertEquals(metRequests.length, before);
});

Deno.test("MET unreachable or answering nonsense: 502", async () => {
  for (
    const met of [
      () => Promise.reject(new TypeError("network")),
      () => new Response("not json"),
      () => json({ properties: { timeseries: [] } }),
    ] as MetHandler[]
  ) {
    const { handler } = setup({ met });
    const response = await handler(post({ latitude: 40, longitude: 20 }));
    assertEquals(response.status, 502);
  }
});

Deno.test("a forecast that is over is not answered", async () => {
  const { handler, setClock } = setup();
  setClock(T0 + 9 * HOUR);
  const response = await handler(post({ latitude: 40, longitude: 20 }));
  assertEquals(response.status, 502);
});

Deno.test("the cache keeps the newest cells only", async () => {
  const cache: WeatherCache = new Map();
  const { handler } = setup({ cache });
  for (let i = 0; i <= MAX_CELLS; i++) {
    await handler(post({ latitude: i / 10, longitude: 10 }));
  }
  assertEquals(cache.size, MAX_CELLS);
  assert(!cache.has("0.0,10.0"));
});

Deno.test("body: two numbers within range, nothing else", async () => {
  const { handler, metRequests } = setup();
  for (
    const body of [
      {},
      { latitude: 40 },
      { latitude: "40", longitude: 20 },
      { latitude: 91, longitude: 20 },
      { latitude: 40, longitude: -181 },
      { latitude: 40, longitude: 20, member_id: "x" },
      [40, 20],
    ]
  ) {
    const response = await handler(post(body));
    assertEquals(response.status, 400, JSON.stringify(body));
    assertEquals(await response.json(), { error: "invalid_request" });
  }
  assertEquals(metRequests.length, 0);
});

Deno.test("caller: a member only", async () => {
  const { handler, metRequests } = setup();
  const anonymous = await handler(
    post({ latitude: 40, longitude: 20 }, { apikey: PUBLISHABLE_KEY }),
  );
  assertEquals(anonymous.status, 401);
  const former = await handler(
    post({ latitude: 40, longitude: 20 }, {
      apikey: PUBLISHABLE_KEY,
      Authorization: `Bearer ${JWT_FORMER}`,
    }),
  );
  assertEquals(former.status, 403);
  assertEquals(metRequests.length, 0);
  // The service may ask too, as for the other functions.
  const service = await handler(
    post({ latitude: 40, longitude: 20 }, { apikey: SECRET_KEY }),
  );
  assertEquals(service.status, 200);
});

Deno.test("without the User-Agent of MET: 500, without its name", async () => {
  for (const value of [undefined, "", "a\nb", "x".repeat(201)]) {
    const { handler, lines, metRequests } = setup({
      env: { MET_USER_AGENT: value },
    });
    const response = await handler(post({ latitude: 40, longitude: 20 }));
    assertEquals(response.status, 500);
    assertEquals(await response.json(), { error: "internal" });
    assertEquals(metRequests.length, 0);
    assertNothingSensitive(lines, ["MET_USER_AGENT"]);
  }
});

Deno.test("other methods: 405", async () => {
  const { handler } = setup();
  const response = await handler(new Request(URL_, { method: "GET" }));
  assertEquals(response.status, 405);
  assertEquals(response.headers.get("Allow"), "POST");
});
