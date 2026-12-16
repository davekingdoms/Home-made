/**
 * `eb-banks` (sincronizzazione.md, section 3; screen H4, step 1): the banks
 * a person can link, read from `GET /aspsps` with her own application (or
 * the global one, as `eb-link-start` does). `POST` with
 * `{member_id?, aspsp_country?}` (`member_id` only from the service;
 * country `IT` by default).
 *
 * Only the banks for private persons (`psu_types` with `personal`) and with
 * a usable consent validity; sorted by name. For each: `name`, `country`,
 * `logo` (an https URL, else null), `maximum_consent_validity` (seconds,
 * for the date on step 2) and `beta`. Answer: `{ok, banks}`.
 */

import { authenticate } from "../_shared/auth.ts";
import { memberCredentials } from "../_shared/credentials.ts";
import { Db } from "../_shared/db.ts";
import { EbError } from "../_shared/eb/errors.ts";
import { newEbClient } from "../_shared/eb/factory.ts";
import type { AspspData } from "../_shared/eb/types.ts";
import { globalApp, publishableKey, supabaseEnv } from "../_shared/env.ts";
import type { Handler, HandlerDeps } from "../_shared/handler.ts";
import {
  errorResponse,
  HttpError,
  methodNotAllowed,
  okResponse,
  readJsonObject,
} from "../_shared/http.ts";
import { consoleLogger, stepper } from "../_shared/log.ts";
import { callerMemberId, serviceMember } from "../_shared/member.ts";

/** Same margin as `eb-link-start`: a shorter consent cannot be asked. */
const CONSENT_MARGIN_SECONDS = 10 * 60;
const COUNTRY = /^[A-Z]{2}$/;
const MAX_NAME_LENGTH = 200;
const MAX_LOGO_LENGTH = 2000;

export interface Bank {
  name: string;
  country: string;
  logo: string | null;
  maximum_consent_validity: number;
  beta: boolean;
}

export function createHandler(deps: HandlerDeps): Handler {
  const log = deps.log ?? consoleLogger;
  const newClient = deps.newEbClient ?? newEbClient;

  return async (request) => {
    const step = stepper("eb-banks", log);
    if (request.method !== "POST") {
      log({ fn: "eb-banks", step: "method", code: "method_not_allowed" });
      return methodNotAllowed("POST");
    }
    try {
      const env = await step("env", () => ({
        supabase: supabaseEnv(deps.env),
        publishable: publishableKey(deps.env),
        global: globalApp(deps.env),
      }));
      const caller = await step("auth", () =>
        authenticate(request, {
          supabaseUrl: env.supabase.url,
          secretKeys: env.supabase.secretKeys,
          publishableKey: env.publishable,
          fetch: deps.fetch,
        }));
      const { memberId, country } = await step("body", async () => {
        const body = await readJsonObject(request);
        return {
          memberId: callerMemberId(caller, body),
          country: countryOf(body),
        };
      });
      const db = new Db({
        url: env.supabase.url,
        apikey: env.supabase.secretKey,
        fetch: deps.fetch,
      });
      const member = await step("member", () => serviceMember(db, memberId));
      const client = await step("credentials", async () => {
        const credentials = await memberCredentials(
          db,
          env.global,
          member.userId,
        );
        // A client of this request and person only.
        return newClient({
          appId: credentials.appId,
          privateKey: credentials.privateKey,
          fetch: deps.fetch,
        });
      });
      const banks = await step("banks", async () => {
        const { aspsps } = await client.getAspsps(country);
        return aspsps.flatMap((aspsp) => bankOf(aspsp, country))
          .sort((a, b) => a.name.localeCompare(b.name, "it"));
      });
      log({ fn: "eb-banks", step: "count", count: banks.length });
      return okResponse({ banks });
    } catch (error) {
      return toResponse(error);
    }
  };
}

/** `aspsp_country` of the body, `IT` when missing. */
function countryOf(body: Record<string, unknown>): string {
  const country = body.aspsp_country ?? "IT";
  if (typeof country !== "string" || !COUNTRY.test(country)) {
    throw new HttpError(400, "invalid_request");
  }
  return country;
}

/** The bank as the app sees it, or nothing if it cannot be linked. */
function bankOf(aspsp: AspspData, country: string): Bank[] {
  const name = aspsp.name;
  const validity = aspsp.maximum_consent_validity;
  if (
    typeof name !== "string" || name.trim() === "" ||
    name.length > MAX_NAME_LENGTH ||
    aspsp.country !== country ||
    !Array.isArray(aspsp.psu_types) || !aspsp.psu_types.includes("personal") ||
    typeof validity !== "number" || !Number.isFinite(validity) ||
    validity <= CONSENT_MARGIN_SECONDS
  ) {
    return [];
  }
  return [{
    name,
    country,
    logo: logoOf(aspsp.logo),
    maximum_consent_validity: Math.floor(validity),
    beta: aspsp.beta === true,
  }];
}

/** An https URL of a logo, or null. */
function logoOf(value: unknown): string | null {
  if (typeof value !== "string" || value.length > MAX_LOGO_LENGTH) return null;
  try {
    return new URL(value).protocol === "https:" ? value : null;
  } catch {
    return null;
  }
}

function toResponse(error: unknown): Response {
  if (error instanceof HttpError) {
    return errorResponse(error.status, error.code);
  }
  if (error instanceof EbError) return errorResponse(502, error.code);
  return errorResponse(500, "internal");
}
