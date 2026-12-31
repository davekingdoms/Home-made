# Spese pagate da una persona esterna

Una persona fuori dalla casa, senza app, paga una spesa per un membro, che poi le deve i soldi: il caso opposto dell'anticipo ([`dettaglio.md`](dettaglio.md), E4 e "Rimborsi"). Tabelle e funzioni in [`schema.md`](schema.md), sezione 11. Esempi inventati: Anna e Bruno in "Casa di prova", Marta e Luca persone esterne della rubrica di Anna; importi di fantasia.

**Nel codice:** `detail/debt_model.dart` (cosa si deve, le uscite abbinabili, il calcolo del pareggio), `detail/repayment_step.dart` ("Restituzione" in E5), `detail/settle_sheet.dart` ("Pareggia"), `summary/external_person.dart` (C2 e C3) e `summary/repaid_sheet.dart` ("Segna come restituito"), in `app/lib/features/finance/`. L'app legge debiti, restituzioni e pareggi nella cache delle finanze, anche offline; ogni azione su di loro vuole la rete, tranne l'inserimento della spesa.

## 1. Regole
- **La spesa conta nel bilancio alla sua data**, con la sua categoria, come se l'avesse pagata chi deve i soldi. Il pagamento che li restituisce è di tipo **Restituzione**, fuori dal bilancio: non conta una seconda volta.
- **Chi deve è uno solo**, il membro che inserisce la spesa: tutto l'importo del movimento, anche diviso in righe. La spesa si può condividere con la casa: gli altri membri devono la loro quota a lui, nel conguaglio normale. Vedono una spesa pagata da lui, non il debito né la persona.
- **Solo euro**, mai prima della propria data di inizio. La persona è della propria rubrica, non archiviata.
- **Niente di automatico:** i movimenti della banca non si uniscono mai a queste spese e nessuna restituzione si collega da sola. Ogni passo si fa a mano e si annulla dall'app.

## 2. Inserimento (F2)
- In **"Pagato da"**, sotto i membri, le persone della rubrica e **"+ Nuova persona"**. Il campo c'è anche con un solo membro.
- Le persone archiviate non ci sono; "+ Nuova persona" solo con la rete.
- Scelta una persona, Conto diventa "Nessun conto" e sotto i campi la nota "Dovrai restituire 40,00 € a Marta: lo trovi in Saldi. Quando li restituisci, il pagamento non conta una seconda volta.". Salvataggio con `save_manual_movement` e `creditor_contact_id`, anche dalla coda offline.
- Se il pagamento alla persona è l'unico movimento e la data va bene così, il debito non serve: basta classificarlo come Spesa.

## 3. Restituire
- **Dal movimento (percorso principale):** un'uscita della banca, di PayPal o dei Contanti, Tipo › **"Restituzione"**, poi quale debito chiude, anche solo in parte (`link_repayment`). Vale per bonifici e pagamenti PayPal allo stesso modo.
- **Passo "Restituzione"** di E5: "Cosa stai restituendo?", i debiti aperti dal più recente ("Marta · Pizzeria di prova", "12 nov · restano 40,00 € di 40,00 €"), nessuno già scelto; sotto "Resta da restituire 25,00 €." o la riga che si divide, con **"Categoria del resto"** facoltativa. Tasto **"Abbina"**, esito "Restituzione abbinata". Il tipo è disattivato senza debiti aperti, offline, in un'altra valuta, per una rata e per chi non ha pagato.
- **Da C3:** **"Segna come restituito"**, con un'uscita già arrivata o "Pagato in contanti" (`save_cash_repayment`: un movimento sui propri Contanti).
- **Più grande del debito:** la riga si divide; il resto è una Spesa con la sua categoria o resta da classificare. **Più debiti** con un pagamento solo: una riga per ognuno.
- **Annullare:** "Annulla la restituzione" dal movimento (`cancel_repayment`); eliminando un movimento in contanti il debito si riapre.
- **"Non devo più restituirli"** (`waive_debt`, conferma con tasto rosso): la parte non restituita non è stata spesa ed esce dal bilancio e dalle quote. Senza restituzioni la spesa si elimina; altrimenti il suo importo diventa quello restituito, tolto dalle righe in proporzione.
- **Pagato dalla persona sbagliata:** in E1 della spesa "Pagato da" apre la rubrica (`set_debt_contact`).
- Finché ci sono restituzioni la spesa non si elimina, non scende sotto quanto restituito e la persona non cambia.

## 4. Pareggiare i due versi
La stessa persona può dovere dei soldi (anticipi) e averne da ricevere (debiti). Le voci restano separate finché non si pareggiano a mano, con `settle_person`:

- Si parte da un movimento, in entrata (E5, Rimborso › "Per un anticipo") o in uscita (E5, "Restituzione"): scelta una voce della persona, se ce ne sono altre compare **"Pareggia con Marta"** (non per l'anticipo segnato da un altro membro, che è verso una persona della sua rubrica). Oppure da C3, **"Pareggia"**, senza movimento e solo con voci nei due versi.
- Il foglio mostra le voci aperte nei due versi, dalla più vecchia e tutte scelte; si può togliere quello che non c'entra. Sotto, quanto si compensa, quanto ha pagato il movimento e l'eventuale resto. Un anticipo condiviso conta per intero, non solo per la propria parte (lo dice una nota). Se le voci scelte non si pareggiano (movimento nel verso sbagliato, un solo lato senza movimento) il tasto resta spento con il motivo.
- **Esempio:** Marta ha pagato 30 € per Anna, Anna 50 € per Marta; Marta manda 20 €. Anna sceglie l'entrata: si chiudono tutte e due le voci. Nel bilancio resta solo la spesa di 30 €.
- **Marta manda 25 € e non rivuole i 5 € in più:** la riga si divide e i 5 € sono un'Entrata nel bilancio, con la sua categoria. Se è Anna a dare di più, l'eccedenza è una Spesa.
- **Arriva meno della differenza:** l'ultima voce resta aperta per quello che manca. L'anticipo che non torna si chiude con "Trasforma in spesa".
- **Differenza zero, o solo una parte:** si pareggia senza movimento, per lo stesso importo dai due lati.
- **Annullare:** "Annulla il pareggio" (`cancel_person_settlement`), da C3 o dal menu ⋮ del movimento che ha pagato la differenza, riapre tutte le voci e il movimento torna da classificare; un'eccedenza già classificata resta com'è.
- Un rimborso resta di un solo anticipo: con più voci il movimento si divide in righe, una per voce.

La parte pareggiata sono due movimenti interni, uno per verso, senza conto: non cambiano nessun saldo dei conti. Il rimborso eredita le quote dell'anticipo, quindi con un anticipo condiviso gli altri membri riprendono la loro parte come con un rimborso vero.

## 5. Dove si vede
- **C2, Persone esterne:** "Devi 40,00 € a Marta", accanto a "Ti deve …" se ci sono anche anticipi.
- **C3:** le due direzioni, "Da restituire" e "Da ricevere", aperte e chiuse, con le azioni sopra.
- **C1:** avviso informativo dopo 30 giorni dalla data della spesa, come per gli anticipi ("1 spesa da restituire da più di 30 giorni"). Senza la card del conguaglio, la riga "Persone esterne" · "Devi 40,00 € a Marta".
- **E1 della spesa:** "Pagata da Marta" sotto l'importo; "Pagato da" con quanto resta; nella ripartizione "ha pagato Marta" sotto il proprio nome; ogni restituzione ("Restituzione · 3 dic · 20,00 €", o "Pareggio · …") e "Saldi con Marta". **E1 della restituzione:** "Per la spesa pagata da Marta · 12 nov · Pizzeria di prova". **E1 del movimento di un pareggio:** "Pareggio con Marta".
- **Movimenti:** tipo "Restituzione" nella riga e nei filtri. I due movimenti interni di un pareggio non compaiono negli elenchi di chi pareggia. Con un anticipo condiviso, gli altri membri vedono la loro parte come un Rimborso qualsiasi: spiega perché il saldo tra loro cambia.
- **I8:** "Unisci doppioni" sposta anche debiti e pareggi (`move_debts`).
