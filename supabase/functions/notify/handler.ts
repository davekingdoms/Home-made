/**
 * `notify` (notifiche.md, section 4): sends the queue of the push
 * notifications. `POST` with no parameters, from the jobs (`x-sync-secret`)
 * or with a secret key of the project in `apikey`; anything else is `401`.
 *
 * `claim_notifications` gives the notifications with the devices of each
 * person and keeps them for five minutes; each one is closed with
 * `finish_notification`: `sent` when at least one device has it,
 * `no_device` without devices. One that no device could take for now stays
 * in the queue. The answer has only counts.
 */

import { matchesAnyKey } from "../_shared/auth.ts";
import { Db, DbError } from "../_shared/db.ts";
import { supabaseEnv } from "../_shared/env.ts";
import type { Handler, HandlerDeps } from "../_shared/handler.ts";
import {
  errorResponse,
  HttpError,
  isRecord,
  methodNotAllowed,
  okResponse,
} from "../_shared/http.ts";
import { consoleLogger, stepper } from "../_shared/log.ts";
import { Fcm, serviceAccountOf } from "./fcm.ts";
import { textOf } from "./texts.ts";

const MAX_SECRET_LENGTH = 512;

interface Device {
  id: string;
  token: string;
}

interface Claimed {
  id: string;
  kind: string;
  data: unknown;
  devices: Device[];
}

export function createHandler(deps: HandlerDeps): Handler {
  const log = deps.log ?? consoleLogger;
  const now = deps.now ?? Date.now;
  const fetcher = deps.fetch ?? fetch;

  return async (request) => {
    const step = stepper("notify", log);
    if (request.method !== "POST") {
      log({ fn: "notify", step: "method", code: "method_not_allowed" });
      return methodNotAllowed("POST");
    }
    try {
      const env = await step("env", () => supabaseEnv(deps.env));
      const db = new Db({
        url: env.url,
        apikey: env.secretKey,
        fetch: deps.fetch,
      });
      await step("auth", () => authorize(request, db, env.secretKeys));
      // Before the claim: without the key the queue stays as it is.
      const account = await step(
        "account",
        () => serviceAccountOf(deps.env("FCM_SERVICE_ACCOUNT")),
      );
      const claimed = await step(
        "claim",
        async () => claimedOf(await db.rpc("claim_notifications")),
      );
      const counts = { sent: 0, no_device: 0, failed: 0, waiting: 0 };
      if (claimed.length === 0) return okResponse(counts);

      const fcm = claimed.some((one) => one.devices.length > 0)
        ? await step("sign_in", () => Fcm.signIn(account, now(), fetcher))
        : null;
      for (const one of claimed) {
        const text = textOf(one.kind, one.data);
        const dead: Device[] = [];
        let sent = 0;
        let retry = 0;
        if (text !== null && fcm !== null) {
          const outcomes = await Promise.all(
            one.devices.map((device) => fcm.send(device.token, text)),
          );
          outcomes.forEach((outcome, i) => {
            if (outcome === "sent") sent++;
            else if (outcome === "retry") retry++;
            else dead.push(one.devices[i]!);
          });
        }
        if (sent === 0 && retry > 0) {
          counts.waiting++;
          continue;
        }
        const status = text === null
          ? "failed"
          : sent > 0
          ? "sent"
          : "no_device";
        await step("finish", () =>
          db.rpc("finish_notification", {
            notification_id: one.id,
            status,
            dead_devices: dead,
          }));
        counts[status]++;
      }
      for (const [name, count] of Object.entries(counts)) {
        log({ fn: "notify", step: name, count });
      }
      return okResponse(counts);
    } catch (error) {
      if (error instanceof HttpError) {
        return errorResponse(error.status, error.code);
      }
      return error instanceof DbError
        ? errorResponse(502, "database_unavailable")
        : errorResponse(500, "internal");
    }
  };
}

/** A secret key in `apikey`, or the secret of the jobs. */
async function authorize(
  request: Request,
  db: Db,
  secretKeys: readonly string[],
): Promise<void> {
  const apikey = request.headers.get("apikey");
  if (apikey !== null && await matchesAnyKey(apikey, secretKeys)) return;
  const secret = request.headers.get("x-sync-secret");
  if (
    secret !== null && secret !== "" && secret.length <= MAX_SECRET_LENGTH &&
    await db.rpc("sync_secret_matches", { secret }) === true
  ) {
    return;
  }
  throw new HttpError(401, "unauthorized");
}

function claimedOf(rows: unknown): Claimed[] {
  if (!Array.isArray(rows)) throw new HttpError(500, "internal");
  return rows.map((row) => {
    if (
      !isRecord(row) || typeof row.id !== "string" ||
      typeof row.kind !== "string" || !Array.isArray(row.devices)
    ) {
      throw new HttpError(500, "internal");
    }
    return {
      id: row.id,
      kind: row.kind,
      data: row.data,
      devices: row.devices.filter((device): device is Device =>
        isRecord(device) && typeof device.id === "string" &&
        typeof device.token === "string"
      ),
    };
  });
}
