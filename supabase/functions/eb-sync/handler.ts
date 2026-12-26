/**
 * `eb-sync` (sincronizzazione.md, sections 1, 4, 5 and 6): syncs one
 * connection. `POST {connection_id, trigger}`: the secret of the jobs in
 * `x-sync-secret` (checked in SQL by `sync_secret_matches`) or a secret key
 * of the project in `apikey`, with any trigger (`link`, `schedule`,
 * `manual` or `admin`); or the JWT of a user (`_shared/auth.ts`), only with
 * `manual` and only on an active connection of their own member (another
 * trigger `403 trigger_not_allowed`, a connection of someone else
 * `404 connection_not_found`, one not active `409 connection_not_active`).
 * Anything else is `401 unauthorized`. A sync of the user sends Enable
 * Banking the headers of the user present (`Psu-Ip-Address` from
 * `x-forwarded-for`, `Psu-User-Agent`), never logged.
 *
 * The run is opened by `begin_sync_run` and the answer is `202` at once,
 * `{ok, run_id, status}` (`running`, or `skipped` when a sync of the
 * connection is already running); the work goes on in
 * `EdgeRuntime.waitUntil`, so a call from `pg_net` does not hang:
 *
 * 1. the connection, its owner, and one Enable Banking client of this
 *    request with the credentials of the owner (or the global application,
 *    if the connection was linked with it);
 * 2. consent from `GET /sessions/{id}`: expired or revoked ends the run with
 *    `consent_expired` or `consent_revoked`, which `finish_sync_run` writes
 *    on the connection. The consent is never deduced from an error of the
 *    transactions;
 * 3. for each account not archived: the balances (a failure other than the
 *    rate limit is only logged and the previous balances stay), all the
 *    pages of the transactions of the window (`window.ts`), shorter periods
 *    after `WRONG_TRANSACTIONS_PERIOD`, the normalization (a row refused as
 *    `invalid_row` is left out and counted in `rows_invalid`), then
 *    `ingest_bank_rows`. A failed page leaves the account as it was;
 * 4. once a run, after all the accounts and when at least one of them was
 *    imported (also with `partial`), the matches of the owner (section 7):
 *    first the PayPal installment plans (`installments.ts`, 7.3), then the
 *    PayPal settlements (`settlements.ts`, 7.2), then the automatic
 *    transfers (`transfers.ts`, 7.1), then the manual matches (`manual.ts`,
 *    7.4: bank sides of the manual transfers, merges of the manual
 *    movements without account, cash withdrawals by bank code; their
 *    counts only in the log). The installments linked go in
 *    `matched_installments` and the purchases left in
 *    `purchase_already_classified` (both on the row of the connection), the
 *    sides linked in `matched_settlements`, the transfers in
 *    `matched_transfers`. A failure leaves the outcome of the accounts as it
 *    is, only its code in the log and its count at 0; a failure of the plans
 *    skips the settlements and the transfers of the run, a failure of the
 *    settlements the transfers (their counts at 0), a failure of the
 *    transfers the manual matches, so an installment does not end up in a
 *    settlement or a transfer, nor a movement meant for a settlement in a
 *    transfer, nor one meant for a transfer in a manual match;
 * 5. `finish_sync_run`: `ok` when every account is imported, `partial` with
 *    the code of the first failed account, `error` when the connection
 *    itself fails. A rate limit ends the connection: the accounts left are
 *    skipped, the code is `rate_limited`.
 *
 * Logs: steps with their code and duration, counts; never an amount, a
 * description, a counterparty, an email, an IBAN or a session.
 */

import {
  authenticate,
  type AuthOptions,
  type Caller,
  matchesAnyKey,
} from "../_shared/auth.ts";
import { memberCredentials } from "../_shared/credentials.ts";
import { Db, DbError } from "../_shared/db.ts";
import type { EnableBankingClient } from "../_shared/eb/client.ts";
import { EbError, type SyncErrorCode } from "../_shared/eb/errors.ts";
import { newEbClient } from "../_shared/eb/factory.ts";
import type { GetSessionResponse, Transaction } from "../_shared/eb/types.ts";
import {
  type GlobalApp,
  globalApp,
  publishableKey,
  supabaseEnv,
} from "../_shared/env.ts";
import type { Handler, HandlerDeps } from "../_shared/handler.ts";
import {
  errorResponse,
  HttpError,
  isRecord,
  jsonResponse,
  methodNotAllowed,
  readJsonObject,
  UUID,
} from "../_shared/http.ts";
import {
  consoleLogger,
  type Logger,
  stepper,
  timedStepper,
} from "../_shared/log.ts";
import { type ServiceMember, serviceMember } from "../_shared/member.ts";
import type { LinkedAccountKind } from "../_shared/normalize/account.ts";
import {
  InvalidBalanceError,
  type LinkBalance,
  linkBalances,
} from "../_shared/normalize/balance.ts";
import {
  InvalidRowError,
  type NormalizedTransaction,
  normalizeTransaction,
} from "../_shared/normalize/transaction.ts";
import {
  type InstallmentCounts,
  memberInstallments,
  NO_INSTALLMENTS,
} from "./installments.ts";
import { memberSettlements } from "./settlements.ts";
import { memberManualMatches, NO_MANUAL } from "./manual.ts";
import { memberPlanPayments } from "./plans.ts";
import { memberTransfers } from "./transfers.ts";
import {
  isoDay,
  shorterPeriods,
  type Strategy,
  type SyncWindow,
  syncWindow,
} from "./window.ts";

export const TRIGGERS = ["link", "schedule", "manual", "admin"] as const;
export type Trigger = typeof TRIGGERS[number];

/** The import of a long history takes longer than a plain call. */
export const INGEST_TIMEOUT_MS = 60_000;
const MAX_SECRET_LENGTH = 256;

/** Counts returned by `ingest_bank_rows`. */
const INGEST_COUNTS = [
  "rows_received",
  "raw_inserted",
  "transactions_created",
  "skipped_before_start",
  "skipped_status",
  "groups_shrunk",
  "booked_then_cancelled",
] as const;

type IngestCounts = Record<typeof INGEST_COUNTS[number], number>;

/** The row of an account for `finish_sync_run`. */
interface AccountResult extends Partial<IngestCounts> {
  account_id: string;
  status: "ok" | "error" | "skipped";
  error_code?: SyncErrorCode;
  strategy?: Strategy;
  date_from?: string;
  history_from?: string;
  history_incomplete?: boolean;
  amounts_rounded?: number;
  rows_invalid?: number;
}

interface Outcome {
  status: "ok" | "partial" | "error";
  errorCode: SyncErrorCode | null;
  accounts: AccountResult[];
  /** Installments linked to PayPal plans after the accounts (step 4). */
  matchedInstallments: number;
  /** Movements of purchases left by the plans (step 4). */
  purchaseAlreadyClassified: number;
  /** Movements linked to PayPal settlements after the plans (step 4). */
  matchedSettlements: number;
  /** Automatic transfers created after the settlements (step 4). */
  matchedTransfers: number;
}

/** The counts of step 4. */
type Matched = Pick<
  Outcome,
  | "matchedInstallments"
  | "purchaseAlreadyClassified"
  | "matchedSettlements"
  | "matchedTransfers"
>;

const NOTHING_MATCHED: Matched = {
  ...NO_INSTALLMENTS,
  matchedSettlements: 0,
  matchedTransfers: 0,
};

interface Connection {
  memberId: string;
  aspspName: string;
  sessionId: string | null;
  usesGlobalApp: boolean;
}

interface SyncAccount {
  id: string;
  uid: string | null;
  kind: LinkedAccountKind;
  cashAccountType: string | null;
}

/** A row in the shape of `ingest_bank_rows`. */
type IngestRow = Record<string, unknown>;

interface Work {
  deps: HandlerDeps;
  log: Logger;
  now: () => number;
  db: Db;
  ingestDb: Db;
  global: GlobalApp | undefined;
  runId: string;
  connectionId: string;
  /** Headers of the user present, for a sync asked from the app. */
  psuHeaders: Readonly<Record<string, string>>;
}

type Step = <T>(name: string, run: () => Promise<T> | T) => Promise<T>;

export function createHandler(deps: HandlerDeps): Handler {
  const log = deps.log ?? consoleLogger;
  const now = deps.now ?? Date.now;
  const waitUntil = deps.waitUntil ?? ((promise: Promise<unknown>) => {
    promise.catch(() => {});
  });

  return async (request) => {
    if (request.method !== "POST") {
      log({ fn: "eb-sync", step: "method", code: "method_not_allowed" });
      return methodNotAllowed("POST");
    }
    const step = stepper("eb-sync", log);
    try {
      const env = await step("env", () => ({
        supabase: supabaseEnv(deps.env),
        global: globalApp(deps.env),
      }));
      const db = new Db({
        url: env.supabase.url,
        apikey: env.supabase.secretKey,
        fetch: deps.fetch,
      });
      const caller = await step(
        "auth",
        () =>
          authorize(request, db, {
            supabaseUrl: env.supabase.url,
            secretKeys: env.supabase.secretKeys,
            publishableKey: publishableKey(deps.env),
            fetch: deps.fetch,
          }),
      );
      const { connectionId, trigger } = await step(
        "body",
        async () => syncRequest(await readJsonObject(request)),
      );
      if (caller.kind === "user") {
        await step(
          "owner",
          () => checkOwnConnection(db, caller.memberId, connectionId, trigger),
        );
      }
      const run = await step(
        "begin",
        () => beginRun(db, connectionId, trigger),
      );
      if (run.status === "skipped") {
        log({ fn: "eb-sync", step: "begin", code: "already_running" });
        return jsonResponse(202, {
          ok: true,
          run_id: run.runId,
          status: "skipped",
        });
      }

      waitUntil(syncConnection({
        deps,
        log,
        now,
        db,
        ingestDb: new Db({
          url: env.supabase.url,
          apikey: env.supabase.secretKey,
          fetch: deps.fetch,
          timeoutMs: INGEST_TIMEOUT_MS,
        }),
        global: env.global,
        runId: run.runId,
        connectionId,
        psuHeaders: caller.kind === "user" ? psuHeaders(request) : {},
      }));
      return jsonResponse(202, {
        ok: true,
        run_id: run.runId,
        status: "running",
      });
    } catch (error) {
      return error instanceof HttpError
        ? errorResponse(error.status, error.code)
        : errorResponse(500, "internal");
    }
  };
}

/**
 * A secret key in `apikey` or the secret of the jobs: the service; else the
 * JWT of a user in `Authorization`; else 401.
 */
async function authorize(
  request: Request,
  db: Db,
  options: AuthOptions,
): Promise<Caller> {
  const apikey = request.headers.get("apikey");
  if (apikey !== null && await matchesAnyKey(apikey, options.secretKeys)) {
    return { kind: "service" };
  }
  const secret = request.headers.get("x-sync-secret");
  if (
    secret !== null && secret !== "" && secret.length <= MAX_SECRET_LENGTH &&
    await db.rpc("sync_secret_matches", { secret }) === true
  ) {
    return { kind: "service" };
  }
  if (request.headers.has("Authorization")) {
    return await authenticate(request, options);
  }
  throw new HttpError(401, "unauthorized");
}

/**
 * A user syncs only their own active connections, and only by hand. The
 * connection of someone else answers like an unknown one.
 */
async function checkOwnConnection(
  db: Db,
  memberId: string,
  connectionId: string,
  trigger: Trigger,
): Promise<void> {
  if (trigger !== "manual") throw new HttpError(403, "trigger_not_allowed");
  const rows = await db.select("bank_connections", {
    select: "member_id,status",
    id: `eq.${connectionId}`,
  });
  const row: unknown = rows[0];
  if (!isRecord(row) || row.member_id !== memberId) {
    throw new HttpError(404, "connection_not_found");
  }
  if (row.status !== "active") {
    throw new HttpError(409, "connection_not_active");
  }
}

const MAX_USER_AGENT_LENGTH = 256;
const IP_ADDRESS = /^[0-9A-Fa-f:.]{2,45}$/;

/**
 * The headers of the user present: the first address of `x-forwarded-for`
 * (the client, as the platform writes it) and the `user-agent` of the app.
 * A value that does not look right is left out.
 */
export function psuHeaders(request: Request): Record<string, string> {
  const headers: Record<string, string> = {};
  const address = request.headers.get("x-forwarded-for")?.split(",")[0]
    ?.trim();
  if (address !== undefined && IP_ADDRESS.test(address)) {
    headers["Psu-Ip-Address"] = address;
  }
  const agent = request.headers.get("user-agent")?.trim();
  if (
    agent !== undefined && agent !== "" &&
    agent.length <= MAX_USER_AGENT_LENGTH &&
    [...agent].every((char) => char >= " " && char !== "\u007f")
  ) {
    headers["Psu-User-Agent"] = agent;
  }
  return headers;
}

/** `{connection_id, trigger}` and nothing else. */
function syncRequest(
  body: Record<string, unknown>,
): { connectionId: string; trigger: Trigger } {
  const { connection_id: connectionId, trigger } = body;
  if (
    Object.keys(body).some((key) =>
      key !== "connection_id" && key !== "trigger"
    ) ||
    typeof connectionId !== "string" || !UUID.test(connectionId) ||
    !TRIGGERS.includes(trigger as Trigger)
  ) {
    throw new HttpError(400, "invalid_request");
  }
  return { connectionId, trigger: trigger as Trigger };
}

async function beginRun(
  db: Db,
  connectionId: string,
  trigger: Trigger,
): Promise<{ runId: string; status: "running" | "skipped" }> {
  let rows: unknown;
  try {
    rows = await db.rpc("begin_sync_run", {
      connection_id: connectionId,
      trigger,
    });
  } catch (error) {
    if (error instanceof DbError && error.code === "connection_not_found") {
      throw new HttpError(404, "connection_not_found");
    }
    throw error;
  }
  const row: unknown = Array.isArray(rows) ? rows[0] : undefined;
  if (
    !isRecord(row) || typeof row.run_id !== "string" ||
    (row.status !== "running" && row.status !== "skipped")
  ) {
    throw new HttpError(500, "internal");
  }
  return { runId: row.run_id, status: row.status };
}

/** The work after the answer: never rejects, always tries to close the run. */
async function syncConnection(work: Work): Promise<void> {
  const started = work.now();
  const step: Step = timedStepper("eb-sync", work.log, work.now);
  let outcome: Outcome;
  try {
    outcome = await runSync(work, step);
  } catch (error) {
    outcome = {
      status: "error",
      errorCode: syncCode(error),
      accounts: [],
      ...NOTHING_MATCHED,
    };
  }
  try {
    await step("finish", () =>
      work.db.rpc("finish_sync_run", {
        run_id: work.runId,
        status: outcome.status,
        error_code: outcome.errorCode,
        result: {
          strategy: runStrategy(outcome.accounts),
          purchase_already_classified: outcome.purchaseAlreadyClassified,
          matched_installments: outcome.matchedInstallments,
          matched_settlements: outcome.matchedSettlements,
          matched_transfers: outcome.matchedTransfers,
          accounts: outcome.accounts,
        },
      }));
  } catch {
    // Only the code in the log: a run left running is closed as internal
    // by the next begin_sync_run after 15 minutes.
  }
  work.log({
    fn: "eb-sync",
    step: outcome.status,
    code: outcome.errorCode ?? "ok",
  });
  work.log({
    fn: "eb-sync",
    step: "run_ms",
    count: Math.max(0, work.now() - started),
  });
}

async function runSync(work: Work, step: Step): Promise<Outcome> {
  const connection = await step(
    "connection",
    () => readConnection(work.db, work.connectionId),
  );
  const member = await step(
    "member",
    () => serviceMember(work.db, connection.memberId),
  );
  const client = await step("credentials", async () => {
    const credentials = await memberCredentials(
      work.db,
      work.global,
      member.userId,
      connection.usesGlobalApp ? "global" : "own",
    );
    // A client of this request and person only.
    return (work.deps.newEbClient ?? newEbClient)({
      appId: credentials.appId,
      privateKey: credentials.privateKey,
      fetch: work.deps.fetch,
      psuHeaders: work.psuHeaders,
    });
  });

  const consent = await step("session", async () => {
    if (connection.sessionId === null) throw new HttpError(500, "internal");
    return consentCode(
      await client.getSession(connection.sessionId),
      work.now(),
    );
  });
  if (consent !== null) {
    work.log({ fn: "eb-sync", step: "consent", code: consent });
    return {
      status: "error",
      errorCode: consent,
      accounts: [],
      ...NOTHING_MATCHED,
    };
  }

  const accounts = await step(
    "accounts",
    () => readAccounts(work.db, work.connectionId),
  );
  work.log({ fn: "eb-sync", step: "account_count", count: accounts.length });

  const today = isoDay(work.now());
  const results: AccountResult[] = [];
  let limited = false;
  for (const [index, account] of accounts.entries()) {
    if (limited) {
      results.push({ account_id: account.id, status: "skipped" });
      continue;
    }
    work.log({ fn: "eb-sync", step: "account", count: index + 1 });
    const result = await syncAccount(work, step, {
      client,
      connection,
      member,
      account,
      today,
    });
    results.push(result);
    limited = result.error_code === "rate_limited";
  }

  const matched = results.some((result) => result.status === "ok")
    ? await matches(work, step, member.memberId, today)
    : NOTHING_MATCHED;

  const failed = results.find((result) => result.status === "error");
  if (failed === undefined) {
    return {
      status: "ok",
      errorCode: null,
      accounts: results,
      ...matched,
    };
  }
  return {
    status: "partial",
    errorCode: limited ? "rate_limited" : failed.error_code ?? "internal",
    accounts: results,
    ...matched,
  };
}

/**
 * The matches of the owner (section 7), once a run: the PayPal installment
 * plans (step `plan`, 7.3), the PayPal settlements (step `settle`, 7.2),
 * then the automatic transfers (step `match`, 7.1), then the manual matches
 * (step `manual`, 7.4), then the payments of the savings plans (step
 * `invest`, 7.6). A failure leaves only its code in the log and counts 0,
 * and skips every step after it. The accounts keep their outcome; the next
 * run tries again (the window of 45 days covers it).
 */
async function matches(
  work: Work,
  step: Step,
  memberId: string,
  today: string,
): Promise<Matched> {
  let plans: InstallmentCounts;
  try {
    plans = await step(
      "plan",
      () => memberInstallments(work.db, memberId, today),
    );
  } catch {
    // An installment must not end up in a settlement or a transfer.
    for (const name of MATCHED_STEPS) {
      work.log({ fn: "eb-sync", step: name, count: 0 });
    }
    return NOTHING_MATCHED;
  }
  work.log({
    fn: "eb-sync",
    step: "matched_installments",
    count: plans.matchedInstallments,
  });
  work.log({
    fn: "eb-sync",
    step: "purchase_already_classified",
    count: plans.purchaseAlreadyClassified,
  });

  let linked: number;
  try {
    linked = await step(
      "settle",
      () => memberSettlements(work.db, memberId, today),
    );
  } catch {
    // A movement meant for a settlement must not end up in a transfer.
    for (const name of MATCHED_STEPS.slice(2)) {
      work.log({ fn: "eb-sync", step: name, count: 0 });
    }
    return { ...NOTHING_MATCHED, ...plans };
  }
  work.log({ fn: "eb-sync", step: "matched_settlements", count: linked });

  let created = 0;
  let transfersDone = false;
  try {
    created = await step(
      "match",
      () => memberTransfers(work.db, memberId, today),
    );
    transfersDone = true;
  } catch {
    // Only the code in the log.
  }
  work.log({ fn: "eb-sync", step: "matched_transfers", count: created });

  // A movement meant for an automatic transfer must not end up merged with
  // a manual one: without the transfers, no manual matches either.
  let manual = NO_MANUAL;
  let manualDone = false;
  if (transfersDone) {
    try {
      manual = await step(
        "manual",
        () => memberManualMatches(work.db, memberId, today),
      );
      manualDone = true;
    } catch {
      // Only the code in the log.
    }
  }
  work.log({ fn: "eb-sync", step: "matched_manual", count: manual.linked });
  work.log({ fn: "eb-sync", step: "merged_manual", count: manual.merged });
  work.log({
    fn: "eb-sync",
    step: "matched_withdrawals",
    count: manual.withdrawals,
  });

  // The same for the payments of the savings plans.
  let invested = 0;
  if (manualDone) {
    try {
      invested = await step(
        "invest",
        () => memberPlanPayments(work.db, memberId, today),
      );
    } catch {
      // Only the code in the log.
    }
  }
  work.log({ fn: "eb-sync", step: "matched_investments", count: invested });
  return { ...plans, matchedSettlements: linked, matchedTransfers: created };
}

/** The counts of step 4, logged at 0 when the plans fail. */
const MATCHED_STEPS = [
  "matched_installments",
  "purchase_already_classified",
  "matched_settlements",
  "matched_transfers",
  "matched_manual",
  "merged_manual",
  "matched_withdrawals",
  "matched_investments",
] as const;

async function syncAccount(
  work: Work,
  step: Step,
  input: {
    client: EnableBankingClient;
    connection: Connection;
    member: ServiceMember;
    account: SyncAccount;
    today: string;
  },
): Promise<AccountResult> {
  const { client, account } = input;
  const failed = (code: SyncErrorCode, window?: SyncWindow): AccountResult => ({
    account_id: account.id,
    status: "error",
    error_code: code,
    ...(window === undefined
      ? {}
      : { strategy: window.strategy, date_from: window.dateFrom }),
  });
  const uid = account.uid;
  if (uid === null) {
    work.log({ fn: "eb-sync", step: "account_uid", code: "internal" });
    return failed("internal");
  }

  let window: SyncWindow;
  try {
    window = await step(
      "window",
      () => accountWindow(work.db, account, input.member.startDate),
    );
  } catch (error) {
    return failed(syncCode(error));
  }
  work.log({ fn: "eb-sync", step: "strategy", code: window.strategy });

  try {
    const saved = await step(
      "balances",
      () => saveBalances(work, client, account.id, uid),
    );
    work.log({ fn: "eb-sync", step: "balances_saved", count: saved });
  } catch (error) {
    // The previous balances stay; only a rate limit stops the account.
    if (error instanceof EbError && error.code === "rate_limited") {
      return failed("rate_limited", window);
    }
  }

  let download: { transactions: Transaction[]; historyFrom: string };
  try {
    download = await step(
      "transactions",
      () => downloadTransactions(work, client, uid, window, input.today),
    );
  } catch (error) {
    const code = syncCode(error);
    // The consent comes only from the session, never from the transactions.
    return failed(
      code === "consent_expired" || code === "consent_revoked"
        ? "bank_error"
        : code,
      window,
    );
  }
  work.log({
    fn: "eb-sync",
    step: "rows_downloaded",
    count: download.transactions.length,
  });

  try {
    const normalized = await step(
      "normalize",
      () =>
        normalizeRows(download.transactions, {
          aspspName: input.connection.aspspName,
          cashAccountType: account.cashAccountType,
          accountKind: account.kind,
        }),
    );
    work.log({
      fn: "eb-sync",
      step: "rows_invalid",
      count: normalized.invalid,
    });
    work.log({
      fn: "eb-sync",
      step: "amounts_rounded",
      count: normalized.rounded,
    });

    const counts = await step(
      "ingest",
      () =>
        ingest(
          work.ingestDb,
          account.id,
          normalized.rows,
          // A refused row would look like a row taken away by the bank.
          normalized.invalid === 0 ? download.historyFrom : null,
        ),
    );
    for (const name of INGEST_COUNTS) {
      work.log({ fn: "eb-sync", step: name, count: counts[name] });
    }
    return {
      account_id: account.id,
      status: "ok",
      strategy: window.strategy,
      date_from: window.dateFrom,
      history_from: download.historyFrom,
      history_incomplete: download.historyFrom > window.dateFrom,
      ...counts,
      amounts_rounded: normalized.rounded,
      rows_invalid: normalized.invalid,
    };
  } catch (error) {
    return failed(syncCode(error), window);
  }
}

/** The window of an account: first sync, or after the last successful one. */
async function accountWindow(
  db: Db,
  account: SyncAccount,
  startDate: string,
): Promise<SyncWindow> {
  const raw = await db.select("bank_raw_transactions", {
    select: "id",
    account_id: `eq.${account.id}`,
    limit: "1",
  });
  const firstSync = raw.length === 0;
  let lastSuccess: string | null = null;
  if (!firstSync) {
    const runs = await db.select("sync_runs", {
      select: "started_at",
      account_id: `eq.${account.id}`,
      status: "eq.ok",
      order: "started_at.desc",
      limit: "1",
    });
    const run: unknown = runs[0];
    if (run !== undefined) {
      const startedAt = isRecord(run) && typeof run.started_at === "string"
        ? Date.parse(run.started_at)
        : Number.NaN;
      if (Number.isNaN(startedAt)) throw new HttpError(500, "internal");
      lastSuccess = isoDay(startedAt);
    }
  }
  return syncWindow({ kind: account.kind, startDate, firstSync, lastSuccess });
}

/** All the balances of the account, the last value of each currency and type. */
async function saveBalances(
  work: Work,
  client: EnableBankingClient,
  accountId: string,
  uid: string,
): Promise<number> {
  const latest = new Map<string, LinkBalance>();
  for (const balance of linkBalances(await client.getBalances(uid))) {
    latest.set(`${balance.currency} ${balance.balance_type}`, balance);
  }
  if (latest.size === 0) return 0;
  const fetchedAt = new Date(work.now()).toISOString();
  await work.db.upsert(
    "account_balances",
    [...latest.values()].map((balance) => ({
      account_id: accountId,
      ...balance,
      fetched_at: fetchedAt,
    })),
    "account_id,currency,balance_type",
  );
  return latest.size;
}

/**
 * All the pages of the window; after `WRONG_TRANSACTIONS_PERIOD` the
 * shorter periods, until one is accepted. `historyFrom` is the date
 * obtained.
 */
async function downloadTransactions(
  work: Work,
  client: EnableBankingClient,
  uid: string,
  window: SyncWindow,
  today: string,
): Promise<{ transactions: Transaction[]; historyFrom: string }> {
  const dates = [window.dateFrom, ...shorterPeriods(window.dateFrom, today)];
  for (const [index, dateFrom] of dates.entries()) {
    try {
      const transactions = await client.getAllTransactions(
        uid,
        window.strategy === "longest"
          ? { dateFrom, strategy: "longest" }
          : { dateFrom },
      );
      return { transactions, historyFrom: dateFrom };
    } catch (error) {
      const shorter = error instanceof EbError &&
        error.code === "period_rejected" && index + 1 < dates.length;
      if (!shorter) throw error;
      work.log({ fn: "eb-sync", step: "period_retry", count: index + 1 });
    }
  }
  throw new EbError("period_rejected");
}

/** The rows for `ingest_bank_rows`; `invalid_row` rows are only counted. */
async function normalizeRows(
  transactions: readonly Transaction[],
  context: Parameters<typeof normalizeTransaction>[1],
): Promise<{ rows: IngestRow[]; invalid: number; rounded: number }> {
  const rows: IngestRow[] = [];
  let invalid = 0;
  let rounded = 0;
  for (const transaction of transactions) {
    let normalized: NormalizedTransaction;
    try {
      normalized = await normalizeTransaction(transaction, context);
    } catch (error) {
      if (error instanceof InvalidRowError) {
        invalid++;
        continue;
      }
      throw error;
    }
    if (normalized.amount_rounded) rounded++;
    rows.push(ingestRow(normalized));
  }
  return { rows, invalid, rounded };
}

/** The raw fields with the signed amount, and the fields of the movement. */
export function ingestRow(normalized: NormalizedTransaction): IngestRow {
  const { raw, movement } = normalized;
  return {
    entry_reference: raw.entry_reference,
    status: raw.status,
    booking_date: raw.booking_date,
    value_date: raw.value_date,
    transaction_date: raw.transaction_date,
    amount_cents: movement.amount_cents,
    currency: raw.currency,
    dedup_hash: raw.dedup_hash,
    payload: raw.payload,
    original_amount_cents: movement.original_amount_cents,
    original_currency: movement.original_currency,
    exchange_rate: movement.exchange_rate,
    description: movement.description,
    counterparty: movement.counterparty,
    counterparty_email: movement.counterparty_email,
    bank_code: movement.bank_code,
  };
}

async function ingest(
  db: Db,
  accountId: string,
  rows: IngestRow[],
  dateFrom: string | null,
): Promise<IngestCounts> {
  const result = await db.rpc("ingest_bank_rows", {
    account_id: accountId,
    rows,
    date_from: dateFrom,
  });
  const row: unknown = Array.isArray(result) ? result[0] : undefined;
  if (!isRecord(row)) throw new HttpError(500, "internal");
  const counts = {} as IngestCounts;
  for (const name of INGEST_COUNTS) {
    const value = row[name];
    if (typeof value !== "number" || !Number.isInteger(value) || value < 0) {
      throw new HttpError(500, "internal");
    }
    counts[name] = value;
  }
  return counts;
}

async function readConnection(db: Db, id: string): Promise<Connection> {
  const rows = await db.select("bank_connections", {
    select: "member_id,aspsp_name,session_id,uses_global_app",
    id: `eq.${id}`,
  });
  const row: unknown = rows[0];
  if (
    !isRecord(row) || typeof row.member_id !== "string" ||
    typeof row.aspsp_name !== "string" ||
    (row.session_id !== null && typeof row.session_id !== "string") ||
    typeof row.uses_global_app !== "boolean"
  ) {
    throw new HttpError(500, "internal");
  }
  return {
    memberId: row.member_id,
    aspspName: row.aspsp_name,
    sessionId: row.session_id,
    usesGlobalApp: row.uses_global_app,
  };
}

const ACCOUNT_KINDS: readonly string[] = ["bank", "card", "paypal"];

/** The accounts of the connection not archived, in a fixed order. */
async function readAccounts(db: Db, connectionId: string) {
  const rows = await db.select("accounts", {
    select: "id,provider_account_id,kind,cash_account_type",
    connection_id: `eq.${connectionId}`,
    archived_at: "is.null",
    order: "id",
  });
  return rows.map((row): SyncAccount => {
    if (
      !isRecord(row) || typeof row.id !== "string" ||
      typeof row.kind !== "string" || !ACCOUNT_KINDS.includes(row.kind) ||
      (row.provider_account_id !== null &&
        typeof row.provider_account_id !== "string") ||
      (row.cash_account_type !== null &&
        typeof row.cash_account_type !== "string")
    ) {
      throw new HttpError(500, "internal");
    }
    return {
      id: row.id,
      uid: row.provider_account_id === "" ? null : row.provider_account_id,
      kind: row.kind as LinkedAccountKind,
      cashAccountType: row.cash_account_type,
    };
  });
}

/**
 * The code of a consent that no longer works, from the session: null when
 * it is authorized and still valid.
 */
export function consentCode(
  session: GetSessionResponse,
  nowMs: number,
): SyncErrorCode | null {
  switch (session.status) {
    case "AUTHORIZED": {
      const access: unknown = session.access;
      const validUntil = isRecord(access) ? access.valid_until : undefined;
      const until = typeof validUntil === "string"
        ? Date.parse(validUntil)
        : Number.NaN;
      return !Number.isNaN(until) && until <= nowMs ? "consent_expired" : null;
    }
    case "EXPIRED":
      return "consent_expired";
    case "REVOKED":
    case "CLOSED":
    case "CANCELLED":
    case "INVALID":
      return "consent_revoked";
    default:
      return "bank_error";
  }
}

/** The code of a failure for `sync_runs` (section 4). */
function syncCode(error: unknown): SyncErrorCode {
  if (error instanceof EbError) return error.code;
  if (error instanceof InvalidBalanceError) return "bank_error";
  if (error instanceof HttpError && error.code === "no_credentials") {
    return "no_credentials";
  }
  return "internal";
}

/** `longest` when an account asked for it, else `default`; null without. */
function runStrategy(accounts: readonly AccountResult[]): Strategy | null {
  const strategies = accounts.map((account) => account.strategy);
  if (strategies.includes("longest")) return "longest";
  return strategies.includes("default") ? "default" : null;
}
