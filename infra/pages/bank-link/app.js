'use strict';

// Texts of the bank link outcome, by `esito` and `codice` (screen H4.5 of
// the specification of the accounts). The URL values are only used as keys
// of this table: nothing from the URL is ever written into the page.
const TEXTS = {
  outcomes: {
    ok: {
      icon: 'ok',
      title: 'Banca collegata',
      text: 'I conti arrivano in Home-made tra poco.',
    },
    annullato: {
      icon: 'cancelled',
      title: 'Collegamento annullato',
      text: "Non hai autorizzato l'accesso: nessun conto collegato.",
      codes: {
        link_cancelled: {},
      },
    },
    errore: {
      icon: 'error',
      title: 'Collegamento non completato',
      text: 'Qualcosa non ha funzionato al ritorno dalla banca. Riprova tra qualche minuto.',
      showCode: true,
      codes: {
        link_expired: {
          title: 'Collegamento scaduto',
          text: 'Il collegamento vale 30 minuti e una volta sola. Riprova da Home-made e completa tutto nello stesso browser.',
        },
        link_rejected: {
          title: "La banca non ha dato l'accesso",
          text: 'Nessun conto collegato. Riprova più tardi.',
        },
        link_no_accounts: {
          title: 'Nessun conto autorizzato',
          text: 'La banca non ha restituito conti. Controlla che siano abilitati nella tua applicazione Enable Banking, poi riprova.',
        },
        link_failed: {},
      },
    },
  },
  // Unknown, missing or malformed `esito`. Same text as the <noscript> block.
  fallback: {
    icon: 'unknown',
    title: 'Esito non disponibile',
    text: 'Torna a Home-made per vedere lo stato dei conti.',
  },
};

// The app of each environment: the page of dev answers on /dev/bank-link/
// (a rewrite in _redirects), the one of prod on /bank-link/. The button opens
// the app of that flavor with a link of its own scheme, the package itself,
// so the link does not depend on the host of this page.
const APPS = {
  prod: { prefix: '/bank-link/', package: 'io.github.davekingdoms.homemade' },
  dev: { prefix: '/dev/bank-link/', package: 'io.github.davekingdoms.homemade.dev' },
};

// Text shown when the app did not open: the browser came back here from the
// intent (`app=assente`), or the page is still in sight after the tap (an
// in-app browser that ignores the link).
const HINT_DELAY_MS = 2000;

// The table key equal to `value`, or null. Only own keys of the table match,
// so values such as `constructor` or `__proto__` never hit the prototype.
function tableKey(table, value) {
  if (!table || value === null) return null;
  const key = Object.keys(table).find((candidate) => candidate === value);
  return key === undefined ? null : key;
}

// The parameter when it appears exactly once, otherwise null (malformed).
function single(params, name) {
  const values = params.getAll(name);
  return values.length === 1 ? values[0] : null;
}

function resolve(search) {
  const params = new URLSearchParams(search);
  const outcomeKey = tableKey(TEXTS.outcomes, single(params, 'esito'));
  if (outcomeKey === null) {
    return { ...TEXTS.fallback, outcome: null, code: null, showCode: false };
  }

  const outcome = TEXTS.outcomes[outcomeKey];
  const code = tableKey(outcome.codes, single(params, 'codice'));
  const byCode = code === null ? {} : outcome.codes[code];
  return {
    icon: outcome.icon,
    title: byCode.title || outcome.title,
    text: byCode.text || outcome.text,
    outcome: outcomeKey,
    code,
    showCode: outcome.showCode === true,
  };
}

// The app of the environment of this address.
function appOf(pathname) {
  return pathname.startsWith(APPS.dev.prefix) ? APPS.dev : APPS.prod;
}

// The query of the outcome: `esito` and `codice` from the table only.
function outcomeQuery(entry) {
  const query = new URLSearchParams();
  if (entry.outcome !== null) query.set('esito', entry.outcome);
  if (entry.code !== null) query.set('codice', entry.code);
  return query;
}

// The link of the button: an Android intent for the package of the flavor,
// `<package>://bank-link/app/` with the outcome and the code from the table
// only. Without the app, the browser comes back to this page with the same
// outcome and `app=assente`, which shows the hint.
function returnLink(entry, pathname) {
  const app = appOf(pathname);
  const query = outcomeQuery(entry);
  const search = query.toString() === '' ? '' : `?${query}`;
  query.set('app', 'assente');
  const fallback = `https://${location.host}${app.prefix}?${query}`;
  return `intent://bank-link/app/${search}` +
    `#Intent;scheme=${app.package};package=${app.package};` +
    `S.browser_fallback_url=${encodeURIComponent(fallback)};end`;
}

// Whether the browser came back from an intent that found no app.
function appMissing(search) {
  try {
    return new URLSearchParams(search).getAll('app').includes('assente');
  } catch (_) {
    return false;
  }
}

function showHint() {
  document.getElementById('hint').hidden = false;
}

// Leaves only the path in the address bar and in the history entry.
function clearQuery() {
  if (!location.search && !location.hash) return;
  try {
    history.replaceState(null, '', location.pathname);
  } catch (_) {
    // Not allowed here (e.g. a local file): the page still shows the outcome.
  }
}

function render(entry, link) {
  const result = document.getElementById('result');
  result.dataset.icon = entry.icon;
  document.getElementById('title').textContent = entry.title;
  document.getElementById('text').textContent = entry.text;
  if (entry.showCode && entry.code !== null) {
    document.getElementById('code').textContent = entry.code;
    document.getElementById('code-line').hidden = false;
  }
  document.getElementById('back').href = link;
  document.title = `${entry.title} · Home-made`;
  result.hidden = false;
}

let entry;
try {
  entry = resolve(location.search);
} catch (_) {
  entry = { ...TEXTS.fallback, outcome: null, code: null, showCode: false };
}
const link = returnLink(entry, location.pathname);
const missing = appMissing(location.search);
clearQuery();
render(entry, link);
if (missing) showHint();
document.getElementById('back').addEventListener('click', () => {
  setTimeout(() => {
    if (document.visibilityState === 'visible') showHint();
  }, HINT_DELAY_MS);
});
