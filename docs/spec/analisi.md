# Analisi e Report

Schermate **G1 Analisi** e **G2 Report**. Esempi inventati (Anna, Bruno, Carla). Funzioni del server: [`schema.md`](schema.md), sezione 10. Componenti: [`stile.md`](stile.md).

Nel codice con l'iterazione 10, per parti: server (10.1), G1 (10.2), G2 (10.3), salvadanai (10.4), notifiche (10.5).

## 0. Regole comuni

- **Righe contate:** tipo Spesa (e Entrata dove detto), nel bilancio, non eliminate, in EUR, dalla data di inizio di chi guarda. Fuori: giroconti, conguagli, risparmio, anticipi e rimborsi. Le spese per il 730 hanno una regola loro (G2.2). Un reso classificato come spesa riduce la sua categoria. Le rate contano quando sono addebitate.
- **Da classificare:** non contano; in fondo a G1 "3 movimenti da classificare non sono contati", tocco → Movimenti.
- **Comune:** le stesse righe di "Condivise" nel Riepilogo e in Movimenti: chi guarda ha una quota ed è coinvolto anche un altro membro. Con tre o più membri i totali cambiano da persona a persona: nota "Solo le spese in cui sei coinvolto".
- **Personale:** la propria quota delle condivise più le spese personali, lo stesso numero dell'hub e del Riepilogo.
- Mai un aggregato delle spese personali degli altri. Nessun budget.
- **Calcoli nelle funzioni SQL**, in centesimi; l'app li mostra soltanto.
- **Con un membro:** niente scelta tra Comune e Personale; tutto è Personale, anche rate e ricorrenti divise con chi è uscito.

## G1 — Analisi

**Comune:** numero in alto, categorie, andamento, entrate, rate, ricorrenti, salvadanai condivisi. **Personale:** numero in alto, categorie, andamento, rate, ricorrenti, salvadanai propri, conti e investimenti nel tempo. In alto a destra "Report" → G2.

### G1.1 Periodo
Si apre sul **mese in corso**; dalla notifica del mese chiuso su quel mese ([`notifiche.md`](notifiche.md)). Foglio "Periodo": mese, trimestre, anno, intervallo libero. **Trimestre = sempre quello del calendario:** Q1 (gennaio – marzo), Q2, Q3, Q4, mai gli ultimi tre mesi; "Q3 2027", nel foglio "Q3 · lug – set". Frecce per il periodo prima e dopo, mai nel futuro né prima della data di inizio.

### G1.2 Numero in alto e confronti
- In grande **quanto è stato speso**. Sotto, il confronto con la **media dei mesi prima**: fino a 6 mesi interi, dalla data di inizio (un mese iniziato a metà non conta). "82 € in più della media al 18 del mese", "In linea con la media" sotto i 10 €.
- Con il mese in corso ogni mese prima conta **fino allo stesso giorno**.
- **Solo quando il periodo è un mese.** Senza mesi interi prima: nessun confronto.
- **"Rispetto a un anno fa":** card in più, per qualunque periodo, solo se lo stesso periodo dell'anno prima comincia dalla data di inizio in poi; con un periodo in corso, fino allo stesso giorno.
- **"Ti resta"**, solo in Personale: entrate proprie meno spese. Non compare finché nel periodo non è arrivata un'entrata propria.

### G1.3 Importo intero o la mia parte (solo Comune)
- Cambia numero in alto, categorie, andamento, rate e ricorrenti. La prima volta "Importo intero", poi l'ultima scelta fatta sul dispositivo (`analysis.part`). Con "La mia parte" un piano a rate senza quota propria non compare.
- **Tocco su una categoria** → Movimenti, Tutti, con periodo, Tipo = Spesa, categoria, Ripartizione = Condivise in Comune, solo nel bilancio. La riga di totale mostra allora "Totale 412,00 € · Tua quota 206,00 €".

### G1.4 Per categoria
- Macrocategorie in ordine di importo; **5 visibili**, le altre dietro "Altre N categorie" con la loro somma; con 6 in tutto si vedono tutte.
- **Barre** come impostazione predefinita. In Aspetto (I3) "Grafico delle categorie": Barre, Ciambella con percentuali, Ciambella con importi; vale per la persona. La ciambella ha al massimo 5 voci più "Altre".
- Sotto il nome, quando la categoria supera la sua media di almeno 10 €: "60 € più della media".

### G1.5 Andamento
"Q3 2027", il trimestre in cui finisce il periodo (con un periodo in corso, quello di oggi): una colonna per mese, quello del periodo in evidenza, con il totale in alto a destra. I mesi che devono ancora venire e quelli prima della data di inizio non compaiono; con un mese solo, come nel primo mese di un trimestre in corso, la card non c'è, perché ripeterebbe il numero in alto.

### G1.6 Entrate (solo Comune)
- In evidenza **le proprie**, sotto il **totale della casa**: per leggibilità, non per riservatezza.
- Tocco sul totale → foglio con un gruppo per persona, la propria già aperta; aperto mostra le singole entrate.
- La visibilità è quella di `show_income`: le entrate di chi non le mostra non sono nel totale visto dagli altri. Nota "Comprende solo le entrate di chi le condivide", senza nomi.

### G1.7 Rate in corso
- In Comune solo i piani condivisi, in Personale solo quelli tutti propri: mai lo stesso piano due volte.
- "Ancora da pagare" in cima; per ogni piano esercente, rate pagate sul totale, quanto manca, prossima rata. Tocco → E6, solo per il proprietario; da lì indietro va in Movimenti. Fuori i piani annullati e finiti; senza piani la card non c'è.

### G1.8 Spese ricorrenti
- Una controparte è ricorrente quando i suoi ultimi addebiti (fino a 4, almeno 3) arrivano a distanza regolare: un mese (26–36 giorni), due (55–67) o tre (84–99). Ogni anno (350–380 giorni) bastano 2 addebiti.
- Esce dall'elenco quando il prossimo addebito è in ritardo di più di 15 giorni (30 se annuale). Le rate non contano, perché hanno la loro card; quelle di un piano annullato sì.
- Importo tipico: quello di mezzo degli ultimi 3 addebiti. Prossima data: ultimo addebito più la cadenza ("verso il 3 ottobre"); per una segnata a mano la prima che deve ancora venire. Sta in Comune se l'ultimo addebito è condiviso, altrimenti in Personale.
- **Correzione a mano:** tocco sulla riga → foglio con gli ultimi addebiti, "Non è ricorrente" e "Vedi i movimenti"; "Segna come ricorrente" nel menu ⋮ di E1 (di chi ha il movimento, per una spesa in euro e nel bilancio, con una propria quota, che non è un reso né una rata; se l'esercente è già ricorrente la voce è "Non è ricorrente"). Dopo, uno snackbar con "Annulla", che torna alla scelta di prima. Vale solo per la persona, si disfa allo stesso modo e non cambia nessun totale.

### G1.9 Storico dei salvadanai
Card in fondo, **"Salvadanai condivisi"** in Comune (quelli con altri membri) e **"I tuoi salvadanai"** in Personale (quelli di un membro solo); da soli in casa tutti, in "I tuoi salvadanai". Per ogni salvadanaio attivo, ai suoi soli membri: nome, totale accantonato alla fine dell'ultimo mese del periodo e le colonne dei mesi dello stesso trimestre di G1.5 ("lug", "ago", "set"), senza importi (li legge TalkBack). Prima della prima voce il salvadanaio non c'è. Tocco → C4.1.

### G1.10 Conti e investimenti nel tempo (solo Personale)
Ultima card: le tre pagine di Conti ("I tuoi conti", "Investimenti", "Patrimonio") con il grafico di andamento ([`grafici.md`](grafici.md)). Mai in Comune: i saldi li vede solo chi ha i conti. Segue il periodo di G1.1.

## G2 — Report

Tre voci: "Viaggi ed etichette", "Spese per il 730", "Esporta". Si leggono all'apertura; senza rete restano gli ultimi numeri letti.

### G2.1 Viaggi ed etichette
- I tag con almeno una spesa, dall'ultimo usato: nome, primo e ultimo giorno ("12–15 ago 2027"), totale su **tutto il periodo del tag**. **3 visibili**, gli altri con "Tutte le etichette (7)" nello stesso posto.
- Tocco → il tag: totale e categorie a barre. Vale la scelta di G1.3, anche nell'elenco, che allora dice "La mia parte"; con un membro solo c'è sempre la propria parte.
- Tocco su una categoria → Movimenti, Tutti, tutto il periodo, con quel tag e quella categoria.

### G2.2 Spese per il 730
- Per **anno** (frecce, dall'anno della data di inizio a quello in corso), per **chi ha pagato** e per categoria, a **importo intero**. "Pagate da te" è completo; per gli altri "Pagate da Bruno · Solo condivise".
- Una macrocategoria tutta detraibile (Salute) è una riga sola; le altre per sottocategoria ("Animali › Veterinario"). Con il numero di spese; tocco → Movimenti con le spese di quella riga.
- Contano le righe con "Detraibile 730" di tipo Spesa, **anche fuori dal bilancio**, e Anticipo (Rimborsabile da terzi), dalla propria data di inizio.
- Di un **anticipo** conta la parte **non ancora rimborsata**: "80,00 €", poi "60,00 €" dopo un rimborso di 20,00 €; rimborsato per intero non compare più. In Movimenti la riga resta, con il suo importo intero.
- Le spese in un'altra valuta compaiono in Movimenti, ma non nei totali (sezione 0).
- Nota: "Chi può detrarre dipende dal documento e da chi ha pagato: verifica con chi prepara il 730." Tasto "Esporta in PDF" per l'anno mostrato.

### G2.3 Esportazione
Foglio "Esporta": cosa, periodo, "Condividi", che apre il foglio di condivisione di Android. **Solo ciò che la persona vede nell'app**, letto di nuovo in quel momento; senza rete è disattivata.

| Cosa | File | Periodo |
|---|---|---|
| Movimenti | `movimenti-2027-09.csv` | come in G1.1 |
| Riepilogo dell'anno | `riepilogo-2027.pdf` | un anno |
| Spese per il 730 | `spese-730-2027.pdf` | un anno |

- **CSV:** una riga per ogni riga di "Tutti", dalla più vecchia; `;`, virgola nei decimali, UTF-8 con BOM. Colonne: Data, Esercente, Tipo, Categoria, Sottocategoria, Importo, Valuta, Tua quota, Pagato da, Condivisa con, Conto (solo i propri), Tag, Detraibile 730, Fuori dal bilancio. Un testo che comincia con `=`, `+`, `-` o `@` prende un apostrofo davanti, perché non diventi una formula.
- **PDF:** A4 in bianco e nero, creati sul dispositivo. Riepilogo: spese, entrate, "Ti resta", spese proprie e condivise per categoria. 730: totali di G2.2, con i nomi di chi ha pagato e la nota.
- Il file sta nella cache privata dell'app solo per la condivisione: si cancella con l'esportazione dopo o con "Esci".
- Senza dati nel periodo: "Niente da esportare in questo periodo".

## Stati
- **Senza spese nel periodo:** "Nessuna spesa in questo periodo" al posto del numero in alto e delle categorie; le altre card restano se hanno qualcosa da dire. In Personale, con un'entrata già arrivata, resta il numero in alto con "Ti resta". **Prima della data di inizio:** "La casa parte il 1° gennaio".
- **Caricamento:** segnaposti delle card. **Errore:** "Non riesco a caricare l'analisi" con "Riprova".
- **Offline:** ultimi numeri letti con il chip "Offline"; un periodo mai aperto: "Serve la connessione". Esportazione disattivata.
- **Testo al 200% e schermi piccoli:** scorrimento; sotto i 360 dp, o con il testo oltre il 130%, la ciambella va sopra l'elenco; con il testo oltre il 130% gli importi vanno sotto i nomi. **Tablet:** colonna centrata di 640 dp.

## Criteri di accettazione
1. Il numero di Personale è quello di "Le tue spese" nel Riepilogo per lo stesso mese.
2. Il 10 giugno la media conta i mesi prima fino al 10.
3. Il primo mese della casa non mostra confronti.
4. Bruno spegne "Mostra le mie entrate": per Anna le sue entrate escono dal totale e dal foglio, e compare la nota.
5. Un piano condiviso compare solo in Comune, uno proprio solo in Personale.
6. "Non è ricorrente" toglie l'esercente per chi lo tocca, non per gli altri membri.
7. Una spesa personale di Bruno con il 730 non compare nel report di Anna; una condivisa pagata da Bruno sì, a importo intero.
8. Il CSV di un mese ha le stesse righe di Movimenti › Tutti, senza i piani a rate e con gli addebiti dei pagamenti PayPal.
