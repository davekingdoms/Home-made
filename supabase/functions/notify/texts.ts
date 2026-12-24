/**
 * The texts of the notifications (notifiche.md, section 3), by kind. Never
 * an amount, a bank or a counterparty.
 */

import { isRecord } from "../_shared/http.ts";

export interface NotificationText {
  title: string;
  body: string;
  /** Channel of Android, one for each switch of I11. */
  channel: string;
  /** What the tap opens: a path of the app, or an address. */
  link?: string;
}

/** Null for a kind, or for data, that this version does not know. */
export function textOf(kind: string, data: unknown): NotificationText | null {
  if (!isRecord(data)) return null;
  switch (kind) {
    case "new_movements": {
      const count = data.count;
      if (typeof count !== "number" || !Number.isInteger(count) || count < 1) {
        return null;
      }
      return {
        title: count === 1 ? "1 nuovo movimento" : `${count} nuovi movimenti`,
        body: count === 1
          ? "Tocca per classificarlo."
          : "Tocca per classificarli.",
        channel: "movements",
        link: "/finance/transactions",
      };
    }
    case "app_release": {
      const { version, url } = data;
      if (typeof version !== "string") return null;
      return {
        title: "Nuova versione di Home-made",
        body: `La versione ${version} è pronta da installare.`,
        channel: "updates",
        ...(typeof url === "string" ? { link: url } : {}),
      };
    }
    default:
      return null;
  }
}
