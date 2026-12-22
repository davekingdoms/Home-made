/**
 * The forecast of MET Norway (Locationforecast 2.0, `compact`) reduced to
 * what the sky of the hub shows (meteo.md, section 2): one of five kinds of
 * weather for each hour, nothing else.
 */

import { isRecord } from "../_shared/http.ts";

export const WEATHERS = ["clear", "cloudy", "rain", "fog", "snow"] as const;
export type Weather = typeof WEATHERS[number];

/** The weather from a given moment, in milliseconds since the epoch. */
export interface Step {
  at: number;
  weather: Weather;
}

/** Most steps kept for a place: two days of hours. */
export const MAX_STEPS = 48;

/** A step stands for at most this long, the longest period of MET. */
const STEP_SPAN_MS = 6 * 60 * 60 * 1000;

/**
 * The kind of weather of a symbol of MET (`clearsky_day`, `lightrainshowers_night`,
 * …), or null for a symbol not known:
 *
 * - clear: clearsky, fair;
 * - cloudy: partlycloudy, cloudy;
 * - fog: fog;
 * - snow: anything with snow or sleet;
 * - rain: anything else with rain, drizzle or thunder.
 */
export function weatherOfSymbol(symbol: string): Weather | null {
  const name = symbol.replace(/_(day|night|polartwilight)$/, "");
  switch (name) {
    case "clearsky":
    case "fair":
      return "clear";
    case "partlycloudy":
    case "cloudy":
      return "cloudy";
    case "fog":
      return "fog";
  }
  if (/snow|sleet/.test(name)) return "snow";
  if (/rain|drizzle|thunder/.test(name)) return "rain";
  return null;
}

/**
 * The steps of a forecast: for each time of `properties.timeseries`, the
 * symbol of the next hour, else of the next six hours. Times and symbols
 * that cannot be read are left out; at most [MAX_STEPS], in order of time.
 */
export function stepsOf(forecast: unknown): Step[] {
  if (!isRecord(forecast) || !isRecord(forecast.properties)) return [];
  const series = forecast.properties.timeseries;
  if (!Array.isArray(series)) return [];
  const steps: Step[] = [];
  for (const entry of series) {
    if (!isRecord(entry) || typeof entry.time !== "string") continue;
    const at = Date.parse(entry.time);
    if (!Number.isFinite(at) || !isRecord(entry.data)) continue;
    const symbol = symbolOf(entry.data.next_1_hours) ??
      symbolOf(entry.data.next_6_hours);
    const weather = symbol === null ? null : weatherOfSymbol(symbol);
    if (weather !== null) steps.push({ at, weather });
  }
  return steps.sort((a, b) => a.at - b.at).slice(0, MAX_STEPS);
}

function symbolOf(period: unknown): string | null {
  if (!isRecord(period) || !isRecord(period.summary)) return null;
  const code = period.summary.symbol_code;
  return typeof code === "string" && code.length <= 60 ? code : null;
}

/**
 * The weather at [now]: the last step that has started, or the first one
 * if none has yet; null without steps or once the last one is over.
 */
export function weatherAt(steps: readonly Step[], now: number): Weather | null {
  const first = steps[0];
  if (first === undefined) return null;
  let current = first;
  for (const step of steps) {
    if (step.at > now) break;
    current = step;
  }
  return now - current.at > STEP_SPAN_MS ? null : current.weather;
}
