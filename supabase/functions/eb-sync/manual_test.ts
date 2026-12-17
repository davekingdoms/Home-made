import { assertEquals, assertThrows } from "@std/assert";
import { HttpError } from "../_shared/http.ts";
import { parseManualCounts } from "./manual.ts";

Deno.test("parseManualCounts: the three counts", () => {
  assertEquals(parseManualCounts({ linked: 1, merged: 0, withdrawals: 2 }), {
    linked: 1,
    merged: 0,
    withdrawals: 2,
  });
});

Deno.test("parseManualCounts: anything else is internal", () => {
  for (
    const value of [
      null,
      [],
      { linked: 1, merged: 0 },
      { linked: "1", merged: 0, withdrawals: 0 },
      { linked: -1, merged: 0, withdrawals: 0 },
      { linked: 1.5, merged: 0, withdrawals: 0 },
    ]
  ) {
    assertThrows(() => parseManualCounts(value), HttpError);
  }
});
