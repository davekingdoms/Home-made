# Specifiche

Una specifica per modulo, da leggere prima di scrivere codice. Descrivono comportamento, dati, casi limite e criteri di accettazione con **esempi inventati**: nessun dato personale (vedi [`CLAUDE.md`](../../CLAUDE.md)).

| File | Contenuto | Stato |
|---|---|---|
| [`stile.md`](stile.md) | Colori, carattere, spaziature, componenti, casa dell'hub e cielo, corrispondenza con il tema Flutter | Pronta |
| [`navigazione.md`](navigazione.md) | Livelli, regole, rotte, tasto indietro, indice delle schermate | Pronta |
| [`accesso.md`](accesso.md) | Accesso con Google, sblocco, primo accesso, casa, inviti, posizione, primo avvio di Finanze | Pronta |
| [`hub.md`](hub.md) | Hub: intestazione, casa notturna, avvisi, sezioni, altezze, stati, finestre, etichette della casa in Aspetto | Completa per la fase 1 |
| [`categorie.md`](categorie.md) | Categorie iniziali, gestione delle categorie condivise e personali, righe e quote, flag 730, Differenza di cassa, salvadanai | Pronta |
| [`movimenti.md`](movimenti.md) | Movimenti (D1): cache sul dispositivo, Da classificare e Tutti, riga movimento, piani e giroconti, selezione multipla, ricerca; filtri (D2); doppio pannello sul tablet | Pronta; nel codice dalla 5.1, per parti |
| [`schema.md`](schema.md) | Tabelle, colonne, vincoli, policy RLS e funzioni del database | Pronta |
| [`conti.md`](conti.md) | Conti (H1–H6): conti e banche, saldi, Collega banca con il ritorno dalla pagina di Pages, conto manuale, la propria applicazione Enable Banking, sincronizzazione manuale | Pronta; nel codice H4, H6 e parte di H1 dalla 7.2 |
| [`investimenti.md`](investimenti.md) | Investimenti: dati da inserire, calcoli, card in H1, H7, H8 e fogli, collegamento con i movimenti, PAC, prezzo automatico | Pronta; nel codice il server dalla INV.1, le schermate dalla INV.2, il server di collegamento e PAC dalla INV.3 |
| [`grafici.md`](grafici.md) | Grafici di andamento di conti, investimenti, patrimonio e salvadanai: dati, variazione del periodo, lettura, stati | Pronta; nel codice dalla GRAF.1 (server) e dalla GRAF.2 (schermate) |
| [`inserimento.md`](inserimento.md) | Inserimento manuale (F2, con la scelta del tipo F1): spesa, entrata, giroconto e prelievo, "Pagato da", scorciatoie, movimenti non inviati, unione con i movimenti importati | Pronta; nel codice dalla 7.4, per parti |
| [`debiti.md`](debiti.md) | Spese pagate da una persona esterna per un membro: inserimento, Restituzione, pareggio con gli anticipi della stessa persona | Pronta; nel codice le funzioni del server |
| [`sincronizzazione.md`](sincronizzazione.md) | Sincronizzazione bancaria lato server con Enable Banking: credenziali, collegamento, grezzo e deduplicazione, normalizzazione, abbinamenti, programmazione, test | Pronta |
| [`impostazioni.md`](impostazioni.md) | Impostazioni (I1–I13): elenco, account, sicurezza, info; casa e membri, quote, categorie, tag, rubrica, notifiche | In corso |
| [`riepilogo-saldi.md`](riepilogo-saldi.md) | Riepilogo (C1), Saldi (C2), Dettaglio persona (C3), Salvadanai (C4, C4.1, C4.2), fogli Pagamento (C5) e Saldo iniziale tra i membri (C6): saldi netti, piano dei pagamenti, conguagli | Pronta; nel codice dall'iterazione 6, per parti |
| [`analisi.md`](analisi.md) | Analisi (G1) e Report (G2): periodo, spese comuni e personali, confronti, categorie, entrate, rate, spese ricorrenti; viaggi ed etichette, 730, esportazione | Pronta; nel codice dall'iterazione 10, per parti |
| [`notifiche.md`](notifiche.md) | Notifiche push: gruppi, testi, coda e invio, permesso e indirizzo del dispositivo | Nel codice |
| [`novita.md`](novita.md) | Novità dopo un aggiornamento: voci, pagina al primo sblocco, elenco in Info (I12.1) | Pronta |

In arrivo: dettaglio della transazione.
