/**
 * Automatic transfers after a sync (sincronizzazione.md, 7 and 7.1), as
 * pure functions: from the accounts and movements of a member, as
 * `transfer_candidates` returns them, to the transfers for
 * `apply_transfers`, which checks again that the movements are still free
 * and writes them. No database, no log.
 *
 * Only free movements (one line, without kind, not linked) in no deleted
 * transfer, with `movement_date` in the window, are matched. The rules go
 * in this order, and a movement used by a rule does not enter the next
 * ones (the signals in the description and in the counterparty are surer
 * than the amount alone):
 *
 * - monthly charge of the credit card: an outflow with the description of
 *   the charge (section 8) on an account whose connection has one card:
 *   from the account to the card, with the inflow of the card of the same
 *   amount at most 5 days away, before or after, as the incoming side. With
 *   more cards in the connection the charge stays to classify;
 * - bank or card → PayPal: an outflow of a bank or card account to PayPal
 *   (`isPaypalMovement`), to a PayPal account of the member, without
 *   incoming side. The PayPal account is the only one whose funding account
 *   (`funding_account_id`) is the account of the outflow; when no PayPal
 *   account has that funding account, the only PayPal account without one;
 *   when the member has one PayPal account only, that one, whatever its
 *   funding account; otherwise (no PayPal account, or more on a par) the
 *   outflow stays to classify. The transfer funds the PayPal outflow of the same amount from
 *   7 days before to the day of the charge, not already funded; only when
 *   there is none and the funding account of the PayPal account is the
 *   account of the outflow, the only free PayPal outflow of a greater
 *   amount in the same days (a payment split between the PayPal balance
 *   and the bank). In the same days a charge in euro without a payment of
 *   its amount also funds a payment in dollars, pounds or Swiss francs, when
 *   the euro for one unit are plausible (`COST_BOUNDS`): the payment then
 *   takes the euro of the charge. A greater payment and one in another
 *   currency are on a par. A withdrawal (a PayPal outflow with its inflow on a
 *   bank or card of the member) is never a funded payment;
 * - between two accounts of the member: same amount and currency, opposite
 *   signs, different accounts, at most 3 days away; with a PayPal account,
 *   the other side is a movement with PayPal (`isPaypalMovement`; two
 *   PayPal accounts: never). PayPal → bank is this rule: never an income.
 *   A card purchase or a cash withdrawal (`isCardOperation`) is never the
 *   outflow: the amount alone would pair it with the money received from
 *   someone else. A withdrawal stays free for the cash account (7.4).
 *
 * Candidates on a par: between two accounts, an outflow with more possible
 * inflows (or an inflow with more possible outflows) is not matched; for
 * the card and PayPal the transfer is made without the side that is not
 * unique (the inflow of the card, the funded payment, of the same or of a
 * greater amount).
 */

import type { LinkedAccountKind } from "../normalize/account.ts";
import { bankFormat, isCardMonthlyCharge } from "../normalize/counterparty.ts";

/** Movements matched: the last 45 days (section 7). */
export const WINDOW_DAYS = 45;
/** Between two accounts: at most 3 days between the two sides. */
export const BETWEEN_ACCOUNTS_DAYS = 3;
/** Card charge: the inflow of the card at most 5 days from the charge. */
export const CARD_CHARGE_DAYS = 5;
/** To PayPal: the payment funded from 7 days before the charge. */
export const FUNDING_DAYS = 7;

/**
 * The euro paid for one unit of a currency: wide bounds around the usual
 * rates, with the margin of PayPal. The same are in `is_plausible_cost`
 * (SQL). Any other currency is linked by hand only.
 */
export const COST_BOUNDS: Readonly<Record<string, readonly [number, number]>> =
  {
    USD: [0.75, 1.10],
    GBP: [1.00, 1.45],
    CHF: [0.85, 1.25],
  };

/** An account of the member with a connection, not archived. */
export interface CandidateAccount {
  id: string;
  kind: LinkedAccountKind;
  connection_id: string;
  /** Name of the bank, for the format of section 8. */
  aspsp_name: string;
  cash_account_type: string | null;
  /** PayPal only: the bank or card account that funds it; else null. */
  funding_account_id: string | null;
}

/** A bank movement of one of those accounts, with its state. */
export interface CandidateMovement {
  transaction_id: string;
  account_id: string;
  /** Signed: an outflow is negative. */
  amount_cents: number;
  currency: string;
  /** `YYYY-MM-DD`. */
  movement_date: string;
  counterparty: string | null;
  description: string | null;
  /** `code/sub_code` of the bank, or the code alone (section 6.2). */
  bank_code: string | null;
  /** One line, without kind, not linked, in no transfer. */
  free: boolean;
  /** Out, in or funded movement of a transfer not deleted. */
  in_transfer: boolean;
  /** Out, in or funded movement of a deleted transfer. */
  cancelled: boolean;
  /** A payment in another currency that can take the euro of a charge. */
  convertible: boolean;
}

export interface Candidates {
  accounts: CandidateAccount[];
  movements: CandidateMovement[];
}

/** A transfer in the shape of `apply_transfers`. */
export interface TransferProposal {
  from_account_id: string;
  to_account_id: string;
  out_transaction_id: string;
  in_transaction_id: string | null;
  funded_transaction_id: string | null;
}

/**
 * The transfers of the candidates, case by case. `since` is the first day
 * of the window: the movements before it are never matched, but a payment
 * of those days may be funded.
 */
export function matchTransfers(
  candidates: Candidates,
  since: string,
): TransferProposal[] {
  const accounts = new Map(candidates.accounts.map((a) => [a.id, a]));
  const accountOf = (movement: CandidateMovement) =>
    accounts.get(movement.account_id)!;
  const movements = candidates.movements
    .filter((movement) => accounts.has(movement.account_id))
    .sort(byDate);
  const open = movements.filter((movement) =>
    movement.free && !movement.cancelled && movement.movement_date >= since
  );
  const used = new Set<string>();
  const unused = (movement: CandidateMovement) =>
    !used.has(movement.transaction_id);
  const use = (movement: CandidateMovement | undefined) => {
    if (movement !== undefined) used.add(movement.transaction_id);
  };
  const proposals: TransferProposal[] = [];
  // A PayPal outflow with the inflow of the same amount at most 3 days
  // away on a bank or card with PayPal: a withdrawal, never a payment.
  const isWithdrawal = (outflow: CandidateMovement) =>
    movements.some((inflow) =>
      inflow.amount_cents > 0 && !inflow.cancelled &&
      accountOf(inflow).kind !== "paypal" && opposite(outflow, inflow) &&
      Math.abs(daysBetween(outflow, inflow)) <= BETWEEN_ACCOUNTS_DAYS &&
      isPaypalMovement(inflow)
    );

  // Monthly charge of the credit card.
  const charges: { charge: CandidateMovement; card: CandidateAccount }[] = [];
  for (const movement of open) {
    const account = accountOf(movement);
    if (
      movement.amount_cents >= 0 ||
      !isCardMonthlyCharge(movement.description, formatOf(account))
    ) {
      continue;
    }
    const cards = candidates.accounts.filter((card) =>
      card.kind === "card" && card.connection_id === account.connection_id
    );
    if (cards.length === 0) continue;
    use(movement);
    if (cards.length === 1) charges.push({ charge: movement, card: cards[0]! });
  }
  const cardInflows = open.filter((movement) =>
    unused(movement) && movement.amount_cents > 0 &&
    accountOf(movement).kind === "card"
  );
  const cardInflowOf = uniquePairs(
    charges,
    cardInflows,
    ({ charge, card }, inflow) =>
      inflow.account_id === card.id && opposite(charge, inflow) &&
      Math.abs(daysBetween(charge, inflow)) <= CARD_CHARGE_DAYS,
  );
  for (const entry of charges) {
    const inflow = cardInflowOf.get(entry);
    use(inflow);
    proposals.push(
      proposal(entry.charge, entry.card.id, inflow ?? null, null),
    );
  }

  // Bank or card → PayPal.
  const toPaypal = open.filter((movement) =>
    unused(movement) && movement.amount_cents < 0 &&
    accountOf(movement).kind !== "paypal" &&
    isPaypalMovement(movement)
  );
  toPaypal.forEach(use);
  const paypals = candidates.accounts.filter((a) => a.kind === "paypal");
  for (const paypal of paypals) {
    const charges = toPaypal.filter((charge) =>
      paypalOf(paypals, charge.account_id) === paypal
    );
    if (charges.length === 0) continue;
    const payments = movements.filter((movement) =>
      unused(movement) && movement.account_id === paypal.id &&
      movement.amount_cents < 0 && !movement.in_transfer &&
      !movement.cancelled && !isWithdrawal(movement)
    );
    const inDays = (charge: CandidateMovement, payment: CandidateMovement) => {
      const days = daysBetween(payment, charge);
      return days >= 0 && days <= FUNDING_DAYS;
    };
    // The same amount first; a greater one (from the funding account) or
    // one in another currency only for the charges without any payment of
    // the same amount.
    const fundedOf = uniquePairs(
      charges,
      payments,
      (charge, payment) =>
        sameAmount(charge, payment) && inDays(charge, payment),
    );
    for (const funded of fundedOf.values()) use(funded);
    const others = charges.filter((charge) =>
      !payments.some((payment) =>
        sameAmount(charge, payment) && inDays(charge, payment)
      )
    );
    const otherOf = uniquePairs(
      others,
      payments.filter(unused),
      (charge, payment) =>
        inDays(charge, payment) &&
        (paypal.funding_account_id === charge.account_id &&
            greaterAmount(charge, payment) || isCost(charge, payment)),
    );
    for (const charge of charges) {
      const funded = fundedOf.get(charge) ?? otherOf.get(charge);
      use(funded);
      proposals.push(proposal(charge, paypal.id, null, funded ?? null));
    }
  }

  // Between two accounts of the member (also PayPal → bank).
  const outflows = open.filter((m) =>
    unused(m) && m.amount_cents < 0 && !isCardOperation(m, accountOf(m).kind)
  );
  const inflows = open.filter((m) => unused(m) && m.amount_cents > 0);
  const inflowOf = uniquePairs(
    outflows,
    inflows,
    (outflow, inflow) =>
      outflow.account_id !== inflow.account_id && opposite(outflow, inflow) &&
      Math.abs(daysBetween(outflow, inflow)) <= BETWEEN_ACCOUNTS_DAYS &&
      paypalSides(accountOf(outflow), outflow, accountOf(inflow), inflow),
  );
  for (const outflow of outflows) {
    const inflow = inflowOf.get(outflow);
    if (inflow !== undefined) {
      proposals.push(proposal(outflow, inflow.account_id, inflow, null));
    }
  }

  return proposals;
}

/** The first day of the window of a sync made on `today` (`YYYY-MM-DD`). */
export function windowStart(today: string): string {
  return addDays(today, -WINDOW_DAYS);
}

/** The first day read: the window and the payments a charge may fund. */
export function candidatesSince(today: string): string {
  return addDays(windowStart(today), -FUNDING_DAYS);
}

/**
 * The PayPal account a charge of `accountId` goes to: the only one funded
 * by that account; when none is, the only one without a funding account;
 * when the member has one PayPal account only, that one; otherwise none.
 * A charge from another account than the funding one never funds a payment
 * of a greater amount (the split stays with the funding account).
 */
function paypalOf(
  paypals: readonly CandidateAccount[],
  accountId: string,
): CandidateAccount | undefined {
  const funded = paypals.filter((p) => p.funding_account_id === accountId);
  if (funded.length > 0) return funded.length === 1 ? funded[0] : undefined;
  const unset = paypals.filter((p) => p.funding_account_id === null);
  if (unset.length === 1) return unset[0];
  return paypals.length === 1 ? paypals[0] : undefined;
}

/** The counterparty is PayPal (direct debit or card payment to PayPal). */
export function isPaypalCounterparty(counterparty: string | null): boolean {
  return counterparty !== null && /paypal/i.test(counterparty);
}

/** The word PayPal, also glued to a sign or a number (`0001/PAYPAL`). */
const PAYPAL_WORD = /(?:^|[^a-z])paypal(?:$|[^a-z])/i;

/**
 * A bank or card movement with PayPal on the other side, for any bank: the
 * counterparty holds PayPal; without a counterparty (a bank without the
 * dedicated field and without a format of section 8), the description
 * holds the word PayPal. A counterparty that is not PayPal decides: a
 * payment to someone else that only names PayPal in the description is
 * not one.
 */
export function isPaypalMovement(
  movement: Pick<CandidateMovement, "counterparty" | "description">,
): boolean {
  if (movement.counterparty !== null) {
    return isPaypalCounterparty(movement.counterparty);
  }
  return movement.description !== null &&
    PAYPAL_WORD.test(movement.description);
}

/** A card payment by its text: `POS …`, `PAGAMENTO POS-…`, `BANCOMAT …`. */
const CARD_PAYMENT = /^(?:PAGAMENTO\s+)?(?:POS|BANCOMAT)\b/i;
/**
 * A cash withdrawal by its text: `PREL. CON CARTA …`, `PRELIEVO BANCOMAT …`.
 * The card or the machine must be named: money taken from a deposit
 * account (`PRELIEVO DA CONTO DEPOSITO`) may be a transfer.
 */
const CASH_WITHDRAWAL =
  /^PREL(?:\.|IEVO|EVAMENTO)\s.*\b(?:CARTA|BANCOMAT|ATM)\b/i;
/**
 * The parts of the bank code of a card payment (`pos`, `PMNT/POSD`) and of
 * a cash withdrawal (`PMNT/CWDL`).
 */
const CARD_CODES: readonly string[] = ["POS", "POSD", "CWDL"];

/**
 * A purchase or a cash withdrawal with a card, for any bank: every outflow
 * of a card account, and the outflows of a bank account made with its debit
 * card, by the bank code or by the start of the description. Never on
 * PayPal.
 */
export function isCardOperation(
  movement: Pick<
    CandidateMovement,
    "amount_cents" | "description" | "bank_code"
  >,
  kind: LinkedAccountKind,
): boolean {
  if (movement.amount_cents >= 0 || kind === "paypal") return false;
  if (kind === "card") return true;
  const codes = (movement.bank_code ?? "").toUpperCase().split("/");
  return codes.some((code) => CARD_CODES.includes(code)) ||
    CARD_PAYMENT.test(movement.description ?? "") ||
    CASH_WITHDRAWAL.test(movement.description ?? "");
}

function formatOf(account: CandidateAccount) {
  return bankFormat({
    aspspName: account.aspsp_name,
    cashAccountType: account.cash_account_type,
    accountKind: account.kind,
  });
}

/**
 * With a PayPal account on one side, the other side is a bank or a card
 * movement with PayPal (`isPaypalMovement`).
 */
function paypalSides(
  outAccount: CandidateAccount,
  outflow: CandidateMovement,
  inAccount: CandidateAccount,
  inflow: CandidateMovement,
): boolean {
  const outPaypal = outAccount.kind === "paypal";
  const inPaypal = inAccount.kind === "paypal";
  if (outPaypal && inPaypal) return false;
  if (outPaypal) return isPaypalMovement(inflow);
  if (inPaypal) return isPaypalMovement(outflow);
  return true;
}

function proposal(
  outflow: CandidateMovement,
  toAccountId: string,
  inflow: CandidateMovement | null,
  funded: CandidateMovement | null,
): TransferProposal {
  return {
    from_account_id: outflow.account_id,
    to_account_id: toAccountId,
    out_transaction_id: outflow.transaction_id,
    in_transaction_id: inflow?.transaction_id ?? null,
    funded_transaction_id: funded?.transaction_id ?? null,
  };
}

/**
 * The pairs where each side has only the other: a left with more possible
 * rights, or a right with more possible lefts, stays without a pair.
 */
function uniquePairs<L, R>(
  lefts: readonly L[],
  rights: readonly R[],
  matches: (left: L, right: R) => boolean,
): Map<L, R> {
  const byLeft = new Map<L, R[]>();
  const byRight = new Map<R, L[]>();
  for (const left of lefts) {
    for (const right of rights) {
      if (!matches(left, right)) continue;
      byLeft.set(left, [...byLeft.get(left) ?? [], right]);
      byRight.set(right, [...byRight.get(right) ?? [], left]);
    }
  }
  const pairs = new Map<L, R>();
  for (const [left, found] of byLeft) {
    const right = found[0]!;
    if (found.length === 1 && byRight.get(right)?.length === 1) {
      pairs.set(left, right);
    }
  }
  return pairs;
}

/** Same currency, amounts with opposite signs. */
function opposite(a: CandidateMovement, b: CandidateMovement): boolean {
  return a.currency === b.currency && a.amount_cents === -b.amount_cents;
}

/** Same currency and signed amount. */
function sameAmount(a: CandidateMovement, b: CandidateMovement): boolean {
  return a.currency === b.currency && a.amount_cents === b.amount_cents;
}

/** Same currency and sign, `b` greater than `a` in absolute value. */
function greaterAmount(a: CandidateMovement, b: CandidateMovement): boolean {
  return a.currency === b.currency &&
    Math.sign(a.amount_cents) === Math.sign(b.amount_cents) &&
    Math.abs(b.amount_cents) > Math.abs(a.amount_cents);
}

/** `charge`, in euro, is a plausible cost of `payment`, in its currency. */
function isCost(charge: CandidateMovement, payment: CandidateMovement) {
  const bounds = COST_BOUNDS[payment.currency];
  if (
    bounds === undefined || !payment.convertible || charge.currency !== "EUR"
  ) {
    return false;
  }
  const cost = charge.amount_cents / payment.amount_cents;
  return cost >= bounds[0] && cost <= bounds[1];
}

const DAY_MS = 86_400_000;

/** Days from the first movement to the second, negative when before. */
function daysBetween(from: CandidateMovement, to: CandidateMovement): number {
  return (Date.parse(to.movement_date) - Date.parse(from.movement_date)) /
    DAY_MS;
}

function addDays(day: string, days: number): string {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(day)) {
    throw new RangeError("dates must be YYYY-MM-DD");
  }
  return new Date(Date.parse(day) + days * DAY_MS).toISOString().slice(0, 10);
}

/** By date, then by id: the same candidates always give the same result. */
function byDate(a: CandidateMovement, b: CandidateMovement): number {
  if (a.movement_date !== b.movement_date) {
    return a.movement_date < b.movement_date ? -1 : 1;
  }
  return a.transaction_id < b.transaction_id
    ? -1
    : a.transaction_id > b.transaction_id
    ? 1
    : 0;
}
