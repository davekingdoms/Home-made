# Impostazioni (I1–I13)

Specifica delle Impostazioni, aperte dall'avatar dell'hub. Rotte e tasto indietro in [`navigazione.md`](navigazione.md); stile in [`stile.md`](stile.md). Esempi inventati: membri Anna, Bruno e Carla, "Casa Esempio".

Stato: nel codice I1, I2 (senza foto e senza "Elimina account"), I3, I9, I12 e I13. Le altre sezioni sono riassunte in fondo e si specificano con le loro pull request.

## 0. Regole comuni

- **Struttura:** I1 è un elenco in tre gruppi, **App**, **Casa** e **Finanze**. Ogni pagina è un elenco di card con righe a due livelli (titolo e sottotitolo); le scelte si fanno con un dialogo o un foglio dal basso. Le azioni frequenti restano dove servono (classificazione, conti, saldi).
- **Una riga compare quando la sua pagina esiste:** I1 non apre segnaposto. Notifiche (I11), Categorie (I6), Tag (I7), Rubrica (I8), Quote predefinite (I5) e l'interruttore delle entrate arrivano con le loro iterazioni.
- **Membri:** nessun ruolo; ogni azione della casa la può fare qualunque membro. Con un membro le pagine sono le stesse, tranne Quote predefinite, che non c'è.
- **Tablet:** layout del telefono centrato, larghezza massima 640 dp (`ContentColumn`).
- **Offline:** le pagine si leggono; le modifiche che vanno al server falliscono con "Serve la connessione"; quelle del dispositivo (I9) funzionano.
- **Preferenze:** sull'account (`user_settings.preferences`) palette, tema, sezioni ed etichette dell'hub; sul dispositivo (`shared_preferences`, mai sul server) il tempo del blocco automatico e la scelta delle app recenti. "Esci" non cancella i valori del dispositivo; "Elimina account demo" sì.

## I1 — Impostazioni

Barra "Impostazioni" con l'indietro (torna all'hub). Tre gruppi con un titolo e una card ciascuno; ogni riga ha icona, titolo, sottotitolo e freccia, e apre la sua pagina sopra I1 (l'indietro torna a I1).

| Gruppo | Riga | Sottotitolo | Apre |
|---|---|---|---|
| App | foto e nome dell'account | email dell'account Google | I2 |
| App | Aspetto | "Teal · Automatico · Icone" (palette, tema, etichette della casa) | I3 |
| App | Sicurezza | "Blocco dopo 15 minuti", "Blocco dopo 1 minuto", "Blocco subito"; "Nessun blocco schermo" sul dispositivo senza blocco | I9 |
| App | Info | "Versione 1.0.0" | I12 |
| Casa | Casa e membri | "Casa Esempio · 2 membri" ("1 membro") | I4 |
| Finanze | Conti collegati | le banche collegate, separate da virgole, o "Nessuna banca collegata" | H1, con la sua sezione |
| Finanze | PayPal | "paypal.me/AnnaEsempio" o "Nessun PayPal.Me" | I13 |

- Nome, foto, nome della casa e numero dei membri sono quelli che legge l'hub; se I1 si apre prima che l'hub li abbia mai letti, li legge I1. Banche e PayPal.Me si leggono a ogni apertura; senza risposta la riga resta senza sottotitolo.
- Nella build `dev` in fondo c'è il link all'indice delle schermate.

## I2 — Account

- **Foto** grande al centro (foto di Google o iniziale sul biscotto). La scelta della foto ("Cambia") arriva con l'avatar.
- Card con **Nome** e **Email**:
  - **Nome:** sottotitolo il nome attuale, icona della matita; apre il dialogo "Nome" con il campo (1–80 caratteri, spazi ai lati tolti, aiuto "Gli altri membri della casa ti vedono con questo nome."), "Annulla" e "Salva". Vuoto: "Scrivi un nome.". Il nome va in `profiles.display_name` (policy del proprietario); poi l'hub lo rilegge. Esito: "Nome salvato"; senza rete "Serve la connessione"; altro errore "Nome non salvato. Riprova.".
  - **Email:** sola lettura, "anna@esempio.test · Accesso con Google". Nessun cambio di password: l'accesso è solo con Google.
- Nota sotto la card: "Gli altri membri della casa ti vedono con questo nome e questa foto."
- **"Esci"**, tasto contornato rosso con l'icona, con la conferma di [`accesso.md`](accesso.md) (sezione 1). Un account demo ha anche "Elimina account demo" (sezione 12).
- Il cambio del nome non manda notifiche agli altri membri finché le notifiche non esistono.
- **In arrivo:** "Elimina account" in fondo, tasto di testo rosso (con l'uscita dalla casa); scelta della foto (Google, foto propria ritagliata, iniziale).

## I9 — Sicurezza

Valori del dispositivo. Card con tre righe e una nota.

- **Sblocco:** "Con l'impronta o il blocco schermo del dispositivo. Sempre attivo." Sola lettura: lo sblocco non si disattiva.
- **Blocco automatico:** sottotitolo la scelta; apre il dialogo "Blocco automatico" con "Quanto tempo dopo aver lasciato l'app chiedere lo sblocco.", le scelte **Subito**, **Dopo 1 minuto**, **Dopo 5 minuti**, **Dopo 15 minuti** (predefinito), "Annulla" e "OK". Vale subito e si salva sul dispositivo (`security.lockAfter`, in secondi; un valore che non è una scelta vale come il predefinito). Il tempo conta solo con l'app nascosta e il dispositivo acceso (orologio monotono), come in [`accesso.md`](accesso.md), sezione 2.
- **Nascondi il contenuto tra le app recenti** (interruttore, acceso all'inizio): "La miniatura resta coperta. Gli screenshot si possono fare." Con `setRecentsScreenshotEnabled(false)` di Android 13 e successivi; l'app si copre già all'avvio dell'attività e Dart applica la scelta "spento" salvata (`security.hideRecents`). Sotto Android 13 la riga non c'è (`FLAG_SECURE` bloccherebbe gli screenshot).
- **Dispositivo senza blocco schermo:** in cima la card "Il dispositivo non ha un blocco schermo" con **"Attiva"** (impostazioni di sicurezza di Android); "Blocco automatico" disattivato con "Serve un blocco schermo". Al ritorno nell'app lo stato si rilegge.
- Nota: "Queste scelte valgono solo su questo dispositivo. Il tempo del blocco conta solo mentre il dispositivo è acceso."

## I12 — Info

- **Versione:** il nome della versione dell'app installata ("1.0.0"; nella build `dev` "1.0.0 · dev"), letto da Android.
- **Informativa privacy:** "Letta il 2 mar 2031 · versione p1" (da `user_settings`); apre la pagina dell'informativa su Pages nel browser.
- **Licenze:** "Carattere, nomi delle città e librerie"; apre la pagina delle licenze di Flutter (`LicenseRegistry`): SIL Open Font License di Google Sans Flex, GeoNames (CC BY 4.0) e le librerie; dalla fase 1b anche MET Norway (CC BY 4.0).
- Nota: "Licenze: SIL Open Font License (Google Sans Flex), GeoNames (CC BY 4.0) e le librerie dell'app."

## I3 — Aspetto e I13 — PayPal

Già nel codice: I3 in [`hub.md`](hub.md) (Aspetto: anteprima, palette, tema, etichette della casa); I13 in [`riepilogo-saldi.md`](riepilogo-saldi.md) e [`conti.md`](conti.md) (PayPal.Me, email PayPal, "Addebiti su").

## In arrivo

- **I4 Casa e membri:** nome della casa (qualunque membro lo cambia), data di inizio in sola lettura, membri con la data d'ingresso, inviti aperti con "Annulla invito", "Invita un membro" (A9 sopra I4; con la casa piena disattivato), "Lascia la casa". Oggi è un segnaposto con "Invita un membro".
- **I5 Quote predefinite** (solo con due o più membri): quote in percentuale con "Uguali", "Valide dal", storico delle versioni, con `set_default_shares`.
- **I6 Categorie, I7 Tag, I8 Rubrica:** rinomina, sposta, unisci, archivia e ripristina, rendi condivisa; "Detraibile 730" sulle categorie di spesa condivise.
- **I11 Notifiche:** cinque gruppi sull'account, canali Android, invio dal server.
- **Interruttore "Mostra le mie entrate agli altri membri"** in I1, con Analisi.
