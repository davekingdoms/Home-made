/**
 * Step 4 of `eb-sync` (sincronizzazione.md, 4 and 7.4): the manual matches
 * of the owner of the connection, after the automatic transfers.
 * `apply_manual_matches` does everything in Postgres under the lock of the
 * member: the bank side of the manual transfers waiting for it, the manual
 * movements without account merged into the imported ones, the cash
 * withdrawals recognised by their bank code. Returns its three counts.
 */

import type { Db } from "../_shared/db.ts";
import { HttpError, isRecord } from "../_shared/http.ts";
import { windowStart } from "../_shared/match/transfers.ts";

/** The counts of `apply_manual_matches`. */
export interface ManualCounts {
  /** Bank sides linked to the manual transfers waiting for them. */
  linked: number;
  /** Manual movements without account merged into imported ones. */
  merged: number;
  /** Cash withdrawals recognised by their bank code. */
  withdrawals: number;
}

export const NO_MANUAL: ManualCounts = { linked: 0, merged: 0, withdrawals: 0 };

/** The manual matches of a member after a sync made on `today` (`YYYY-MM-DD`). */
export async function memberManualMatches(
  db: Db,
  memberId: string,
  today: string,
): Promise<ManualCounts> {
  return parseManualCounts(
    await db.rpc("apply_manual_matches", {
      member_id: memberId,
      since: windowStart(today),
    }),
  );
}

const isCount = (value: unknown): value is number =>
  typeof value === "number" && Number.isInteger(value) && value >= 0;

/** The answer of `apply_manual_matches`, checked field by field. */
export function parseManualCounts(value: unknown): ManualCounts {
  if (
    !isRecord(value) || !isCount(value.linked) || !isCount(value.merged) ||
    !isCount(value.withdrawals)
  ) {
    throw new HttpError(500, "internal");
  }
  return {
    linked: value.linked,
    merged: value.merged,
    withdrawals: value.withdrawals,
  };
}
