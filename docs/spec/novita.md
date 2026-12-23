# Novità dopo un aggiornamento

Specifica della pagina che racconta le novità al primo sblocco dopo un aggiornamento, e del suo elenco in Info (I12.1). Rotte in [`navigazione.md`](navigazione.md), stile in [`stile.md`](stile.md).

## 1. Le voci

- Le novità stanno nell'app (`app/lib/features/news/news.dart`), non sul server: si leggono anche offline.
- Ogni voce ha un **numero progressivo** che non cambia mai, la **versione** dell'app che la porta (quella di `pubspec.yaml`), un'icona, un titolo e un testo di una o due righe (120 caratteri al massimo). La più recente sta in cima.
- Ogni pull request che cambia qualcosa di visibile a chi usa l'app aggiunge la sua voce. Correzioni tecniche e modifiche invisibili no.
- Il repository è pubblico: testi generici, senza dati personali, nomi o banche di qualcuno.

## 2. Quando compare la pagina

- Il dispositivo ricorda il **numero dell'ultima novità vista** (valore del dispositivo, non dell'account). La pagina compare se l'app ne ha di più recenti, e mostra **solo quelle**, anche di più aggiornamenti saltati.
- Conta il numero e non la versione: un aggiornamento senza novità non mostra niente, e una build di prova con la stessa versione mostra le voci aggiunte.
- È l'**ultimo passo dell'avvio** ([`accesso.md`](accesso.md), sezione 1), dopo la posizione e prima dell'hub o della schermata chiesta. A1 la copre come copre l'hub: si vede dopo lo sblocco; senza blocco schermo alla prima apertura.
- **Nuova installazione:** niente pagina. Al primo avvio senza sessione le novità presenti valgono come viste.
- **Aggiornamento da una versione senza novità:** il numero non c'è ma c'è una sessione salvata, e compaiono tutte.
- "Esci" conserva il numero; "Elimina account demo" cancella i valori del dispositivo ma lo riscrive.
- Lettura fallita: niente pagina. Scrittura fallita: la pagina ricompare all'avvio successivo. Nel log solo il codice.

## 3. La pagina (`/news`)

- Pagina intera, senza barra: titolo "Novità", testo "Ecco cosa c'è di nuovo in Home-made.", poi per ogni versione il titolo "Versione 1.0.0" e una card con le voci (icona, titolo, testo). In fondo la nota "Le ritrovi in Impostazioni, Info.".
- In basso, sempre visibile, il tasto **"Continua"**: segna le novità come viste e va all'hub o alla schermata chiesta. L'indietro di Android fa lo stesso e non esce dall'app.
- Con molte voci o testo grande scorre l'elenco, non il tasto.
- Schermi larghi: colonna centrata di 640 dp al massimo. Uguale con uno, due o più membri.

## 4. Novità in Info (I12.1)

La riga "Novità" di I12, "Cosa è cambiato, versione per versione", apre l'elenco di tutte le voci, diviso per versione, la più recente in cima. L'indietro torna a I12.

## 5. Criteri di accettazione

- Dopo un aggiornamento con novità, sbloccata l'app, compare la pagina; dopo "Continua" o l'indietro non ricompare.
- Chi salta un aggiornamento vede le novità di entrambi.
- Un aggiornamento senza novità e una nuova installazione vanno diretti all'hub.
- Un link o una scorciatoia aperti con novità da vedere si aprono dopo la pagina.
