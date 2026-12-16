/**
 * `eb-credentials` (sincronizzazione.md, section 2): the Enable Banking
 * application of a person, from the app (JWT) or from the service.
 *
 * `POST` with `{member_id?, app_id, private_key}` (`member_id` only from the
 * service) saves or replaces it. The key is proved first, by signing a JWT
 * and calling `GET /aspsps` with it: a key or an authorization refused is
 * `400 invalid_credentials` and nothing is saved. When it replaces another
 * application, the sessions of the old one are revoked on Enable Banking
 * (best effort) and `eb_save_credentials` stops their connections as
 * revoked consents, to renew. Answer: `{ok, connections_stopped}`.
 *
 * `DELETE` with `{member_id?}` revokes the sessions of the own application
 * (best effort), then `eb_delete_credentials` deletes it (and its key from
 * Vault) and stops its connections. Answer: `{ok, deleted}`; without
 * credentials `deleted` is false.
 *
 * The key never appears in a response, a log or an error.
 */

import { authenticate } from "../_shared/auth.ts";
import { memberCredentials } from "../_shared/credentials.ts";
import { Db } from "../_shared/db.ts";
import type { EnableBankingClient } from "../_shared/eb/client.ts";
import { EbError } from "../_shared/eb/errors.ts";
import { newEbClient } from "../_shared/eb/factory.ts";
import { publishableKey, supabaseEnv } from "../_shared/env.ts";
import type { Handler, HandlerDeps } from "../_shared/handler.ts";
import {
  errorResponse,
  HttpError,
  isRecord,
  methodNotAllowed,
  okResponse,
  readJsonObject,
} from "../_shared/http.ts";
import { codeOf, consoleLogger, type Logger, stepper } from "../_shared/log.ts";
import { callerMemberId, serviceMember } from "../_shared/member.ts";

/** Same limit as `eb_set_credentials`. */
export const MAX_PRIVATE_KEY_BYTES = 16 * 1024;
const MAX_APP_ID_LENGTH = 200;
const PEM_HEADER = /-----BEGIN [A-Z ]*PRIVATE KEY-----/;

export function createHandler(deps: HandlerDeps): Handler {
  const log = deps.log ?? consoleLogger;
  const newClient = deps.newEbClient ?? newEbClient;

  return async (request) => {
    const step = stepper("eb-credentials", log);
    if (request.method !== "POST" && request.method !== "DELETE") {
      log({ fn: "eb-credentials", step: "method", code: "method_not_allowed" });
      return methodNotAllowed("POST, DELETE");
    }
    try {
      const { supabase, publishable } = await step("env", () => ({
        supabase: supabaseEnv(deps.env),
        publishable: publishableKey(deps.env),
      }));
      const caller = await step("auth", () =>
        authenticate(request, {
          supabaseUrl: supabase.url,
          secretKeys: supabase.secretKeys,
          publishableKey: publishable,
          fetch: deps.fetch,
        }));
      const body = await step("body", () => readJsonObject(request));
      const memberId = await step("body", () => callerMemberId(caller, body));
      const db = new Db({
        url: supabase.url,
        apikey: supabase.secretKey,
        fetch: deps.fetch,
      });

      if (request.method === "DELETE") {
        const member = await step(
          "member",
          () => serviceMember(db, memberId),
        );
        const current = await step(
          "current",
          () => ownCredentials(db, member.userId),
        );
        if (current !== null) {
          const client = newClient({
            appId: current.appId,
            privateKey: current.privateKey,
            fetch: deps.fetch,
          });
          await revokeSessions(db, client, member.userId, log);
        }
        const deleted = await step(
          "delete",
          () => db.rpc("eb_delete_credentials", { user_id: member.userId }),
        );
        return okResponse({ deleted: deleted === true });
      }

      const { appId, privateKey } = await step("body", () => credentials(body));
      const member = await step("member", () => serviceMember(db, memberId));

      // A client of this request only, with the credentials received.
      await step("check", async () => {
        try {
          const client = newClient({ appId, privateKey, fetch: deps.fetch });
          await client.getAspsps();
        } catch (error) {
          if (
            error instanceof EbError && error.code === "invalid_credentials"
          ) {
            throw new HttpError(400, "invalid_credentials");
          }
          throw error;
        }
      });

      // Another application: its sessions cannot be used by the new one.
      const current = await step(
        "current",
        () => ownCredentials(db, member.userId),
      );
      if (current !== null && current.appId !== appId) {
        const client = newClient({
          appId: current.appId,
          privateKey: current.privateKey,
          fetch: deps.fetch,
        });
        await revokeSessions(db, client, member.userId, log);
      }

      const stopped = await step("save", () =>
        db.rpc("eb_save_credentials", {
          user_id: member.userId,
          app_id: appId,
          private_key: privateKey,
        }));
      return okResponse({
        connections_stopped: typeof stopped === "number" ? stopped : 0,
      });
    } catch (error) {
      return toResponse(error);
    }
  };
}

/** The own application of a person, or null without one. */
async function ownCredentials(db: Db, userId: string) {
  try {
    return await memberCredentials(db, undefined, userId, "own");
  } catch (error) {
    if (error instanceof HttpError && error.code === "no_credentials") {
      return null;
    }
    throw error;
  }
}

/**
 * Revokes on Enable Banking the sessions of the own application of a
 * person that are not stopped, one by one. A failure leaves only its code
 * in the log and does not stop the others nor the request: the session
 * then expires by itself, and its connection stops anyway.
 */
async function revokeSessions(
  db: Db,
  client: EnableBankingClient,
  userId: string,
  log: Logger,
): Promise<void> {
  let rows: unknown;
  try {
    rows = await db.rpc("eb_credential_sessions", { user_id: userId });
  } catch (error) {
    log({ fn: "eb-credentials", step: "sessions", code: codeOf(error) });
    return;
  }
  const sessions = Array.isArray(rows)
    ? rows.flatMap((row) =>
      isRecord(row) && typeof row.session_id === "string"
        ? [row.session_id]
        : []
    )
    : [];
  let revoked = 0;
  for (const sessionId of sessions) {
    try {
      await client.deleteSession(sessionId);
      revoked++;
    } catch (error) {
      log({ fn: "eb-credentials", step: "revoke", code: codeOf(error) });
    }
  }
  log({ fn: "eb-credentials", step: "revoked", count: revoked });
}

/** `app_id` and `private_key` of the body, checked for shape and size. */
function credentials(body: Record<string, unknown>) {
  const appId = body.app_id;
  const privateKey = body.private_key;
  if (
    typeof appId !== "string" || appId.trim() === "" ||
    appId.trim().length > MAX_APP_ID_LENGTH ||
    typeof privateKey !== "string" ||
    new TextEncoder().encode(privateKey).length > MAX_PRIVATE_KEY_BYTES ||
    !PEM_HEADER.test(privateKey)
  ) {
    throw new HttpError(400, "invalid_request");
  }
  return { appId: appId.trim(), privateKey };
}

function toResponse(error: unknown): Response {
  if (error instanceof HttpError) {
    return errorResponse(error.status, error.code);
  }
  if (error instanceof EbError) return errorResponse(502, error.code);
  return errorResponse(500, "internal");
}
