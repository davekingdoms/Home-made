# Animali di casa

Il modulo degli animali della casa, nella sua parte di base (dalla PR 12.4a): l'elenco degli animali in Impostazioni › Casa e membri. Non ha una sezione nell'hub; il cane nella casa dell'hub arriva con le sue PR (`stile.md`, sezione 9). Il modulo è **in lavorazione**: davanti alla cuccia c'è il nastro del cantiere in tutte le case (`hub.md`, sezione 9). Esempi inventati.

## 1. Regole

- **Gli animali sono della casa:** ogni membro attivo li vede, li aggiunge, li modifica e li elimina. Nessuna notifica agli altri membri finché le notifiche non esistono.
- **Specie:** Cane, Gatto, Altro.
- **Razza, solo per i cani:** ogni razza ha **un disegno suo e solo i suoi colori**, fedeli alla razza; mai un cane generico ricolorato. Per ora c'è solo il **Labrador**; un cane di un'altra razza è "Altra razza". Gatti e "Altro" non hanno razza per ora.
- **Mantello:** solo con una razza disegnata, tra i colori di quella razza. Labrador: **Miele**, **Nero**, **Marrone** (giallo, nero e fegato dello standard FCI n. 122).
- **Un solo cane per casa**, tra quelli non eliminati. Gatti e "Altro" senza limite.
- **Nella casa dell'hub** si disegna il cane con una razza disegnata, nel suo mantello. "Altra razza", gatti e "Altro" restano nell'elenco e non si disegnano.
- **Eliminazione logica:** l'animale eliminato sparisce dall'elenco e dalla casa ma resta nel database (`deleted_at`); con il cane eliminato se ne può aggiungere un altro.
- Le regole stanno nel database (vincoli e RLS di `pets`, `schema.md`, sezione 3): l'app le mostra, non le decide.

## 2. Animali di casa (I4.1)

Riga **"Animali di casa"** nella card della casa di I4 (icona `pets`), sotto "Data di inizio": sottotitolo "Nessuno", "1 animale" o "N animali". Apre I4.1 (`/settings/household/pets`), sopra I4, con l'indietro.

- Si legge dal server a ogni apertura (anche I4, per il conteggio); intanto resta l'ultima lettura. Con l'ultima lettura fallita per la rete le righe non si aprono e "Aggiungi un animale" è spento con "Serve la connessione". Senza nessuna lettura: "Serve la connessione" (o "Non è stato possibile leggere gli animali.") con "Riprova". Ogni modifica serve la connessione.
- **Elenco:** una riga per animale, in ordine di inserimento: il nome e, sotto, "Cane · Labrador · Miele", "Cane · Altra razza", "Gatto" o "Altro"; icona `pets`. Il tocco apre il foglio dell'animale.
- Senza animali: "Nessun animale in casa.".
- Ultima riga **"Aggiungi un animale"** (icona `add`, colore primario): apre il foglio vuoto.
- Nota: "Gli animali li vedono e li modificano tutti i membri della casa. Per ora nella casa dell'hub si disegna solo il Labrador."

### Foglio dell'animale

Foglio dal basso, titolo "Nuovo animale" o il nome dell'animale.

- **Nome:** campo obbligatorio, da 1 a 40 caratteri, spazi ai lati tolti; vuoto "Scrivi un nome.".
- **Specie:** pulsanti segmentati Cane · Gatto · Altro, predefinito Cane. Con un altro cane già in casa "Cane" è disattivato, il predefinito è Gatto e sotto c'è "C'è già un cane in casa.".
- **Razza** (solo con Cane): Labrador · Altra razza. Predefinita Labrador. Con "Altra razza" sotto: "Per ora si disegna solo il Labrador: questo cane resta nell'elenco.".
- **Mantello** (solo con Labrador): chip Miele · Nero · Marrone, uno sempre scelto; predefinito Miele.
- **"Salva"** (tasto pieno): il foglio si chiude, I4.1 si rilegge e dice "Animale salvato". Se non riesce il foglio resta aperto, con il messaggio in rosso sopra "Salva": senza rete "Serve la connessione"; un secondo cane rifiutato dal database "C'è già un cane in casa."; altro errore "Animale non salvato. Riprova.".
- **"Elimina"** (solo per un animale già salvato, tasto di testo nel colore d'errore): conferma con il tasto rosso, "Eliminare Fido?", testo "Sparisce dall'elenco e dalla casa dell'hub.", "Annulla" ed "Elimina". Poi il foglio si chiude e I4.1 dice "Animale eliminato"; se non riesce resta aperto con "Serve la connessione" o "Animale non eliminato. Riprova.".

## 3. In arrivo

- Il cane nella casa dell'hub (PR del cane), con le scene della tavola "Animali della casa · Labrador".
- Altre razze di cani e i gatti, ciascuno con il suo disegno e i suoi colori.
- La sezione Animali (fasi successive).
