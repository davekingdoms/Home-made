/**
 * Step 4 of `eb-sync` (sincronizzazione.md, 4 and 7.6): the payments of the
 * savings plans of the owner of the connection, after the manual matches.
 * `match_investment_plans` does everything in Postgres under the lock of
 * the member. Returns how many movements it linked.
 */

import type { Db } from "../_shared/db.ts";
import { HttpError } from "../_shared/http.ts";
import { windowStart } from "../_shared/match/transfers.ts";

/** The plan payments of a member after a sync made on `today` (`YYYY-MM-DD`). */
export async function memberPlanPayments(
  db: Db,
  memberId: string,
  today: string,
): Promise<number> {
  const linked = await db.rpc("match_investment_plans", {
    member_id: memberId,
    since: windowStart(today),
  });
  if (
    typeof linked !== "number" || !Number.isInteger(linked) || linked < 0
  ) {
    throw new HttpError(500, "internal");
  }
  return linked;
}
