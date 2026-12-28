/**
 * Automatic transfers (sincronizzazione.md, 7.1 and 12): the cases 6, 7, 8,
 * 9, 18 and 19 on the synthetic data of `_shared/testdata/eb/`, normalized
 * as eb-sync imports them, and each rule on small invented candidates.
 * The pgTAP test `transfer_matching_test.sql` applies the same transfers.
 */

import { assertEquals } from "@std/assert";
import {
  type CandidateAccount,
  type CandidateMovement,
  type Candidates,
  candidatesSince,
  isCardOperation,
  isPaypalCounterparty,
  isPaypalMovement,
  matchTransfers,
  type TransferProposal,
  windowStart,
} from "./transfers.ts";
import {
  normalizeTransaction,
  type TransactionContext,
} from "../normalize/transaction.ts";
import type { HalTransactions } from "../eb/types.ts";
import { testdata } from "../testing/fake_fetch.ts";

const START_DATE = "2031-03-01";

const CACC: CandidateAccount = {
  id: "conto-credem",
  kind: "bank",
  connection_id: "connessione-credem",
  aspsp_name: "Credito Emiliano",
  cash_account_type: "CACC",
  funding_account_id: null,
};
const CARD: CandidateAccount = {
  id: "carta-credem",
  kind: "card",
  connection_id: "connessione-credem",
  aspsp_name: "Credito Emiliano",
  cash_account_type: "CARD",
  funding_account_id: null,
};
const HYPE: CandidateAccount = {
  id: "conto-hype",
  kind: "bank",
  connection_id: "connessione-hype",
  aspsp_name: "HYPE",
  cash_account_type: "CACC",
  funding_account_id: null,
};
const PAYPAL: CandidateAccount = {
  id: "conto-paypal",
  kind: "paypal",
  connection_id: "connessione-paypal",
  aspsp_name: "PayPal",
  cash_account_type: "OTHR",
  funding_account_id: null,
};

/** The pages of Anna imported on each account. */
const PAGES: [CandidateAccount, string[]][] = [
  [CACC, [
    "credem-cacc/transactions-page-1.json",
    "credem-cacc/transactions-page-2.json",
  ]],
  [CARD, ["credem-card/transactions-day-1.json"]],
  [HYPE, ["hype/transactions-sync-1.json"]],
  [PAYPAL, ["paypal/transactions-anna-sync-1.json"]],
];

/**
 * The movements of the pages, as `ingest_bank_rows` creates them (`BOOK`,
 * from the start date, not zero), all free; the id is the reference of
 * the bank, else the account and the position of the row.
 */
async function syntheticMovements(): Promise<CandidateMovement[]> {
  const movements: CandidateMovement[] = [];
  for (const [account, paths] of PAGES) {
    const context: TransactionContext = {
      aspspName: account.aspsp_name,
      cashAccountType: account.cash_account_type,
      accountKind: account.kind,
    };
    let position = 0;
    for (const path of paths) {
      const page = await testdata(path) as HalTransactions;
      for (const row of page.transactions) {
        position++;
        const { raw, movement } = await normalizeTransaction(row, context);
        if (
          raw.status !== "BOOK" || movement.movement_date < START_DATE ||
          movement.amount_cents === 0
        ) {
          continue;
        }
        movements.push({
          transaction_id: raw.entry_reference ?? `${account.id}-${position}`,
          account_id: account.id,
          amount_cents: movement.amount_cents,
          currency: raw.currency,
          movement_date: movement.movement_date,
          counterparty: movement.counterparty,
          description: movement.description,
          bank_code: movement.bank_code,
          free: true,
          in_transfer: false,
          cancelled: false,
          convertible: false,
        });
      }
    }
  }
  return movements;
}

const SYNTHETIC = await syntheticMovements();

/** Anna's accounts and movements; without the accounts left out. */
function anna(without: CandidateAccount[] = []): Candidates {
  const ids = without.map((account) => account.id);
  return {
    accounts: [CACC, CARD, HYPE, PAYPAL].filter((a) => !ids.includes(a.id)),
    movements: SYNTHETIC.filter((m) => !ids.includes(m.account_id))
      .map((m) => ({ ...m })),
  };
}

const ref = (n: string) => `0000000000-2031${n}`;
const CHARGE_CARD = ref("0316-0000111-001");
const CARD_INFLOW = `${CARD.id}-7`;
const DEBIT_PAYPAL_1 = ref("0312-0000108-001");
const DEBIT_PAYPAL_2 = ref("0314-0000109-001");
const PAYMENT_FUNDED = "PP0000000000000007";
const PAYPAL_TO_BANK = "PP0000000000000006";
const BANK_FROM_PAYPAL = ref("0309-0000106-001");
const TOP_UP = ref("0315-0000110-001");
const HYPE_TOP_UP = "HY00000000000001";
const TIE_OUT = ref("0320-0000112-001");
const TIE_IN = ["HY00000000000002", "HY00000000000003"];

const transfer = (
  from: CandidateAccount,
  to: CandidateAccount,
  out: string,
  inflow: string | null = null,
  funded: string | null = null,
): TransferProposal => ({
  from_account_id: from.id,
  to_account_id: to.id,
  out_transaction_id: out,
  in_transaction_id: inflow,
  funded_transaction_id: funded,
});

/** Every movement a proposal touches or funds. */
function touched(proposals: TransferProposal[]): string[] {
  return proposals.flatMap((p) =>
    [p.out_transaction_id, p.in_transaction_id, p.funded_transaction_id]
      .filter((id): id is string => id !== null)
  );
}

Deno.test("synthetic data: the movements of the cases are there", () => {
  const ids = SYNTHETIC.map((m) => m.transaction_id);
  for (
    const id of [
      CHARGE_CARD,
      CARD_INFLOW,
      DEBIT_PAYPAL_1,
      DEBIT_PAYPAL_2,
      PAYMENT_FUNDED,
      PAYPAL_TO_BANK,
      BANK_FROM_PAYPAL,
      TOP_UP,
      HYPE_TOP_UP,
      TIE_OUT,
      ...TIE_IN,
    ]
  ) {
    assertEquals(ids.filter((found) => found === id).length, 1, id);
  }
  const inflow = SYNTHETIC.find((m) => m.transaction_id === CARD_INFLOW)!;
  assertEquals([inflow.amount_cents, inflow.movement_date], [
    12050,
    "2031-03-18",
  ]);
});

Deno.test("cases 6 to 9 and 19: the transfers of the synthetic data, card first, then PayPal, then between two accounts", () => {
  assertEquals(matchTransfers(anna(), START_DATE), [
    // 9: monthly charge of the card, with the inflow on the card 2 days after.
    transfer(CACC, CARD, CHARGE_CARD, CARD_INFLOW),
    // 7: direct debit to PayPal funding the payment of 2 days before; a
    // second one without a payment.
    transfer(CACC, PAYPAL, DEBIT_PAYPAL_1, null, PAYMENT_FUNDED),
    transfer(CACC, PAYPAL, DEBIT_PAYPAL_2),
    // 6: balance of PayPal to the bank: a transfer, never an income.
    transfer(PAYPAL, CACC, PAYPAL_TO_BANK, BANK_FROM_PAYPAL),
    // 8: top-up of the prepaid account, both sides.
    transfer(CACC, HYPE, TOP_UP, HYPE_TOP_UP),
  ]);
});

Deno.test("case 19: an outflow with two inflows on a par stays to classify, with both", () => {
  const ids = touched(matchTransfers(anna(), START_DATE));
  for (const id of [TIE_OUT, ...TIE_IN]) {
    assertEquals(ids.includes(id), false, id);
  }
  // With one of the two inflows already classified, the other is unique.
  const candidates = anna();
  candidates.movements.find((m) => m.transaction_id === TIE_IN[1])!.free =
    false;
  assertEquals(
    matchTransfers(candidates, START_DATE).at(-1),
    transfer(CACC, HYPE, TIE_OUT, TIE_IN[0]),
  );
});

Deno.test("case 7: without a PayPal account the debits to PayPal stay to classify", () => {
  const proposals = matchTransfers(anna([PAYPAL]), START_DATE);
  assertEquals(proposals, [
    transfer(CACC, CARD, CHARGE_CARD, CARD_INFLOW),
    transfer(CACC, HYPE, TOP_UP, HYPE_TOP_UP),
  ]);
  // Not even as a transfer between two accounts.
  const ids = touched(proposals);
  for (const id of [DEBIT_PAYPAL_1, DEBIT_PAYPAL_2, BANK_FROM_PAYPAL]) {
    assertEquals(ids.includes(id), false, id);
  }
});

Deno.test("idempotent: once applied, the same candidates give no transfer", () => {
  const candidates = anna();
  const first = matchTransfers(candidates, START_DATE);
  // What apply_transfers leaves: the sides in a transfer, the funded
  // payment too.
  for (const p of first) {
    for (const movement of candidates.movements) {
      if (
        movement.transaction_id === p.out_transaction_id ||
        movement.transaction_id === p.in_transaction_id
      ) {
        movement.free = false;
        movement.in_transfer = true;
      }
      if (movement.transaction_id === p.funded_transaction_id) {
        movement.in_transfer = true;
      }
    }
  }
  assertEquals(matchTransfers(candidates, START_DATE), []);
  assertEquals(matchTransfers(anna(), START_DATE), first);
});

Deno.test("case 18: the movements of a transfer undone are never matched again", () => {
  const candidates = anna();
  for (const movement of candidates.movements) {
    if ([TOP_UP, HYPE_TOP_UP].includes(movement.transaction_id)) {
      movement.cancelled = true;
    }
  }
  const proposals = matchTransfers(candidates, START_DATE);
  assertEquals(touched(proposals).includes(TOP_UP), false);
  assertEquals(touched(proposals).includes(HYPE_TOP_UP), false);
  assertEquals(proposals.length, 4);

  // A payment in a transfer undone is not funded again.
  const payment = anna();
  payment.movements.find((m) => m.transaction_id === PAYMENT_FUNDED)!
    .cancelled = true;
  assertEquals(
    matchTransfers(payment, START_DATE)[1],
    transfer(CACC, PAYPAL, DEBIT_PAYPAL_1),
  );
});

Deno.test("window: no movement before its first day; a payment of the 7 days before may be funded", () => {
  assertEquals(matchTransfers(anna(), "2031-03-11"), [
    transfer(CACC, CARD, CHARGE_CARD, CARD_INFLOW),
    // The payment of 2031-03-10 is before the window, still funded.
    transfer(CACC, PAYPAL, DEBIT_PAYPAL_1, null, PAYMENT_FUNDED),
    transfer(CACC, PAYPAL, DEBIT_PAYPAL_2),
    transfer(CACC, HYPE, TOP_UP, HYPE_TOP_UP),
  ]);
  assertEquals(windowStart("2031-04-15"), "2031-03-01");
  assertEquals(candidatesSince("2031-04-15"), "2031-02-22");
  assertEquals(candidatesSince("2032-03-01"), "2032-01-09");
});

// The rules one by one, on invented candidates.

const OTHER_BANK: CandidateAccount = {
  id: "conto-altra-banca",
  kind: "bank",
  connection_id: "connessione-altra-banca",
  aspsp_name: "Banca di Prova",
  cash_account_type: "CACC",
  funding_account_id: null,
};
const OTHER_CARD: CandidateAccount = {
  id: "carta-altra-banca",
  kind: "card",
  connection_id: "connessione-altra-banca",
  aspsp_name: "Banca di Prova",
  cash_account_type: "CARD",
  funding_account_id: null,
};

function movement(
  id: string,
  account: CandidateAccount,
  date: string,
  amount: number,
  fields: Partial<CandidateMovement> = {},
): CandidateMovement {
  return {
    transaction_id: id,
    account_id: account.id,
    amount_cents: amount,
    currency: "EUR",
    movement_date: date,
    counterparty: null,
    description: null,
    bank_code: null,
    free: true,
    in_transfer: false,
    cancelled: false,
    convertible: false,
    ...fields,
  };
}

const match = (
  accounts: CandidateAccount[],
  movements: CandidateMovement[],
) => matchTransfers({ accounts, movements }, START_DATE);

const CHARGE = { description: "ADDEBITO MESE CARTA EGO" };
const TO_PAYPAL = { counterparty: "PAYPAL (EUROPE) S.A R.L. ET CIE S.C.A." };

Deno.test("between two accounts: same amount and currency, opposite signs, at most 3 days, different accounts", () => {
  const accounts = [CACC, HYPE];
  assertEquals(
    match(accounts, [
      movement("u", CACC, "2031-03-10", -4000),
      movement("e", HYPE, "2031-03-13", 4000),
    ]),
    [transfer(CACC, HYPE, "u", "e")],
  );
  // The inflow may come first.
  assertEquals(
    match(accounts, [
      movement("u", CACC, "2031-03-10", -4000),
      movement("e", HYPE, "2031-03-07", 4000),
    ]),
    [transfer(CACC, HYPE, "u", "e")],
  );
  for (
    const other of [
      movement("e", HYPE, "2031-03-14", 4000),
      movement("e", HYPE, "2031-03-06", 4000),
      movement("e", HYPE, "2031-03-10", 4001),
      movement("e", HYPE, "2031-03-10", -4000),
      movement("e", HYPE, "2031-03-10", 4000, { currency: "USD" }),
      movement("e", CACC, "2031-03-10", 4000),
    ]
  ) {
    assertEquals(
      match(accounts, [movement("u", CACC, "2031-03-10", -4000), other]),
      [],
    );
  }
});

Deno.test("between two accounts: an inflow with two outflows on a par is not matched", () => {
  assertEquals(
    match([CACC, HYPE, OTHER_BANK], [
      movement("u1", CACC, "2031-03-10", -4000),
      movement("u2", OTHER_BANK, "2031-03-11", -4000),
      movement("e", HYPE, "2031-03-11", 4000),
    ]),
    [],
  );
});

Deno.test("between two accounts: a card purchase or a cash withdrawal is never matched with the money received from someone else", () => {
  // The credit transfer of Bruno, of the amount of a purchase of the day
  // before: nothing in the movement says that it is his.
  const received = movement("e", OTHER_BANK, "2031-03-11", 4000, {
    description: "ORD:BRUNO ESEMPIO DT.ORD:110331 DESCR.OPERAZIONE PROVA",
  });
  for (
    const purchase of [
      movement("u", OTHER_CARD, "2031-03-10", -4000, {
        description: "PAGAMENTO LIBRERIA ESEMPIO CITTAPROVA",
      }),
      movement("u", CARD, "2031-03-10", -4000, {
        counterparty: "FERRAMENTA PROVA",
        description: "FERRAMENTA PROVA CITTAPROVA IT",
      }),
      movement("u", CACC, "2031-03-10", -4000, {
        description: "BANCOMAT 10/03/31,ORE 12:34,TESS.00000000 BAR ESEMPIO",
      }),
      movement("u", HYPE, "2031-03-10", -4000, {
        description: "CAFFE ESEMPIO CITTAPROVA ZZ",
        bank_code: "pos",
      }),
      movement("u", CACC, "2031-03-10", -4000, { bank_code: "PMNT/CWDL" }),
      movement("u", CACC, "2031-03-10", -4000, {
        description: "PREL. CON CARTA 00000000 DEL 10/03/31 ORE 12.34",
      }),
    ]
  ) {
    assertEquals(
      match([CACC, CARD, HYPE, OTHER_BANK, OTHER_CARD], [purchase, received]),
      [],
    );
  }
});

Deno.test("between two accounts: the top-up of a card stays a transfer, also with a purchase of the same amount", () => {
  const TOP_UP_TEXT = {
    description: "RICARICA CARTA PREPAGATA DEL 10/03/2031 11:00:00",
  };
  assertEquals(
    match([OTHER_BANK, OTHER_CARD, HYPE], [
      movement("u", OTHER_BANK, "2031-03-10", -4000, TOP_UP_TEXT),
      movement("e", OTHER_CARD, "2031-03-10", 4000, TOP_UP_TEXT),
      // On a par with the top-up by amount and days, but a purchase.
      movement("p", HYPE, "2031-03-11", -4000, { bank_code: "pos" }),
    ]),
    [transfer(OTHER_BANK, OTHER_CARD, "u", "e")],
  );
});

Deno.test("card operation: any outflow of a card, a bank outflow by code or description, never on PayPal", () => {
  const out = (
    description: string | null,
    bank_code: string | null = null,
  ) => ({
    amount_cents: -4000,
    description,
    bank_code,
  });
  assertEquals(isCardOperation(out(null), "card"), true);
  for (
    const purchase of [
      out("POS CARTA 00000000 DEL 10/03/31 ORE 12.34 BAR ESEMPIO"),
      out("PAGAMENTO POS-BAR ESEMPIO - 10/03/31 ora 12:34"),
      out("Bancomat 10/03/31,ORE 12:34,TESS.00000000 BAR ESEMPIO"),
      out(null, "pos"),
      out(null, "PMNT/POSD"),
      out(null, "PMNT/CWDL"),
      out("PREL. CON CARTA 00000000 DEL 10/03/31 ORE 12.34"),
      out("PRELIEVO BANCOMAT 10/03/31"),
    ]
  ) {
    assertEquals(isCardOperation(purchase, "bank"), true);
    assertEquals(isCardOperation(purchase, "paypal"), false);
    assertEquals(
      isCardOperation({ ...purchase, amount_cents: 4000 }, "bank"),
      false,
    );
  }
  assertEquals(
    isCardOperation({ ...out(null), amount_cents: 1 }, "card"),
    false,
  );
  for (
    const other of [
      out(null),
      out("BON. ISTANTANEO A DEBITO ANNA ESEMPIO RICARICA", "PMNT/ICDT"),
      out("RICARICA CARTA PREPAGATA DEL 10/03/2031 11:00:00"),
      out("BONIFICO A POS ESEMPIO SRL"),
      out("PRELIEVO DA CONTO DEPOSITO"),
      out("POSTE ESEMPIO", "position"),
    ]
  ) {
    assertEquals(isCardOperation(other, "bank"), false);
  }
});

Deno.test("between two accounts with PayPal: the other side has PayPal as counterparty; never two PayPal accounts", () => {
  assertEquals(
    match([CACC, PAYPAL], [
      movement("u", PAYPAL, "2031-03-08", -2500),
      movement("e", CACC, "2031-03-09", 2500, {
        counterparty: "PAYPAL EUROPE S.A R.L. ET CIE S.C.A.",
      }),
    ]),
    [transfer(PAYPAL, CACC, "u", "e")],
  );
  assertEquals(
    match([CACC, PAYPAL], [
      movement("u", PAYPAL, "2031-03-08", -2500),
      movement("e", CACC, "2031-03-09", 2500, { counterparty: "ANNA ESEMPIO" }),
    ]),
    [],
  );
  const second = { ...PAYPAL, id: "conto-paypal-2", connection_id: "c-2" };
  assertEquals(
    match([PAYPAL, second], [
      movement("u", PAYPAL, "2031-03-08", -2500, { counterparty: "PayPal" }),
      movement("e", second, "2031-03-08", 2500, { counterparty: "PayPal" }),
    ]),
    [],
  );
});

Deno.test("card charge: the inflow of the card at most 5 days away, before or after", () => {
  const charge = movement("a", CACC, "2031-03-16", -12050, CHARGE);
  for (const date of ["2031-03-11", "2031-03-21"]) {
    assertEquals(
      match([CACC, CARD], [charge, movement("c", CARD, date, 12050)]),
      [transfer(CACC, CARD, "a", "c")],
    );
  }
  // 6 days away: the transfer without the incoming side.
  assertEquals(
    match([CACC, CARD], [charge, movement("c", CARD, "2031-03-22", 12050)]),
    [transfer(CACC, CARD, "a")],
  );
  // Two possible inflows: the transfer without the incoming side.
  assertEquals(
    match([CACC, CARD], [
      charge,
      movement("c1", CARD, "2031-03-17", 12050),
      movement("c2", CARD, "2031-03-18", 12050),
    ]),
    [transfer(CACC, CARD, "a")],
  );
});

Deno.test("card charge: with two cards in the connection nothing, not even between two accounts", () => {
  const second = { ...CARD, id: "carta-credem-2" };
  assertEquals(
    match([CACC, CARD, second], [
      movement("a", CACC, "2031-03-16", -12050, CHARGE),
      movement("c", CARD, "2031-03-17", 12050),
    ]),
    [],
  );
});

Deno.test("card charge: a card of another connection, or another format, is not the card rule", () => {
  // The only card is of another bank: between two accounts, 3 days at most.
  const accounts = [CACC, OTHER_CARD];
  assertEquals(
    match(accounts, [
      movement("a", CACC, "2031-03-16", -12050, CHARGE),
      movement("c", OTHER_CARD, "2031-03-18", 12050),
    ]),
    [transfer(CACC, OTHER_CARD, "a", "c")],
  );
  assertEquals(
    match(accounts, [
      movement("a", CACC, "2031-03-16", -12050, CHARGE),
      movement("c", OTHER_CARD, "2031-03-20", 12050),
    ]),
    [],
  );
  // The same description on a bank without the format of section 8.
  assertEquals(
    match([OTHER_BANK, OTHER_CARD], [
      movement("a", OTHER_BANK, "2031-03-16", -12050, CHARGE),
      movement("c", OTHER_CARD, "2031-03-20", 12050),
    ]),
    [],
  );
});

Deno.test("to PayPal: the payment of the same amount from 7 days before to the day of the charge", () => {
  const debit = movement("a", CACC, "2031-03-12", -1500, TO_PAYPAL);
  for (const date of ["2031-03-05", "2031-03-12"]) {
    assertEquals(
      match([CACC, PAYPAL], [debit, movement("p", PAYPAL, date, -1500)]),
      [transfer(CACC, PAYPAL, "a", null, "p")],
    );
  }
  for (
    const payment of [
      movement("p", PAYPAL, "2031-03-04", -1500),
      movement("p", PAYPAL, "2031-03-13", -1500),
      movement("p", PAYPAL, "2031-03-10", -1501),
      movement("p", PAYPAL, "2031-03-10", 1500),
      movement("p", PAYPAL, "2031-03-10", -1500, { in_transfer: true }),
      movement("p", PAYPAL, "2031-03-10", -1500, { cancelled: true }),
    ]
  ) {
    assertEquals(match([CACC, PAYPAL], [debit, payment]), [
      transfer(CACC, PAYPAL, "a"),
    ]);
  }
  // A payment already classified is still funded: it is not touched.
  assertEquals(
    match([CACC, PAYPAL], [
      debit,
      movement("p", PAYPAL, "2031-03-10", -1500, { free: false }),
    ]),
    [transfer(CACC, PAYPAL, "a", null, "p")],
  );
});

Deno.test("to PayPal: payments or debits on a par leave the transfer without the funded payment", () => {
  assertEquals(
    match([CACC, PAYPAL], [
      movement("a", CACC, "2031-03-12", -1500, TO_PAYPAL),
      movement("p1", PAYPAL, "2031-03-09", -1500),
      movement("p2", PAYPAL, "2031-03-10", -1500),
    ]),
    [transfer(CACC, PAYPAL, "a")],
  );
  assertEquals(
    match([CACC, PAYPAL], [
      movement("a1", CACC, "2031-03-12", -1500, TO_PAYPAL),
      movement("a2", CACC, "2031-03-13", -1500, TO_PAYPAL),
      movement("p", PAYPAL, "2031-03-10", -1500),
    ]),
    [transfer(CACC, PAYPAL, "a1"), transfer(CACC, PAYPAL, "a2")],
  );
});

Deno.test("to PayPal: from a card too; never from the PayPal account; two PayPal accounts: nothing", () => {
  assertEquals(
    match([CARD, PAYPAL], [
      movement("a", CARD, "2031-03-12", -999, {
        counterparty: "PAYPAL *NEGOZIO",
      }),
    ]),
    [transfer(CARD, PAYPAL, "a")],
  );
  assertEquals(
    match([CACC, PAYPAL], [
      movement("r", PAYPAL, "2031-03-12", -3000, { counterparty: "PayPal" }),
    ]),
    [],
  );
  const second = { ...PAYPAL, id: "conto-paypal-2", connection_id: "c-2" };
  assertEquals(
    match([CACC, HYPE, PAYPAL, second], [
      movement("a", CACC, "2031-03-12", -1500, TO_PAYPAL),
      movement("e", HYPE, "2031-03-12", 1500),
    ]),
    [],
  );
});

Deno.test("to PayPal: the PayPal account funded by the account of the charge, else the only one without a funding account", () => {
  const funded = { ...PAYPAL, funding_account_id: CACC.id };
  const debit = movement("a", CACC, "2031-03-12", -1500, TO_PAYPAL);
  // One PayPal account funded by the account: the transfer goes there.
  assertEquals(match([CACC, funded], [debit]), [transfer(CACC, funded, "a")]);
  // From an account that funds no PayPal account: the only one without a
  // funding account, as before; with one PayPal account only, that one.
  assertEquals(
    match([CACC, HYPE, funded], [
      movement("h", HYPE, "2031-03-12", -800, TO_PAYPAL),
    ]),
    [transfer(HYPE, funded, "h")],
  );
  const unset = { ...PAYPAL, id: "conto-paypal-2", connection_id: "c-2" };
  assertEquals(
    match([CACC, HYPE, funded, unset], [
      debit,
      movement("h", HYPE, "2031-03-12", -800, TO_PAYPAL),
    ]),
    [transfer(CACC, funded, "a"), transfer(HYPE, unset, "h")],
  );
});

Deno.test("to PayPal: two PayPal accounts with two funding accounts, two PayPal accounts funded by the same account", () => {
  const first = { ...PAYPAL, funding_account_id: CACC.id };
  const second = {
    ...PAYPAL,
    id: "conto-paypal-2",
    connection_id: "c-2",
    funding_account_id: HYPE.id,
  };
  assertEquals(
    match([CACC, HYPE, first, second], [
      movement("a", CACC, "2031-03-12", -1500, TO_PAYPAL),
      movement("h", HYPE, "2031-03-12", -800, TO_PAYPAL),
      movement("p", PAYPAL, "2031-03-10", -1500),
      movement("q", second, "2031-03-11", -800),
    ]),
    [
      transfer(CACC, first, "a", null, "p"),
      transfer(HYPE, second, "h", null, "q"),
    ],
  );
  const same = { ...second, funding_account_id: CACC.id };
  assertEquals(
    match([CACC, first, same], [
      movement("a", CACC, "2031-03-12", -1500, TO_PAYPAL),
    ]),
    [],
  );
});

Deno.test("to PayPal: a payment of a greater amount only with the funding account and as the only candidate", () => {
  const funded = { ...PAYPAL, funding_account_id: CACC.id };
  const debit = movement("a", CACC, "2031-03-12", -3000, TO_PAYPAL);
  const greater = movement("p", PAYPAL, "2031-03-10", -7500);
  // Split between the balance and the bank: funded.
  assertEquals(
    match([CACC, funded], [debit, greater]),
    [transfer(CACC, funded, "a", null, "p")],
  );
  // Without the funding account (or with another one): never greater.
  assertEquals(match([CACC, PAYPAL], [debit, greater]), [
    transfer(CACC, PAYPAL, "a"),
  ]);
  // Same days as the same amount; same sign and currency; free.
  for (
    const payment of [
      movement("p", PAYPAL, "2031-03-04", -7500),
      movement("p", PAYPAL, "2031-03-13", -7500),
      movement("p", PAYPAL, "2031-03-10", -2999),
      movement("p", PAYPAL, "2031-03-10", 7500),
      movement("p", PAYPAL, "2031-03-10", -7500, { currency: "USD" }),
      movement("p", PAYPAL, "2031-03-10", -7500, { in_transfer: true }),
    ]
  ) {
    assertEquals(match([CACC, funded], [debit, payment]), [
      transfer(CACC, funded, "a"),
    ]);
  }
  // Two greater candidates: no funded payment.
  assertEquals(
    match([CACC, funded], [
      debit,
      greater,
      movement("p2", PAYPAL, "2031-03-11", -4000),
    ]),
    [transfer(CACC, funded, "a")],
  );
  // The same amount wins over a greater one.
  assertEquals(
    match([CACC, funded], [
      debit,
      greater,
      movement("p2", PAYPAL, "2031-03-11", -3000),
    ]),
    [transfer(CACC, funded, "a", null, "p2")],
  );
  // Two payments of the same amount on a par: none, and no greater one.
  assertEquals(
    match([CACC, funded], [
      debit,
      greater,
      movement("p2", PAYPAL, "2031-03-11", -3000),
      movement("p3", PAYPAL, "2031-03-09", -3000),
    ]),
    [transfer(CACC, funded, "a")],
  );
});

Deno.test("to PayPal: a payment in another currency, with a plausible cost and as the only candidate", () => {
  const funded = { ...PAYPAL, funding_account_id: CACC.id };
  const debit = movement("a", CACC, "2031-03-12", -9200, TO_PAYPAL);
  const abroad = (
    id: string,
    amount: number,
    fields: Partial<CandidateMovement> = {},
  ) =>
    movement(id, PAYPAL, "2031-03-10", amount, {
      currency: "USD",
      convertible: true,
      ...fields,
    });
  const alone = [transfer(CACC, PAYPAL, "a")];
  // 100 dollars for 92 euro; also pounds and francs, and any account.
  for (
    const payment of [
      abroad("p", -10000),
      abroad("p", -10000, { free: false }),
      abroad("p", -8000, { currency: "GBP" }),
      abroad("p", -9000, { currency: "CHF" }),
      abroad("p", -10000, { movement_date: "2031-03-05" }),
      abroad("p", -10000, { movement_date: "2031-03-12" }),
    ]
  ) {
    assertEquals(match([CACC, PAYPAL], [debit, payment]), [
      transfer(CACC, PAYPAL, "a", null, "p"),
    ]);
  }
  for (
    const payment of [
      // Not plausible: 0.74 and 1.15 euro for a dollar; an unknown currency.
      abroad("p", -12500),
      abroad("p", -8000),
      abroad("p", -10000, { currency: "SEK" }),
      abroad("p", 10000),
      abroad("p", -10000, { convertible: false }),
      abroad("p", -10000, { in_transfer: true }),
      abroad("p", -10000, { cancelled: true }),
      abroad("p", -10000, { movement_date: "2031-03-04" }),
      abroad("p", -10000, { movement_date: "2031-03-13" }),
    ]
  ) {
    assertEquals(match([CACC, PAYPAL], [debit, payment]), alone);
  }
  // Two candidates, or one for two charges: none.
  assertEquals(
    match([CACC, PAYPAL], [debit, abroad("p", -10000), abroad("q", -10500)]),
    alone,
  );
  assertEquals(
    match([CACC, PAYPAL], [
      debit,
      movement("b", CACC, "2031-03-12", -9000, TO_PAYPAL),
      abroad("p", -10000),
    ]),
    [transfer(CACC, PAYPAL, "a"), transfer(CACC, PAYPAL, "b")],
  );
  // The same amount in euro wins; a greater one is on a par.
  const euro = (amount: number) => movement("e", PAYPAL, "2031-03-10", amount);
  assertEquals(
    match([CACC, funded], [debit, abroad("p", -10000), euro(-9200)]),
    [transfer(CACC, funded, "a", null, "e")],
  );
  assertEquals(
    match([CACC, funded], [debit, abroad("p", -10000), euro(-9900)]),
    [transfer(CACC, funded, "a")],
  );
});

Deno.test("to PayPal: one PayPal account only takes the charges of any account, with a payment of the same amount only", () => {
  const funded = { ...PAYPAL, funding_account_id: CACC.id };
  const charge = movement("c", CARD, "2031-03-12", -3000, {
    counterparty: "PAYPAL *NEGOZIO",
  });
  // From the card, with the PayPal account funded by the current account:
  // a transfer, funding the payment of the same amount.
  assertEquals(
    match([CACC, CARD, funded], [
      charge,
      movement("p", PAYPAL, "2031-03-10", -3000),
    ]),
    [transfer(CARD, funded, "c", null, "p")],
  );
  // A greater payment only: the transfer without the funded payment.
  assertEquals(
    match([CACC, CARD, funded], [
      charge,
      movement("p", PAYPAL, "2031-03-10", -7500),
    ]),
    [transfer(CARD, funded, "c")],
  );
  // Two PayPal accounts with two funding accounts, a charge from a third
  // account: to classify.
  const second = {
    ...PAYPAL,
    id: "conto-paypal-2",
    connection_id: "c-2",
    funding_account_id: HYPE.id,
  };
  assertEquals(
    match([CACC, CARD, HYPE, funded, second], [
      charge,
      movement("p", PAYPAL, "2031-03-10", -3000),
    ]),
    [],
  );
});

Deno.test("only free movements in no transfer undone are touched", () => {
  for (
    const fields of [{ free: false }, { cancelled: true }] as Partial<
      CandidateMovement
    >[]
  ) {
    assertEquals(
      match([CACC, HYPE], [
        movement("u", CACC, "2031-03-10", -4000, fields),
        movement("e", HYPE, "2031-03-10", 4000),
      ]),
      [],
    );
    assertEquals(
      match([CACC, PAYPAL], [
        movement("a", CACC, "2031-03-12", -1500, { ...TO_PAYPAL, ...fields }),
      ]),
      [],
    );
  }
  // A movement of an account not among the candidates is left out.
  assertEquals(
    match([CACC], [
      movement("u", CACC, "2031-03-10", -4000),
      movement("e", HYPE, "2031-03-10", 4000),
    ]),
    [],
  );
});

Deno.test("PayPal as counterparty, in any case", () => {
  assertEquals(
    [
      "PAYPAL (EUROPE) S.A R.L. ET CIE S.C.A.",
      "PayPal",
      "PAYPAL *NEGOZIO",
    ].map(isPaypalCounterparty),
    [true, true, true],
  );
  assertEquals(
    [null, "ANNA ESEMPIO", "PAY PAL"].map(isPaypalCounterparty),
    [false, false, false],
  );
});

/** Invented descriptions of banks without a counterparty for the row. */
const SDD_PAYPAL = {
  description:
    "SDD A : PAYPAL EUROPE S.A.R.L. ET CIE S.C.A 1000000000001/PAYPAL ADDEBITO SDD NUMERO 0000000001",
};

Deno.test("PayPal movement: the counterparty first, the description only without one", () => {
  const cases: [
    Pick<CandidateMovement, "counterparty" | "description">,
    boolean,
  ][] = [
    // Counterparty with PayPal, whatever the description.
    [{ counterparty: "PayPal Europe", description: null }, true],
    [{ counterparty: "PAYPAL *NEGOZIO", description: "ACQUISTO" }, true],
    // Without counterparty: the word PayPal in the description, any bank.
    [{ counterparty: null, ...SDD_PAYPAL }, true],
    [{
      counterparty: null,
      description: "ORD:PAYPAL DT.ORD:010331 SCT ISTANTANEO",
    }, true],
    [
      {
        counterparty: null,
        description: "PAGAMENTO POS PAYPAL *NEGOZIO PROVA",
      },
      true,
    ],
    [
      { counterparty: null, description: "addebito diretto paypal (europe)" },
      true,
    ],
    [{ counterparty: null, description: "Paypal" }, true],
    // A counterparty that is not PayPal decides.
    [
      { counterparty: "ANNA ESEMPIO", description: "RIMBORSO SPESA PAYPAL" },
      false,
    ],
    [
      { counterparty: "FERRAMENTA PROVA", description: "PAGATO CON PAYPAL" },
      false,
    ],
    // Without the word: inside another word, split, or nothing.
    [{ counterparty: null, description: "NEGOZIOPAYPALPROVA SRL" }, false],
    [{ counterparty: null, description: "PAY PAL ESEMPIO" }, false],
    [{ counterparty: null, description: "BONIFICO A BRUNO ESEMPIO" }, false],
    [{ counterparty: null, description: null }, false],
  ];
  assertEquals(
    cases.map(([movement]) => isPaypalMovement(movement)),
    cases.map(([, expected]) => expected),
  );
});

Deno.test("to PayPal: a bank without counterparty, by the description, to the PayPal funded by it", () => {
  const paypal = { ...PAYPAL, funding_account_id: OTHER_BANK.id };
  assertEquals(
    match([OTHER_BANK, OTHER_CARD, paypal], [
      movement("a", OTHER_BANK, "2031-03-11", -3200, SDD_PAYPAL),
      movement("p", paypal, "2031-03-07", -3200),
      movement("c", OTHER_CARD, "2031-03-12", -900, {
        description: "PAYPAL *NEGOZIO PROVA CITTAPROVA",
      }),
      movement("q", paypal, "2031-03-12", -900),
    ]),
    [
      transfer(OTHER_BANK, paypal, "a", null, "p"),
      transfer(OTHER_CARD, paypal, "c", null, "q"),
    ],
  );
  // The split with the funding account works by the description too.
  assertEquals(
    match([OTHER_BANK, paypal], [
      movement("a", OTHER_BANK, "2031-03-11", -1000, SDD_PAYPAL),
      movement("p", paypal, "2031-03-10", -2500),
    ]),
    [transfer(OTHER_BANK, paypal, "a", null, "p")],
  );
});

Deno.test("to PayPal: a payment to someone else naming PayPal, or no PayPal at all, stays to classify", () => {
  const paypal = { ...PAYPAL, funding_account_id: OTHER_BANK.id };
  assertEquals(
    match([OTHER_BANK, paypal], [
      movement("a", OTHER_BANK, "2031-03-11", -3200, {
        counterparty: "ANNA ESEMPIO",
        description: "BONIFICO RIMBORSO PAYPAL",
      }),
      movement("b", OTHER_BANK, "2031-03-11", -4100, {
        description: "SDD A : ESEMPIO ENERGIA SPA",
      }),
      movement("p", paypal, "2031-03-08", -3200),
      movement("q", paypal, "2031-03-09", -4100),
    ]),
    [],
  );
});

Deno.test("PayPal → bank: an inflow without counterparty, by the description", () => {
  assertEquals(
    match([OTHER_BANK, PAYPAL], [
      movement("u", PAYPAL, "2031-03-08", -42000),
      movement("e", OTHER_BANK, "2031-03-08", 42000, {
        description: "ORD:PAYPAL DT.ORD:080331 SCT ISTANTANEO",
      }),
    ]),
    [transfer(PAYPAL, OTHER_BANK, "u", "e")],
  );
  // Without PayPal on the bank side: never between a bank and PayPal.
  assertEquals(
    match([OTHER_BANK, PAYPAL], [
      movement("u", PAYPAL, "2031-03-08", -42000),
      movement("e", OTHER_BANK, "2031-03-08", 42000, {
        description: "BONIFICO DA BRUNO ESEMPIO",
      }),
    ]),
    [],
  );
});

Deno.test("to PayPal: a withdrawal to the bank is never the funded payment, of a greater or of the same amount", () => {
  const paypal = { ...PAYPAL, funding_account_id: OTHER_BANK.id };
  const withdrawal = {
    description: "ORD:PAYPAL DT.ORD:080331 SCT ISTANTANEO",
  };
  // The charge has no payment of its amount: the withdrawal of 420,00 is
  // not taken as a split, and goes with its inflow.
  assertEquals(
    match([OTHER_BANK, paypal], [
      movement("u", paypal, "2031-03-08", -42000),
      movement("e", OTHER_BANK, "2031-03-08", 42000, withdrawal),
      movement("a", OTHER_BANK, "2031-03-11", -3200, SDD_PAYPAL),
    ]),
    [
      transfer(OTHER_BANK, paypal, "a"),
      transfer(paypal, OTHER_BANK, "u", "e"),
    ],
  );
  // The same amount: still a withdrawal, not a payment.
  assertEquals(
    match([OTHER_BANK, paypal], [
      movement("u", paypal, "2031-03-08", -3200),
      movement("e", OTHER_BANK, "2031-03-09", 3200, withdrawal),
      movement("a", OTHER_BANK, "2031-03-11", -3200, SDD_PAYPAL),
    ]),
    [
      transfer(OTHER_BANK, paypal, "a"),
      transfer(paypal, OTHER_BANK, "u", "e"),
    ],
  );
  // An inflow without PayPal, or 4 days away, does not make a withdrawal.
  for (
    const inflow of [
      movement("e", OTHER_BANK, "2031-03-08", 42000, {
        description: "BONIFICO DA BRUNO ESEMPIO",
      }),
      movement("e", OTHER_BANK, "2031-03-04", 42000, withdrawal),
    ]
  ) {
    assertEquals(
      match([OTHER_BANK, paypal], [
        movement("u", paypal, "2031-03-08", -42000),
        inflow,
        movement("a", OTHER_BANK, "2031-03-11", -3200, SDD_PAYPAL),
      ]),
      [transfer(OTHER_BANK, paypal, "a", null, "u")],
    );
  }
});
