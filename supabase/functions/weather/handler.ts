/**
 * `weather` (meteo.md, section 2): the weather of the sky of the hub, from
 * MET Norway, whose terms ask that mobile apps do not call it directly.
 * `POST` with `{latitude, longitude}` in degrees, from a signed-in member.
 *
 * The position is rounded here to one decimal (about 10 km), even if the
 * app already did it: only that reaches MET and the cache. It is never
 * saved, answered or written in a log.
 *
 * The forecasts stay in memory, one for each cell of one decimal, until
 * the `Expires` of MET; then they are asked again with `If-Modified-Since`.
 * When MET does not answer, the last forecast of the cell is used for ten
 * more minutes. Answer: `{ok, weather}` with `clear`, `cloudy`, `rain`,
 * `fog` or `snow`.
 */

import { authenticate } from "../_shared/auth.ts";
import { publishableKey, supabaseEnv } from "../_shared/env.ts";
import type { EnvGetter } from "../_shared/env.ts";
import type { Handler, HandlerDeps } from "../_shared/handler.ts";
import {
  errorResponse,
  HttpError,
  methodNotAllowed,
  okResponse,
  readJsonObject,
} from "../_shared/http.ts";
import { consoleLogger, type Logger, stepper } from "../_shared/log.ts";
import { type Step, stepsOf, weatherAt } from "./met.ts";

export const MET_URL =
  "https://api.met.no/weatherapi/locationforecast/2.0/compact";

/** Without `Expires`, a forecast is asked again after this long. */
const DEFAULT_TTL_MS = 30 * 60 * 1000;

/** The `Expires` of MET is kept within these bounds. */
const MIN_TTL_MS = 5 * 60 * 1000;
const MAX_TTL_MS = 2 * 60 * 60 * 1000;

/** When MET fails, the last forecast is used for this long. */
const RETRY_MS = 10 * 60 * 1000;

/** How long MET has to answer. */
const TIMEOUT_MS = 8000;

/** Most cells kept; the oldest goes first. */
export const MAX_CELLS = 500;

const MAX_USER_AGENT_LENGTH = 200;

/** A forecast kept for a cell. */
export interface CachedForecast {
  steps: Step[];
  /** Until when it is used without asking MET, ms since the epoch. */
  expires: number;
  lastModified: string | null;
}

/** The forecasts in memory, by cell (`"45.1,10.2"`). */
export type WeatherCache = Map<string, CachedForecast>;

export interface WeatherDeps extends HandlerDeps {
  /** The cache of the instance; the tests give their own. */
  cache?: WeatherCache;
}

/** One cache for the whole instance of the function. */
const instanceCache: WeatherCache = new Map();

export function createHandler(deps: WeatherDeps): Handler {
  const log = deps.log ?? consoleLogger;
  const cache = deps.cache ?? instanceCache;
  const now = deps.now ?? Date.now;
  const fetchMet = deps.fetch ?? fetch;

  return async (request) => {
    const step = stepper("weather", log);
    if (request.method !== "POST") {
      log({ fn: "weather", step: "method", code: "method_not_allowed" });
      return methodNotAllowed("POST");
    }
    try {
      const env = await step("env", () => ({
        supabase: supabaseEnv(deps.env),
        publishable: publishableKey(deps.env),
        userAgent: userAgentOf(deps.env),
      }));
      await step("auth", () =>
        authenticate(request, {
          supabaseUrl: env.supabase.url,
          secretKeys: env.supabase.secretKeys,
          publishableKey: env.publishable,
          fetch: deps.fetch,
        }));
      const cell = await step(
        "body",
        async () => cellOf(await readJsonObject(request)),
      );
      const steps = await forecast(cell, {
        cache,
        now: now(),
        userAgent: env.userAgent,
        fetch: fetchMet,
        log,
      });
      const weather = weatherAt(steps, now());
      if (weather === null) throw new HttpError(502, "weather_unavailable");
      return okResponse({ weather });
    } catch (error) {
      return toResponse(error);
    }
  };
}

/** The cell of one decimal of the position in the body. */
export interface Cell {
  latitude: string;
  longitude: string;
}

function cellOf(body: Record<string, unknown>): Cell {
  const latitude = degreesOf(body.latitude, 90);
  const longitude = degreesOf(body.longitude, 180);
  if (
    Object.keys(body).some((key) => key !== "latitude" && key !== "longitude")
  ) {
    throw new HttpError(400, "invalid_request");
  }
  return { latitude, longitude };
}

/** A number within ±[limit], rounded to one decimal, as text. */
function degreesOf(value: unknown, limit: number): string {
  if (
    typeof value !== "number" || !Number.isFinite(value) ||
    Math.abs(value) > limit
  ) {
    throw new HttpError(400, "invalid_request");
  }
  // `+ 0` turns -0 into 0.
  return (Math.round(value * 10) / 10 + 0).toFixed(1);
}

/** The User-Agent for MET, with the name of the app and a contact. */
function userAgentOf(env: EnvGetter): string {
  const value = env("MET_USER_AGENT")?.trim();
  if (
    !value || value.length > MAX_USER_AGENT_LENGTH ||
    // deno-lint-ignore no-control-regex
    /[\u0000-\u001f\u007f]/.test(value)
  ) {
    throw new HttpError(500, "internal");
  }
  return value;
}

interface ForecastContext {
  cache: WeatherCache;
  now: number;
  userAgent: string;
  fetch: typeof fetch;
  log: Logger;
}

/** The steps of the cell: from the cache while fresh, else from MET. */
async function forecast(cell: Cell, context: ForecastContext): Promise<Step[]> {
  const { cache, now, log } = context;
  const key = `${cell.latitude},${cell.longitude}`;
  const cached = cache.get(key);
  if (cached !== undefined && now < cached.expires) {
    log({ fn: "weather", step: "met", code: "cached" });
    return cached.steps;
  }

  let response: Response;
  try {
    const url = new URL(MET_URL);
    url.searchParams.set("lat", cell.latitude);
    url.searchParams.set("lon", cell.longitude);
    const headers: Record<string, string> = {
      "User-Agent": context.userAgent,
      Accept: "application/json",
    };
    if (cached?.lastModified) {
      headers["If-Modified-Since"] = cached.lastModified;
    }
    response = await context.fetch(url, {
      headers,
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
  } catch {
    log({ fn: "weather", step: "met", code: "network" });
    return fallback(key, cached, context);
  }

  if (response.status === 304 && cached !== undefined) {
    await response.body?.cancel();
    log({ fn: "weather", step: "met", code: "not_modified" });
    store(cache, key, {
      steps: cached.steps,
      expires: expiresOf(response, now),
      lastModified: response.headers.get("Last-Modified") ??
        cached.lastModified,
    });
    return cached.steps;
  }
  if (response.status !== 200 && response.status !== 203) {
    await response.body?.cancel();
    log({ fn: "weather", step: "met", code: `http_${response.status}` });
    return fallback(key, cached, context);
  }

  let steps: Step[];
  try {
    steps = stepsOf(await response.json());
  } catch {
    steps = [];
  }
  if (steps.length === 0) {
    log({ fn: "weather", step: "met", code: "invalid_forecast" });
    return fallback(key, cached, context);
  }
  log({ fn: "weather", step: "met", code: "ok" });
  store(cache, key, {
    steps,
    expires: expiresOf(response, now),
    lastModified: response.headers.get("Last-Modified"),
  });
  return steps;
}

/** After a failure of MET: the last forecast of the cell for a while. */
function fallback(
  key: string,
  cached: CachedForecast | undefined,
  context: ForecastContext,
): Step[] {
  if (cached === undefined) throw new HttpError(502, "weather_unavailable");
  store(context.cache, key, {
    ...cached,
    expires: context.now + RETRY_MS,
  });
  return cached.steps;
}

/** The `Expires` of the answer, within the bounds; 30 minutes without. */
function expiresOf(response: Response, now: number): number {
  const header = response.headers.get("Expires");
  const at = header === null ? Number.NaN : Date.parse(header);
  const ttl = Number.isFinite(at) ? at - now : DEFAULT_TTL_MS;
  return now + Math.min(MAX_TTL_MS, Math.max(MIN_TTL_MS, ttl));
}

/** Keeps the forecast as the newest of the cache, within [MAX_CELLS]. */
function store(cache: WeatherCache, key: string, value: CachedForecast) {
  cache.delete(key);
  cache.set(key, value);
  while (cache.size > MAX_CELLS) {
    const oldest = cache.keys().next().value;
    if (oldest === undefined) break;
    cache.delete(oldest);
  }
}

function toResponse(error: unknown): Response {
  if (error instanceof HttpError) {
    return errorResponse(error.status, error.code);
  }
  return errorResponse(500, "internal");
}
