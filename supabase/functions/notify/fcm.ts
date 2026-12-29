/**
 * Firebase Cloud Messaging, HTTP v1 (notifiche.md, section 4): the access
 * token from the service account (JWT RS256, one hour), and one message for
 * each device. The key, the addresses and the texts are never logged.
 */

import { importPrivateKey } from "../_shared/eb/jwt.ts";
import { HttpError, isRecord } from "../_shared/http.ts";
import type { NotificationText } from "./texts.ts";

export const GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token";
export const FCM_URL = "https://fcm.googleapis.com/v1/projects";
const SCOPE = "https://www.googleapis.com/auth/firebase.messaging";

/** How long Google has to answer a request. */
const TIMEOUT_MS = 8000;

/** A notification not delivered within a day is no longer news. */
const TTL = "86400s";

export interface ServiceAccount {
  projectId: string;
  clientEmail: string;
  privateKey: string;
}

/** The secret `FCM_SERVICE_ACCOUNT`: the JSON of the service account. */
export function serviceAccountOf(value: string | undefined): ServiceAccount {
  let json: unknown;
  try {
    json = JSON.parse(value ?? "");
  } catch {
    throw new HttpError(500, "fcm_not_configured");
  }
  if (
    !isRecord(json) || typeof json.client_email !== "string" ||
    typeof json.private_key !== "string" ||
    typeof json.project_id !== "string" ||
    !/^[a-z0-9-]+$/.test(json.project_id)
  ) {
    throw new HttpError(500, "fcm_not_configured");
  }
  return {
    projectId: json.project_id,
    clientEmail: json.client_email,
    privateKey: json.private_key,
  };
}

export type SendOutcome = "sent" | "dead" | "retry";

export class Fcm {
  readonly #account: ServiceAccount;
  readonly #fetch: typeof fetch;
  readonly #accessToken: string;
  readonly #onFailure: (code: string) => void;

  private constructor(
    account: ServiceAccount,
    accessToken: string,
    fetcher: typeof fetch,
    onFailure: (code: string) => void,
  ) {
    this.#onFailure = onFailure;
    this.#account = account;
    this.#accessToken = accessToken;
    this.#fetch = fetcher;
  }

  /** [onFailure] hears the code of each refusal of FCM, for the logs. */
  static async signIn(
    account: ServiceAccount,
    now: number,
    fetcher: typeof fetch,
    onFailure: (code: string) => void = () => {},
  ): Promise<Fcm> {
    const response = await fetcher(GOOGLE_TOKEN_URL, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
        assertion: await assertionOf(account, now),
      }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const answer: unknown = await response.json().catch(() => null);
    if (
      !response.ok || !isRecord(answer) ||
      typeof answer.access_token !== "string"
    ) {
      throw new HttpError(502, "fcm_sign_in_failed");
    }
    return new Fcm(account, answer.access_token, fetcher, onFailure);
  }

  /**
   * Sends [text] to the Firebase Installation ID of a device: `dead` when
   * FCM no longer knows it, `retry` when it may work later.
   */
  async send(address: string, text: NotificationText): Promise<SendOutcome> {
    let response: Response;
    try {
      response = await this.#fetch(
        `${FCM_URL}/${this.#account.projectId}/messages:send`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${this.#accessToken}`,
            "Content-Type": "application/json",
          },
          body: JSON.stringify({ message: messageOf(address, text) }),
          signal: AbortSignal.timeout(TIMEOUT_MS),
        },
      );
    } catch {
      this.#onFailure("fcm_unreachable");
      return "retry";
    }
    const body = await response.text().catch(() => "");
    if (response.ok) return "sent";
    // 404 UNREGISTERED: the app is gone, or registered again.
    if (response.status === 404 && body.includes("UNREGISTERED")) return "dead";
    this.#onFailure(`fcm_${response.status}`);
    return "retry";
  }
}

/** The message of FCM: on the lock screen Android hides its text. */
export function messageOf(fid: string, text: NotificationText) {
  return {
    fid,
    notification: { title: text.title, body: text.body },
    data: text.link === undefined ? {} : { link: text.link },
    android: {
      priority: "HIGH",
      ttl: text.ttl === undefined ? TTL : `${text.ttl}s`,
      notification: {
        channel_id: text.channel,
        visibility: "PRIVATE",
      },
    },
  };
}

async function assertionOf(
  account: ServiceAccount,
  now: number,
): Promise<string> {
  let key: CryptoKey;
  try {
    key = await importPrivateKey(account.privateKey);
  } catch {
    throw new HttpError(500, "fcm_not_configured");
  }
  const issuedAt = Math.floor(now / 1000);
  const input = [
    { alg: "RS256", typ: "JWT" },
    {
      iss: account.clientEmail,
      scope: SCOPE,
      aud: GOOGLE_TOKEN_URL,
      iat: issuedAt,
      exp: issuedAt + 3600,
    },
  ].map((part) => base64Url(new TextEncoder().encode(JSON.stringify(part))))
    .join(".");
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(input),
  );
  return `${input}.${base64Url(new Uint8Array(signature))}`;
}

function base64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
