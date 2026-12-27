/** Authentication of the calls of the scheduled jobs. */

import { matchesAnyKey } from "./auth.ts";
import type { Db } from "./db.ts";
import { HttpError } from "./http.ts";

const MAX_SECRET_LENGTH = 512;

/** True with a secret key in `apikey`, or the secret of the jobs. */
export async function isJobCall(
  request: Request,
  db: Db,
  secretKeys: readonly string[],
): Promise<boolean> {
  const apikey = request.headers.get("apikey");
  if (apikey !== null && await matchesAnyKey(apikey, secretKeys)) return true;
  const secret = request.headers.get("x-sync-secret");
  return secret !== null && secret !== "" &&
    secret.length <= MAX_SECRET_LENGTH &&
    await db.rpc("sync_secret_matches", { secret }) === true;
}

/** Only the jobs: anything else is `401`. */
export async function authorizeJob(
  request: Request,
  db: Db,
  secretKeys: readonly string[],
): Promise<void> {
  if (!await isJobCall(request, db, secretKeys)) {
    throw new HttpError(401, "unauthorized");
  }
}
