/**
 * The unit prices ("valori quota") on the public pages of Credem
 * Euromobiliare Asset Management: one page with the last price of every
 * fund, and one page for each fund, with its ISIN.
 */

import { HttpError } from "../_shared/http.ts";

export const SITE = "https://www.credemeuroam.it";
export const QUOTES_URL = `${SITE}/it/valori-quota`;
export const fundUrl = (ref: string) => `${SITE}/it/fondo/${ref}`;

/**
 * How long the site has for a whole reading, the search of a fund too: the
 * app stops waiting after 30 seconds.
 */
export const TIMEOUT_MS = 20_000;

/** The pages are about 250 KB: anything much larger is something else. */
const MAX_PAGE_LENGTH = 1_000_000;

/** Pages of single funds opened at most to find an ISIN. */
export const MAX_CANDIDATES = 5;

/** The last price of a fund. */
export interface Quote {
  /** The fund in the addresses of the site. */
  ref: string;
  name: string;
  /** `YYYY-MM-DD`. */
  date: string;
  /** Millionths of a euro. */
  price: number;
}

/** A page of the site; `502 price_unavailable` when it does not come. */
async function page(
  url: string,
  fetcher: typeof fetch,
  signal: AbortSignal,
): Promise<string> {
  let text: string;
  try {
    const response = await fetcher(url, {
      headers: { Accept: "text/html" },
      signal,
    });
    if (response.status !== 200) {
      await response.body?.cancel();
      throw new Error("status");
    }
    text = await response.text();
  } catch {
    throw new HttpError(502, "price_unavailable");
  }
  if (text.length > MAX_PAGE_LENGTH) {
    throw new HttpError(502, "price_unavailable");
  }
  return text;
}

/**
 * The prices of every fund, by `ref`. A page without prices is not the one
 * expected (changed, or a message of the site): `502 price_unavailable`.
 */
export async function readQuotes(
  fetcher: typeof fetch,
  signal: AbortSignal,
): Promise<Map<string, Quote>> {
  const quotes = quotesOf(await page(QUOTES_URL, fetcher, signal));
  if (quotes.size === 0) throw new HttpError(502, "price_unavailable");
  return quotes;
}

/**
 * The fund with this ISIN: the page of the prices does not have it, so it
 * is looked for on the pages of the funds with the most similar names. A
 * page that does not come is skipped; if the fund is on none of the others,
 * it may be on that one: `502 price_unavailable`.
 */
export async function findFund(
  fund: { name: string; isin: string },
  quotes: Map<string, Quote>,
  fetcher: typeof fetch,
  signal: AbortSignal,
): Promise<Quote | null> {
  let failure: unknown = null;
  for (const quote of similar(fund.name, quotes)) {
    try {
      const html = await page(fundUrl(quote.ref), fetcher, signal);
      if (isinOf(html) === fund.isin) return quote;
    } catch (error) {
      failure = error;
    }
  }
  if (failure !== null) throw failure;
  return null;
}

/** The rows of the tables with a fund, one price in euro and one date. */
export function quotesOf(html: string): Map<string, Quote> {
  const quotes = new Map<string, Quote>();
  const repeated = new Set<string>();
  for (const [, row = ""] of html.matchAll(/<tr[^>]*>(.*?)<\/tr>/gis)) {
    const link =
      /<a\s[^>]*href="\/it\/fondo\/([a-z0-9-]{1,120})"[^>]*>(.*?)<\/a>/is
        .exec(row);
    if (link === null) continue;
    const cells = [...row.matchAll(/<td[^>]*>(.*?)<\/td>/gis)]
      .map(([, cell = ""]) => textOf(cell));
    const prices = cells.map(priceOf).filter((price) => price !== null);
    const dates = cells.map(dateOf).filter((date) => date !== null);
    const [price] = prices;
    const [date] = dates;
    if (
      prices.length !== 1 || dates.length !== 1 ||
      price === undefined || date === undefined
    ) continue;
    const ref = link[1]!;
    const other = quotes.get(ref);
    // The same fund twice with different prices: neither is sure.
    if (other && (other.price !== price || other.date !== date)) {
      repeated.add(ref);
    }
    quotes.set(ref, { ref, name: textOf(link[2]!), date, price });
  }
  for (const ref of repeated) quotes.delete(ref);
  return quotes;
}

/** The ISIN of the page of a fund; null without one, or with more. */
export function isinOf(html: string): string | null {
  const found = new Set(
    [...html.matchAll(/<td[^>]*>\s*([A-Z]{2}[A-Z0-9]{9}[0-9])\s*<\/td>/g)]
      .map(([, isin]) => isin!),
  );
  return found.size === 1 ? [...found][0]! : null;
}

/** "1.234,5678 €" in millionths; null for anything else. */
export function priceOf(text: string): number | null {
  const match = /^(\d{1,3}(?:\.\d{3})+|\d{1,7}),(\d{1,6}) ?€$/.exec(text);
  if (match === null) return null;
  const price = Number(match[1]!.replaceAll(".", "")) * 1_000_000 +
    Number(match[2]!.padEnd(6, "0"));
  return price > 0 ? price : null;
}

/** "31/12/2030" as `2030-12-31`; null for anything else. */
export function dateOf(text: string): string | null {
  const match = /^(\d{2})\/(\d{2})\/(\d{4})$/.exec(text);
  if (match === null) return null;
  const date = `${match[3]}-${match[2]}-${match[1]}`;
  const time = Date.parse(`${date}T00:00:00Z`);
  return Number.isNaN(time) || !new Date(time).toISOString().startsWith(date)
    ? null
    : date;
}

/**
 * The funds with the most similar names, the best first. The names are
 * compared by their groups of three characters, without spaces or signs:
 * "Alfabeto30" is still "Fondo Alfabeto 30 A". A group counts less the more
 * funds have it, as the name of the company does.
 */
function similar(name: string, quotes: Map<string, Quote>): Quote[] {
  const funds = [...quotes.values()]
    .map((quote) => ({ quote, groups: groupsOf(quote.name) }));
  const uses = new Map<string, number>();
  for (const { groups } of funds) {
    for (const group of groups) uses.set(group, (uses.get(group) ?? 0) + 1);
  }
  const weight = (groups: Iterable<string>) => {
    let sum = 0;
    for (const group of groups) {
      sum += Math.log(1 + funds.length / (uses.get(group) ?? 1));
    }
    return sum;
  };
  const wanted = groupsOf(name);
  return funds
    .map(({ quote, groups }) => {
      const shared = weight([...groups].filter((one) => wanted.has(one)));
      return { quote, score: shared / weight(new Set([...groups, ...wanted])) };
    })
    .filter(({ score }) => score > 0)
    .sort((a, b) => b.score - a.score)
    .slice(0, MAX_CANDIDATES)
    .map(({ quote }) => quote);
}

/** Every group of three letters or digits in a row. */
function groupsOf(name: string): Set<string> {
  const text = name.normalize("NFD").toLowerCase().replace(/[^a-z0-9]/g, "");
  const groups = new Set<string>();
  for (let i = 0; i + 3 <= text.length; i++) groups.add(text.slice(i, i + 3));
  return groups;
}

/** The text of a cell: no tags, the few entities of the page, one space. */
function textOf(html: string): string {
  return html
    .replace(/<[^>]*>/g, " ")
    .replace(/&#x20AC;|&#8364;|&euro;/gi, "€")
    .replace(/&nbsp;|&#160;|&#xA0;/gi, " ")
    .replace(/&amp;/gi, "&")
    .replace(/\s+/g, " ")
    .trim();
}
