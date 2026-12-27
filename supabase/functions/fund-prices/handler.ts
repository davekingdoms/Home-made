/**
 * `fund-prices` (investimenti.md, section 6): the automatic prices of the
 * investments, from the public page of the asset manager.
 *
 * - From the daily job (`x-sync-secret`, or a secret key in `apikey`): one
 *   reading of the page for all the investments with the automatic price
 *   on. Each one keeps its price, or why it was not read. The answer comes
 *   before the reading, which goes on with `waitUntil`.
 * - From the owner of an investment (JWT) with `{investment_id}`: finds the
 *   fund from its ISIN, turns the automatic price on and saves the last
 *   price; already on, it reads it again. Answer: `{ok, result}` with
 *   `saved`, `waiting` or `unchanged`.
 *
 * The logs have only steps, codes and counts.
 */

import { authenticate } from "../_shared/auth.ts";
import { Db, DbError } from "../_shared/db.ts";
import { publishableKey, supabaseEnv } from "../_shared/env.ts";
import type { Handler, HandlerDeps } from "../_shared/handler.ts";
import {
  errorResponse,
  HttpError,
  isRecord,
  jsonResponse,
  methodNotAllowed,
  okResponse,
  readJsonObject,
  UUID,
} from "../_shared/http.ts";
import { isJobCall } from "../_shared/job_auth.ts";
import { consoleLogger, stepper } from "../_shared/log.ts";
import {
  findFund,
  type Quote,
  readQuotes,
  TIMEOUT_MS,
} from "./euromobiliare.ts";

const SOURCE = "euromobiliare";

/** The refusals of the database, for the app. */
const REFUSALS: Record<string, number> = {
  not_found: 404,
  auto_price_not_allowed: 403,
  investment_archived: 409,
  isin_required: 409,
  isin_changed: 409,
};

export function createHandler(deps: HandlerDeps): Handler {
  const log = deps.log ?? consoleLogger;
  const fetcher = deps.fetch ?? fetch;

  /** The daily reading, for every investment. */
  async function readAll(db: Db, step: ReturnType<typeof stepper>) {
    const counts = { saved: 0, waiting: 0, unchanged: 0, failed: 0 };
    const investments = await step(
      "list",
      async () => investmentsOf(await db.rpc("auto_prices_to_read")),
    );
    if (investments.length === 0) return counts;
    let quotes: Map<string, Quote> | null = null;
    try {
      quotes = await step(
        "page",
        () => readQuotes(fetcher, AbortSignal.timeout(TIMEOUT_MS)),
      );
    } catch {
      // Every investment keeps the failure, and its last price.
    }
    for (const { id, ref } of investments) {
      const quote = quotes?.get(ref);
      try {
        const outcome = await step("save", () =>
          db.rpc("record_auto_price", {
            investment_id: id,
            source_ref: ref,
            price_date: quote?.date ?? null,
            price: quote?.price ?? null,
            error: quote !== undefined
              ? null
              : quotes === null
              ? "unavailable"
              : "fund_missing",
          }));
        counts[outcomeOf(outcome)]++;
      } catch {
        // The others go on; the step has left its code.
        counts.failed++;
      }
    }
    for (const [name, count] of Object.entries(counts)) {
      log({ fn: "fund-prices", step: name, count });
    }
    return counts;
  }

  return async (request) => {
    const step = stepper("fund-prices", log);
    if (request.method !== "POST") {
      log({ fn: "fund-prices", step: "method", code: "method_not_allowed" });
      return methodNotAllowed("POST");
    }
    try {
      const env = await step("env", () => ({
        ...supabaseEnv(deps.env),
        publishable: publishableKey(deps.env),
      }));
      const db = new Db({
        url: env.url,
        apikey: env.secretKey,
        fetch: deps.fetch,
      });

      if (await step("job", () => isJobCall(request, db, env.secretKeys))) {
        const work = readAll(db, step);
        if (deps.waitUntil === undefined) return okResponse(await work);
        deps.waitUntil(work.catch(() => {}));
        return jsonResponse(202, { ok: true });
      }

      await step("auth", () =>
        authenticate(request, {
          supabaseUrl: env.url,
          secretKeys: env.secretKeys,
          publishableKey: env.publishable,
          fetch: deps.fetch,
        }));
      const id = await step(
        "body",
        async () => investmentIdOf(await readJsonObject(request)),
      );
      // As the owner: the database says whether this account can.
      const owner = new Db({
        url: env.url,
        apikey: env.publishable,
        bearer: request.headers.get("Authorization")!
          .slice("Bearer ".length).trim(),
        fetch: deps.fetch,
      });
      const fund = await step(
        "request",
        async () =>
          fundOf(await owner.rpc("auto_price_request", { investment_id: id })),
      );
      const signal = AbortSignal.timeout(TIMEOUT_MS);
      const quotes = await step("page", () => readQuotes(fetcher, signal));
      const quote = await step("find", async () => {
        // Already on: the fund is known, whatever name it has now.
        const known = fund.ref === null ? undefined : quotes.get(fund.ref);
        const found = known ?? await findFund(fund, quotes, fetcher, signal);
        if (found === null) throw new HttpError(404, "fund_not_found");
        return found;
      });
      const result = await step("save", () =>
        db.rpc("start_auto_price", {
          investment_id: id,
          isin: fund.isin,
          source: SOURCE,
          source_ref: quote.ref,
          price_date: quote.date,
          price: quote.price,
        }));
      return okResponse({ result: outcomeOf(result) });
    } catch (error) {
      return toResponse(error);
    }
  };
}

type Outcome = "saved" | "waiting" | "unchanged" | "failed";

function outcomeOf(value: unknown): Outcome {
  if (
    value === "saved" || value === "waiting" || value === "unchanged" ||
    value === "failed"
  ) return value;
  throw new HttpError(500, "internal");
}

function investmentIdOf(body: Record<string, unknown>): string {
  const { investment_id: id, ...others } = body;
  if (
    typeof id !== "string" || !UUID.test(id) || Object.keys(others).length > 0
  ) {
    throw new HttpError(400, "invalid_request");
  }
  return id;
}

function fundOf(
  row: unknown,
): { name: string; isin: string; ref: string | null } {
  if (
    !isRecord(row) || typeof row.name !== "string" ||
    typeof row.isin !== "string"
  ) {
    throw new HttpError(500, "internal");
  }
  return {
    name: row.name,
    isin: row.isin,
    ref: typeof row.source_ref === "string" ? row.source_ref : null,
  };
}

function investmentsOf(rows: unknown): { id: string; ref: string }[] {
  if (!Array.isArray(rows)) throw new HttpError(500, "internal");
  return rows.map((row) => {
    if (
      !isRecord(row) || typeof row.investment_id !== "string" ||
      typeof row.source_ref !== "string"
    ) {
      throw new HttpError(500, "internal");
    }
    return { id: row.investment_id, ref: row.source_ref };
  });
}

function toResponse(error: unknown): Response {
  if (error instanceof HttpError) {
    return errorResponse(error.status, error.code);
  }
  if (error instanceof DbError) {
    const status = REFUSALS[error.code];
    return status === undefined
      ? errorResponse(502, "database_unavailable")
      : errorResponse(status, error.code);
  }
  return errorResponse(500, "internal");
}
