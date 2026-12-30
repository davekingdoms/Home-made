# Spese pagate da una persona esterna

Una persona fuori dalla casa, senza app, paga una spesa per un membro, che poi le deve i soldi: il caso opposto dell'anticipo ([`dettaglio.md`](dettaglio.md), E4 e "Rimborsi"). Tabelle e funzioni in [`schema.md`](schema.md), sezione 11. Esempi inventati: Anna e Bruno in "Casa di prova", Marta e Luca persone esterne della rubrica di Anna; importi di fantasia.

**Nel codice:** le funzioni del server; le schermate arrivano con la pull request successiva.

## 1. Regole
- **La spesa conta nel bilancio alla sua data**, con la sua categoria, come se l'avesse pagata chi deve i soldi. Il pagamento che li restituisce è di tipo **Restituzione**, fuori dal bilancio: non conta una seconda volta.
- **Chi deve è uno solo**, il membro che inserisce la spesa: tutto l'importo del movimento, anche diviso in righe. La spesa si può condividere con la casa: gli altri membri devono la loro quota a lui, nel conguaglio normale. Vedono una spesa pagata da lui, non il debito né la persona.
- **Solo euro**, mai prima della propria data di inizio. La persona è della propria rubrica, non archiviata.
- **Niente di automatico:** i movimenti della banca non si uniscono mai a queste spese e nessuna restituzione si collega da sola. Ogni passo si fa a mano e si annulla dall'app.

## 2. Inserimento (F2)
- In **"Pagato da"**, sotto i membri, le persone della rubrica e **"+ Nuova persona"**. Il campo c'è anche con un solo membro.
- Scelta una persona, Conto diventa "Nessun conto". Salvataggio con `save_manual_movement` e `creditor_contact_id`, anche dalla coda offline.
- Se il pagamento alla persona è l'unico movimento e la data va bene così, il debito non serve: basta classificarlo come Spesa.

## 3. Restituire
- **Dal movimento (percorso principale):** un'uscita della banca, di PayPal o dei Contanti, Tipo › **"Restituzione"**, poi quale debito chiude, anche solo in parte (`link_repayment`). Vale per bonifici e pagamenti PayPal allo stesso modo.
- **Da C3:** **"Segna come restituito"**, con un'uscita già arrivata o "Pagato in contanti" (`save_cash_repayment`: un movimento sui propri Contanti).
- **Più grande del debito:** la riga si divide; il resto è una Spesa con la sua categoria o resta da classificare. **Più debiti** con un pagamento solo: una riga per ognuno.
- **Annullare:** "Annulla la restituzione" dal movimento (`cancel_repayment`); eliminando un movimento in contanti il debito si riapre.
- **"Non devo più restituirli"** (`waive_debt`, conferma con tasto rosso): la parte non restituita non è stata spesa ed esce dal bilancio e dalle quote. Senza restituzioni la spesa si elimina; altrimenti il suo importo diventa quello restituito, tolto dalle righe in proporzione.
- Finché ci sono restituzioni la spesa non si elimina, non scende sotto quanto restituito e la persona non cambia.

## 4. Pareggiare i due versi
La stessa persona può dovere dei soldi (anticipi) e averne da ricevere (debiti). Le voci restano separate finché non si pareggiano a mano, con `settle_person`:

- Si parte da un movimento, in entrata o in uscita, o da C3 senza movimento. L'app mostra le voci aperte nei due versi e la differenza.
- **Esempio:** Marta ha pagato 30 € per Anna, Anna 50 € per Marta; Marta manda 20 €. Anna sceglie l'entrata: si chiudono tutte e due le voci. Nel bilancio resta solo la spesa di 30 €.
- **Marta manda 25 € e non rivuole i 5 € in più:** la riga si divide e i 5 € sono un'Entrata nel bilancio, con la sua categoria. Se è Anna a dare di più, l'eccedenza è una Spesa.
- **Arriva meno della differenza:** l'ultima voce resta aperta per quello che manca. L'anticipo che non torna si chiude con "Trasforma in spesa".
- **Differenza zero, o solo una parte:** si pareggia senza movimento, per lo stesso importo dai due lati.
- **Annullare:** "Annulla il pareggio" (`cancel_person_settlement`) riapre tutte le voci e il movimento torna da classificare; un'eccedenza già classificata resta com'è.
- Un rimborso resta di un solo anticipo: con più voci il movimento si divide in righe, una per voce.

La parte pareggiata sono due movimenti interni, uno per verso, senza conto: non cambiano nessun saldo dei conti. Il rimborso eredita le quote dell'anticipo, quindi con un anticipo condiviso gli altri membri riprendono la loro parte come con un rimborso vero.

## 5. Dove si vede
- **C2, Persone esterne:** "Devi 40,00 € a Marta", accanto a "Ti deve …" se ci sono anche anticipi.
- **C3:** le due direzioni, aperte e chiuse, con le azioni sopra.
- **C1:** avviso informativo dopo 30 giorni dalla data della spesa, come per gli anticipi.
