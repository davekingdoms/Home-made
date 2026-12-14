/**
 * The answer of `transfer_candidates` (sincronizzazione.md, 7.1): the
 * funding account of a PayPal account, null elsewhere and before the
 * migration that adds it. Invented ids only.
 */

import { assertEquals, assertThrows } from "@std/assert";
import { parseCandidates } from "./transfers.ts";

const account = (fields: Record<string, unknown>) => ({
  id: "00000000-0000-4000-8000-0000000000f1",
  kind: "paypal",
  connection_id: "00000000-0000-4000-8000-0000000000f2",
  aspsp_name: "PayPal",
  cash_account_type: "OTHR",
  ...fields,
});

Deno.test("candidates: the funding account of a PayPal account", () => {
  const funding = "00000000-0000-4000-8000-0000000000f3";
  const parsed = parseCandidates({
    accounts: [account({ funding_account_id: funding })],
    movements: [],
  });
  assertEquals(parsed.accounts[0]?.funding_account_id, funding);
});

Deno.test("candidates: without the funding account, or null, none", () => {
  for (const fields of [{}, { funding_account_id: null }]) {
    const parsed = parseCandidates({
      accounts: [account(fields)],
      movements: [],
    });
    assertEquals(parsed.accounts[0]?.funding_account_id, null);
  }
});

Deno.test("candidates: a funding account on a bank account, or not text, is an error", () => {
  for (
    const fields of [
      {
        kind: "bank",
        funding_account_id: "00000000-0000-4000-8000-0000000000f3",
      },
      { funding_account_id: 7 },
    ]
  ) {
    assertThrows(() =>
      parseCandidates({ accounts: [account(fields)], movements: [] })
    );
  }
});
