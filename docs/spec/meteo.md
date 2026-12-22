# Meteo del cielo dell'hub

Il cielo della casa dell'hub mostra il meteo del luogo del cielo (`stile.md`, sezione 9.4). Questa specifica dice da dove arriva il meteo e quando l'app lo chiede; colori e animazioni sono in `stile.md` 9.4.

## 1. Fonte

- **MET Norway**, Locationforecast 2.0, formato `compact`: gratuito anche per uso commerciale (CC BY 4.0), nessuna chiave. Attribuzione in Info › Licenze.
- I termini chiedono che le app mobili **non chiamino l'API direttamente**: il telefono chiede il meteo alla Edge Function `weather`, che tiene una cache.
- Ogni richiesta a MET ha uno **User-Agent** con il nome dell'app e un contatto: è il secret `MET_USER_AGENT` delle Edge Functions, su `dev` e su `prod`, mai nel repository, nell'app o nei log.

## 2. Edge Function `weather`

- **Chi la chiama:** un membro di una casa con l'accesso fatto (JWT in `Authorization`, come le altre funzioni; vale anche la chiave segreta). In `supabase/config.toml` ha `verify_jwt = false` e fa il proprio controllo.
- **Richiesta:** `POST` con `{"latitude": …, "longitude": …}`, due numeri in gradi (latitudine entro ±90, longitudine entro ±180) e nient'altro.
- **Posizione:** la funzione la **arrotonda a un decimale** (circa 10 km), anche se l'app l'ha già fatto; solo quella arriva a MET e alla cache. Non la salva, non la restituisce e non la scrive nei log.
- **Dal simbolo di MET al meteo**, dal simbolo della prossima ora (altrimenti delle prossime sei), senza `_day`, `_night` e `_polartwilight`:
  - `clear` (sereno): `clearsky`, `fair`;
  - `cloudy` (nuvoloso): `partlycloudy`, `cloudy`;
  - `fog` (nebbia): `fog`;
  - `snow` (neve): ogni simbolo con `snow` o `sleet`;
  - `rain` (pioggia): ogni altro simbolo con `rain`, `drizzle` o `thunder`.
- **Meteo di adesso:** il passo della previsione iniziato per ultimo (il primo, se nessuno è ancora iniziato); oltre sei ore dall'ultimo passo non c'è meteo.
- **Cache in memoria**, una per istanza della funzione, per cella di un decimale: fino all'`Expires` di MET (tra 5 minuti e 2 ore; 30 minuti se manca), poi di nuovo con `If-Modified-Since`; `304` rinnova la scadenza. Al massimo 500 celle, si toglie la più vecchia. Niente tabella: un'istanza nuova parte con la cache vuota.
- **MET non risponde** (errore di rete, stato diverso da 200, 203 e 304, previsione illeggibile): l'ultima previsione della cella vale altri 10 minuti; senza, `502 weather_unavailable`.
- **Risposta:** `{"ok": true, "weather": "clear" | "cloudy" | "rain" | "fog" | "snow"}` con `Cache-Control: no-store`. Errori: `400 invalid_request`, `401 unauthorized`, `403 member_not_eligible`, `502 weather_unavailable`, `500 internal` (anche senza `MET_USER_AGENT`, senza il suo nome). Altri metodi: `405`.
- **Log:** un oggetto per passo, come le altre funzioni (`sincronizzazione.md`, sezione 11), con il passo `met` e l'esito (`ok`, `cached`, `not_modified`, `network`, `http_<stato>`, `invalid_forecast`); mai coordinate né User-Agent.

## 3. Nell'app

- Il meteo si chiede **quando l'hub torna in vista**, subito dopo l'ora del cielo e con lo stesso luogo (`stile.md` 9.4): nessun timer.
- **Al massimo una volta l'ora** per la stessa cella: nel frattempo vale l'ultimo meteo salvato sul dispositivo (chiave `sky.weather`, con la cella e l'ora). Una cella diversa si chiede subito.
- **Errore** (senza rete, funzione che risponde con un errore): cielo sereno; si richiede dopo 10 minuti.
- **Senza un luogo vero** (nessuna posizione ancora letta: il punto fisso del fuso orario) il meteo non si chiede e il cielo è sereno.
- **Con "Cielo e meteo" spento** (Aspetto, I3; anche con A11 saltata o "Nessuna" in Posizione) il meteo non si chiede e il cielo è la notte serena.
- **Attribuzione:** in Info › Licenze, la voce "MET Norway" con la licenza CC BY 4.0.
- Nessun log, né dell'errore né della posizione.
