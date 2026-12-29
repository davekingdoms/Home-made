/**
 * The texts of the notifications (notifiche.md, section 3), by kind. The
 * ones of the bank movements and of the versions never have an amount, a
 * bank or a counterparty; the ones on what the members do together say them,
 * and the ones of the animals say the animal and the reminder, or the
 * medicine.
 */

import { isRecord } from "../_shared/http.ts";

export interface NotificationText {
  title: string;
  body: string;
  /** Channel of Android, one for each switch of I11. */
  channel: string;
  /** What the tap opens: a path of the app, or an address. */
  link?: string;
  /** Seconds it is worth on a device that is off; a day without it. */
  ttl?: number;
}

type Data = Record<string, unknown>;

const TRANSACTIONS = "/finance/transactions";
const BALANCES = "/finance/summary/balances";
const PIGGY_BANKS = "/finance/summary/savings";
const ANALYSIS = "/finance/analytics";
const PETS = "/pets";
const MONTHS = [
  "gen",
  "feb",
  "mar",
  "apr",
  "mag",
  "giu",
  "lug",
  "ago",
  "set",
  "ott",
  "nov",
  "dic",
];

const MONTH_NAMES = [
  "Gennaio",
  "Febbraio",
  "Marzo",
  "Aprile",
  "Maggio",
  "Giugno",
  "Luglio",
  "Agosto",
  "Settembre",
  "Ottobre",
  "Novembre",
  "Dicembre",
];

/** Null for a kind, or for data, that this version does not know. */
export function textOf(kind: string, data: unknown): NotificationText | null {
  if (!isRecord(data)) return null;
  switch (kind) {
    case "new_movements": {
      const count = countOf(data);
      if (count === null) return null;
      return {
        title: count === 1 ? "1 nuovo movimento" : `${count} nuovi movimenti`,
        body: count === 1
          ? "Tocca per classificarlo."
          : "Tocca per classificarli.",
        channel: "movements",
        link: `${TRANSACTIONS}?view=inbox`,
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
    case "consent_expiring":
    case "consent_expired":
      return consentText(kind, data);
    case "month_closed": {
      const month = text(data.month);
      const match = /^\d{4}-(\d{2})$/.exec(month ?? "");
      const name = MONTH_NAMES[Number(match?.[1]) - 1];
      if (month === null || name === undefined) return null;
      return {
        title: `${name} è chiuso`,
        body: "Guarda quanto hai speso e in cosa.",
        channel: "month",
        link: `${ANALYSIS}?month=${month}&view=personal`,
      };
    }
    case "spending_above": {
      const body = spendingBody(data);
      return body === null ? null : {
        title: "Categoria sopra il solito",
        body,
        channel: "spending",
        link: `${ANALYSIS}?view=personal`,
      };
    }
    case "pet_reminders": {
      const body = petBody(data);
      const pet = countOf(data) === 1 ? text(data.pet) : null;
      return body === null ? null : {
        title: "Animali",
        body,
        channel: "pets",
        link: pet === null ? PETS : `${PETS}/${pet}`,
      };
    }
    case "pet_doses": {
      const body = doseBody(data);
      return body === null ? null : {
        title: "Animali",
        body,
        channel: "pets",
        // M1 has "Fatto" of today's doses.
        link: PETS,
        ttl: 2 * 3600,
      };
    }
  }

  const actor = text(data.actor) ?? "Un membro";
  const count = countOf(data);
  if (count === null) return null;
  const one = count === 1;

  if (kind.startsWith("share_") || kind === "expense_entered") {
    const body = shareBody(kind, actor, count, data);
    const transaction = text(data.transaction);
    return body === null ? null : {
      title: "Spese condivise",
      body,
      channel: "shared",
      link: transaction === null
        ? TRANSACTIONS
        : `${TRANSACTIONS}/${transaction}`,
    };
  }
  if (kind === "piggy_bank_added") {
    const name = text(data.name);
    const bank = text(data.piggy_bank);
    if (one && name === null) return null;
    return {
      title: "Salvadanai",
      body: one
        ? `${actor} ti ha aggiunto al salvadanaio «${name}».`
        : `${actor} ti ha aggiunto a ${count} salvadanai.`,
      channel: "shared",
      link: one && bank !== null ? `${PIGGY_BANKS}/${bank}` : PIGGY_BANKS,
    };
  }
  if (kind.startsWith("settlement_")) {
    const body = one
      ? settlementBody(kind, actor, data)
      : settlementsBody(kind, actor, count);
    const transaction = text(data.transaction);
    return body === null ? null : {
      title: "Conguagli",
      body,
      channel: "settlements",
      link: kind === "settlement_cancelled" && transaction !== null
        ? `${TRANSACTIONS}/${transaction}`
        : BALANCES,
    };
  }
  if (kind.startsWith("initial_balance_")) {
    const body = initialBalanceBody(kind, actor, data);
    return body === null ? null : {
      title: "Saldo iniziale",
      body,
      channel: "settlements",
      link: BALANCES,
    };
  }
  if (kind.startsWith("category_") || kind.startsWith("tag_")) {
    const isTag = kind.startsWith("tag_");
    const body = labelBody(kind, isTag, actor, count, data);
    return body === null ? null : {
      title: isTag ? "Tag" : "Categorie",
      body,
      channel: "categories",
      link: isTag ? "/settings/finance/tags" : "/settings/finance/categories",
    };
  }
  return householdText(kind, actor, one, data);
}

function shareBody(
  kind: string,
  actor: string,
  count: number,
  data: Data,
): string | null {
  const income = data.income === true;
  if (count > 1) {
    const what = data.mixed === true
      ? `${count} movimenti`
      : income
      ? `${count} entrate`
      : `${count} spese`;
    switch (kind) {
      case "share_added":
        return `${actor} ti ha aggiunto a ${what}.`;
      case "share_removed":
        return `${actor} ti ha tolto da ${what}.`;
      case "share_changed":
        return `${actor} ha cambiato la tua quota di ${what}.`;
      case "expense_entered":
        return data.mixed === true
          ? `${actor} ha inserito ${count} tuoi movimenti.`
          : income
          ? `${actor} ha inserito ${count} tue entrate.`
          : `${actor} ha inserito ${count} tue spese.`;
    }
    return null;
  }

  const what = income ? "entrata" : "spesa";
  const article = income ? "un'" : "una ";
  if (kind === "share_removed") {
    const date = dateOf(data.date);
    return date === null
      ? null
      : `${actor} ti ha tolto da ${article}${what} ${of(date)}.`;
  }
  const amount = amountOf(data.cents);
  if (amount === null) return null;
  const payee = text(data.payee);
  const named = payee === null ? "" : `${payee}, `;
  switch (kind) {
    case "share_added":
      return `${actor} ti ha aggiunto a ${article}${what}: ${named}tua quota ${amount}`;
    case "share_changed":
      return `${actor} ha cambiato la tua quota di ${
        payee ?? article + what
      }: ora ${amount}`;
    case "expense_entered":
      return `${actor} ha inserito una tua ${what}: ${named}${amount}`;
  }
  return null;
}

function settlementBody(
  kind: string,
  actor: string,
  data: Data,
): string | null {
  const amount = amountOf(data.cents);
  if (amount === null) return null;
  if (kind === "settlement_paid") {
    return `${actor} ha segnato un pagamento a te: ${amount}`;
  }
  if (kind === "settlement_received") {
    return `${actor} ha segnato come ricevuto il tuo pagamento di ${amount}`;
  }
  const date = dateOf(data.date);
  if (date === null) return null;
  switch (kind) {
    case "settlement_changed": {
      const moved = dateOf(data.new_date);
      return `${actor} ha modificato il pagamento ${of(date)}: ora ${amount}${
        moved === null ? "" : `, ${moved}`
      }`;
    }
    case "settlement_deleted":
      return `${actor} ha eliminato il pagamento di ${amount} ${of(date)}.`;
    case "settlement_cancelled":
      return `${actor} ha indicato che il pagamento di ${amount} ${
        of(date)
      } non era un conguaglio.${
        text(data.transaction) === null ? "" : " Classificalo di nuovo."
      }`;
  }
  return null;
}

function settlementsBody(
  kind: string,
  actor: string,
  count: number,
): string | null {
  switch (kind) {
    case "settlement_paid":
      return `${actor} ha segnato ${count} pagamenti a te.`;
    case "settlement_received":
      return `${actor} ha segnato come ricevuti ${count} tuoi pagamenti.`;
    case "settlement_changed":
      return `${actor} ha modificato ${count} pagamenti tra voi.`;
    case "settlement_deleted":
      return `${actor} ha eliminato ${count} pagamenti tra voi.`;
    case "settlement_cancelled":
      return `${actor} ha indicato che ${count} pagamenti non erano conguagli.`;
  }
  return null;
}

function initialBalanceBody(
  kind: string,
  actor: string,
  data: Data,
): string | null {
  if (kind === "initial_balance_none") {
    return `${actor} ha indicato che non c'è nessun saldo da riportare.`;
  }
  const amount = amountOf(data.cents);
  if (amount === null) return null;
  switch (kind) {
    case "initial_balance_set":
      return `${actor} ha inserito il saldo iniziale: il tuo è ${amount}`;
    case "initial_balance_changed":
      return `${actor} ha corretto il saldo iniziale: il tuo ora è ${amount}`;
  }
  return null;
}

function labelBody(
  kind: string,
  isTag: boolean,
  actor: string,
  count: number,
  data: Data,
): string | null {
  const action = kind.slice(kind.indexOf("_") + 1);
  if (count > 1) {
    const what = isTag ? `${count} tag` : `${count} categorie`;
    switch (action) {
      case "renamed":
        return `${actor} ha rinominato ${what}.`;
      case "archived":
        return `${actor} ha archiviato ${what}.`;
      case "merged":
        return `${actor} ha unito ${what} in ${isTag ? "altri" : "altre"}.`;
      case "shared":
        return `${actor} ha reso ${isTag ? "condivisi" : "condivise"} ${what}.`;
    }
    return null;
  }

  const name = text(data.name);
  if (name === null) return null;
  const tag = isTag ? "il tag " : "";
  switch (action) {
    case "renamed": {
      const old = text(data.old_name);
      return old === null
        ? null
        : `${actor} ha rinominato ${tag}«${old}» in «${name}».`;
    }
    case "archived":
      return `${actor} ha archiviato ${tag}«${name}».`;
    case "merged": {
      const into = text(data.into);
      return into === null
        ? null
        : `${actor} ha unito ${tag}«${name}» in «${into}».`;
    }
    case "shared":
      return `${actor} ha reso ${
        isTag ? "condiviso il tag" : "condivisa"
      } «${name}».`;
  }
  return null;
}

function householdText(
  kind: string,
  actor: string,
  one: boolean,
  data: Data,
): NotificationText | null {
  const text = (body: string, link = "/settings/household") => ({
    title: "Casa e membri",
    body,
    channel: "household",
    link,
  });
  switch (kind) {
    case "member_joined":
      return text(
        `${actor} ora fa parte della casa. Le quote predefinite sono uguali per tutti.`,
        "/settings/shares",
      );
    case "member_left":
      return text(`${actor} ha lasciato la casa.`);
    case "default_shares_changed": {
      const date = one ? dateOf(data.date) : null;
      return text(
        `${actor} ha cambiato le quote predefinite${
          date === null ? "" : ` ${from(date)}`
        }.`,
        "/settings/shares",
      );
    }
    case "household_renamed":
      return typeof data.name === "string"
        ? text(`${actor} ha rinominato la casa in «${data.name}».`)
        : null;
  }
  return null;
}

/** The names of the categories, or how many they are when over three. */
function spendingBody(data: Data): string | null {
  const names = Array.isArray(data.categories)
    ? data.categories.map((one) => isRecord(one) ? text(one.name) : null)
    : [];
  if (names.length === 0 || names.includes(null)) return null;
  const quoted = names.map((name) => `«${name}»`);
  const last = quoted.pop();
  const who = names.length > 3
    ? `${names.length} categorie`
    : quoted.length === 0
    ? last
    : `${quoted.join(", ")} e ${last}`;
  return `${who} ${
    names.length === 1 ? "ha" : "hanno"
  } già superato la tua media mensile.`;
}

function consentText(kind: string, data: Data): NotificationText | null {
  const bank = text(data.bank);
  if (bank === null) return null;
  let body = `Il consenso di ${bank} è scaduto: i movimenti non arrivano più.`;
  if (kind === "consent_expiring") {
    const days = data.days;
    if (typeof days !== "number" || !Number.isInteger(days)) return null;
    body = `Il consenso di ${bank} scade ${
      inDays(days)
    }. Rinnovalo per continuare a ricevere i movimenti.`;
  }
  return { title: "Banche", body, channel: "banks", link: "/finance/accounts" };
}

/** "Micia: Sciroppo Finto, 5 ml, alle 08:00.", or how many there are at the same time. */
function doseBody(data: Data): string | null {
  const count = countOf(data);
  if (count === null) return null;
  // The phone may get it later: the text says which dose it is.
  const time = /^\S+ (\d{2}:\d{2})/.exec(text(data.slot) ?? "")?.[1];
  if (time === undefined) return null;
  if (count > 1) return `${count} medicine da dare alle ${time}.`;
  const pet = text(data.pet_name);
  const name = text(data.name);
  if (pet === null || name === null) return null;
  const dose = text(data.dose);
  return `${pet}: ${name}${dose === null ? "" : `, ${dose}`}, alle ${time}.`;
}

/** What is due: the reminder when it is only one, else how many. */
function petBody(data: Data): string | null {
  const count = countOf(data);
  if (count === null) return null;
  if (count > 1) {
    const today = data.today;
    if (typeof today !== "number" || !Number.isInteger(today)) return null;
    const later = count - today;
    if (later <= 0) return `${count} promemoria per oggi.`;
    return today <= 0
      ? `${count} promemoria nei prossimi giorni.`
      : `${today} promemoria per oggi, ${later} nei prossimi giorni.`;
  }
  const pet = text(data.pet_name);
  const name = text(data.name);
  const days = data.days;
  if (
    pet === null || name === null || typeof days !== "number" ||
    !Number.isInteger(days)
  ) {
    return null;
  }
  const time = days <= 1 ? text(data.time) : null;
  return `${pet}: ${name}, ${inDays(days)}${
    time === null ? "" : ` alle ${time}`
  }.`;
}

/** "oggi", "domani", "tra 3 giorni". */
function inDays(days: number): string {
  return days <= 0 ? "oggi" : days === 1 ? "domani" : `tra ${days} giorni`;
}

function text(value: unknown): string | null {
  return typeof value === "string" && value.trim() !== "" ? value.trim() : null;
}

function countOf(data: Data): number | null {
  const count = data.count;
  return typeof count === "number" && Number.isInteger(count) && count >= 1
    ? count
    : null;
}

/** "1.234,50 €", with "−" in front when negative. */
function amountOf(value: unknown): string | null {
  if (typeof value !== "number" || !Number.isInteger(value)) return null;
  const cents = Math.abs(value);
  const euros = String(Math.floor(cents / 100))
    .replace(/\B(?=(\d{3})+$)/g, ".");
  return `${value < 0 ? "−" : ""}${euros},${
    String(cents % 100).padStart(2, "0")
  } €`;
}

/** "3 gen", "1° gen", from an ISO date. */
function dateOf(value: unknown): string | null {
  const match = typeof value === "string"
    ? /^\d{4}-(\d{2})-(\d{2})$/.exec(value)
    : null;
  const month = match === null ? undefined : MONTHS[Number(match[1]) - 1];
  if (match === null || month === undefined) return null;
  const day = Number(match[2]);
  return `${day === 1 ? "1°" : day} ${month}`;
}

/** "del 3 gen", "dell'8 gen", "dell'11 gen". */
function of(date: string): string {
  return elided(date) ? `dell'${date}` : `del ${date}`;
}

/** "dal 3 gen", "dall'8 gen", "dall'11 gen". */
function from(date: string): string {
  return elided(date) ? `dall'${date}` : `dal ${date}`;
}

function elided(date: string): boolean {
  return /^(8|11) /.test(date);
}
