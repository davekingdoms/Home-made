import { assertEquals } from "@std/assert";
import { stepsOf, weatherAt, weatherOfSymbol } from "./met.ts";

Deno.test("symbols of MET become the five kinds of weather", () => {
  const cases: Record<string, string | null> = {
    clearsky_day: "clear",
    clearsky_night: "clear",
    fair_polartwilight: "clear",
    partlycloudy_day: "cloudy",
    cloudy: "cloudy",
    fog: "fog",
    lightrain: "rain",
    heavyrainshowers_night: "rain",
    lightdrizzle: "rain",
    rainandthunder: "rain",
    lightssleetshowersandthunder_day: "snow",
    sleet: "snow",
    heavysnow: "snow",
    snowshowersandthunder_night: "snow",
    tornado: null,
    "": null,
  };
  for (const [symbol, weather] of Object.entries(cases)) {
    assertEquals(weatherOfSymbol(symbol), weather, symbol);
  }
});

const HOUR = 60 * 60 * 1000;
const T0 = Date.parse("2031-03-01T10:00:00Z");

function entry(hour: number, next1?: string, next6?: string) {
  const data: Record<string, unknown> = { instant: { details: {} } };
  if (next1) data.next_1_hours = { summary: { symbol_code: next1 } };
  if (next6) data.next_6_hours = { summary: { symbol_code: next6 } };
  return { time: new Date(T0 + hour * HOUR).toISOString(), data };
}

Deno.test("steps: the next hour, else the next six; bad entries left out", () => {
  const steps = stepsOf({
    type: "Feature",
    properties: {
      timeseries: [
        entry(2, undefined, "heavysnow"),
        entry(0, "clearsky_day", "rain"),
        entry(1, "fog"),
        { time: "not a time", data: {} },
        { time: new Date(T0 + 3 * HOUR).toISOString() },
        entry(4, "tornado"),
        entry(5),
      ],
    },
  });
  assertEquals(steps, [
    { at: T0, weather: "clear" },
    { at: T0 + HOUR, weather: "fog" },
    { at: T0 + 2 * HOUR, weather: "snow" },
  ]);
  assertEquals(stepsOf(null), []);
  assertEquals(stepsOf({ properties: { timeseries: "no" } }), []);
});

Deno.test("steps: at most two days", () => {
  const series = Array.from({ length: 90 }, (_, i) => entry(i, "cloudy"));
  assertEquals(stepsOf({ properties: { timeseries: series } }).length, 48);
});

Deno.test("the weather now: the step started last, none once it is over", () => {
  const steps = [
    { at: T0, weather: "clear" as const },
    { at: T0 + HOUR, weather: "rain" as const },
  ];
  assertEquals(weatherAt(steps, T0 - 30 * 60 * 1000), "clear");
  assertEquals(weatherAt(steps, T0 + 30 * 60 * 1000), "clear");
  assertEquals(weatherAt(steps, T0 + HOUR), "rain");
  assertEquals(weatherAt(steps, T0 + 6 * HOUR), "rain");
  assertEquals(weatherAt(steps, T0 + 8 * HOUR), null);
  assertEquals(weatherAt([], T0), null);
});
