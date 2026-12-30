# Grafici di andamento

Linea del saldo o del valore nel tempo in **Conti** (H1), **Analisi** (G1), dettaglio del conto (H2), dettaglio dell'investimento (H7) e dettaglio del salvadanaio (C4.1). Schermate in [`conti.md`](conti.md), [`investimenti.md`](investimenti.md) e [`riepilogo-saldi.md`](riepilogo-saldi.md), componente in [`stile.md`](stile.md), funzioni in [`schema.md`](schema.md). Esempi inventati.

**Quando arriva cosa.** GRAF.1: saldo di ogni giorno e funzioni di lettura, senza schermate. GRAF.2: componente e schermate.

## 1. Dove

| Schermata | Linea | Sotto l'importo |
|---|---|---|
| **H1**, card in alto, tre pagine da scorrere con i pallini | "I tuoi conti", "Investimenti", "Patrimonio" (conti e investimenti insieme) | "+120,00 € dal 2 gen" |
| **G1**, in Personale, ultima card | Le stesse tre pagine di H1, nel periodo scelto in alto | "+120,00 € nel periodo" |
| **H2** | Saldo del conto | — |
| **H7** | Valore dell'investimento e, tratteggiato, il **costo** | — |
| **C4.1** | Totale del salvadanaio, a gradini | — |

- La pagina "Patrimonio" prende il posto della riga "Con gli investimenti …". Senza investimenti c'è solo la prima pagina, senza pallini.
- **G1:** mai in Comune, perché i conti sono solo di chi li ha; da soli in casa tutto è Personale. Una pagina senza giorni nel periodo non c'è; quelle di investimenti e patrimonio solo se nel periodo c'erano investimenti.
- Niente grafici nell'hub e in C1; nessun totale dei salvadanai, che hanno obiettivi diversi e membri diversi.
- Visibilità: quella dei dati. Conti, investimenti e patrimonio solo del proprietario; il salvadanaio a tutti i suoi membri. Uguale con 1, 2, 3 o più membri.

## 2. Dati

**Conti delle banche, carte e PayPal.** La banca dà solo il saldo del momento: il server ne tiene uno per giorno (l'ultimo letto, giorno italiano), per ogni valuta e tipo.
- Un giorno senza lettura ha il saldo di quello prima.
- **Prima del primo saldo tenuto** il saldo si stima: quel saldo meno i movimenti della banca arrivati in mezzo, dalla data di inizio del membro o, se è dopo, dal primo giorno che la banca ha dato al primo aggiornamento (`accounts.history_from`). È l'unico caso in cui un saldo si calcola dai movimenti, e vale solo per il grafico: il tratto è **punteggiato**, con la nota "Punteggiato: fino al 2 gen è calcolato dai movimenti.".
- Tutta la linea usa il tipo di saldo mostrato adesso ("Saldo mostrato").

**Contanti e conti manuali:** saldo iniziale e movimenti, dalla data di inizio del membro. Niente di stimato; prima della data di inizio c'è solo il giorno di oggi.

**Totale dei conti:** la somma, dal primo giorno del conto più vecchio. Un conto che comincia dopo vale prima il suo primo saldo (tratto stimato), così il suo arrivo non sembra un'entrata. Un conto escluso dal totale non conta mai; uno archiviato conta fino al giorno prima.

**Investimenti:** quote di quel giorno × ultimo prezzo confermato fino a quel giorno (i prezzi in uso dello "Storico dei prezzi", [`investimenti.md`](investimenti.md); correggendone o eliminandone uno la linea cambia), più i versamenti senza quote. Prima del primo prezzo vale quel prezzo; senza nessun prezzo il costo. Con i prezzi scritti a mano di rado la linea è piatta e fa un salto a ogni prezzo.

**Patrimonio:** conti e investimenti, dal giorno in cui ci sono entrambi; con tutti i conti esclusi dal totale, i soli investimenti.

**Salvadanaio:** somma delle voci fino a quel giorno, dalla prima.

L'ultimo valore è sempre il numero mostrato nella schermata.

**Variazione** ("+120,00 € nel periodo"): ultimo valore meno quello del giorno prima del periodo, così conta anche ciò che si muove il primo giorno. Se prima non c'è niente, ultimo valore meno il primo, con il testo "dal 2 gen": è sempre così fuori da G1.
- Investimenti: **senza i versamenti** (acquisti, vendite e posizione iniziale), con il testo "dal 2 gen, senza i versamenti": un acquisto non è un guadagno.
- Patrimonio: senza le posizioni iniziali, che sono soldi già presenti prima di inserirle.

## 3. Lettura

- **Quanto si vede:** in H1, H2, H7 e C4.1 **sempre tutta la linea**, dal primo giorno tenuto. In G1 il **periodo scelto in alto** ([`analisi.md`](analisi.md), G1.1): mese, trimestre, anno o intervallo, fino a oggi se è in corso; importo e variazione sono quelli del suo ultimo giorno. Nessun grafico ha un periodo suo.
- **Asse verticale:** da 2 a 4 valori tondi a sinistra ("6.000 €"), ognuno con una linea sottile. La scala non parte da zero, ma copre almeno il 20% del valore più alto: un'oscillazione piccola resta piccola.
- **Asse orizzontale:** primo e ultimo giorno; "oggi" se è quello di oggi.
- **Con il dito** sulla linea: giorno e importo ("1.218,37 € · 5 feb"), anche il costo per gli investimenti; tolto il dito torna l'ultimo giorno. Trascinando in orizzontale si scorrono i giorni; in H1 e G1 con più pagine il trascinamento cambia pagina e i giorni si leggono tenendo premuto.
- **Colore:** quello della palette, mai verde o rosso: `credito` e `debito` restano ai saldi tra membri.

## 4. Stati

- **Meno di 7 giorni di dati:** nessun grafico, la schermata resta com'era. In H1 e G1 vale per tutte e tre le linee: se almeno una basta ci sono le pagine, e quella troppo corta ha solo l'importo. In G1 contano i giorni della linea intera, non quelli del periodo: il primo giorno del mese ci sono importo e variazione, la linea dal secondo.
- **Caricamento, offline ed errore:** resta l'ultima linea letta nella sessione, altrimenti il grafico non c'è; mai un errore solo per il grafico.
- **TalkBack:** primo e ultimo valore, minimo e massimo con il loro giorno; le pagine sono pulsanti.
- **Testo grande:** i valori dell'asse al massimo al 130%. **Tablet:** la larghezza della colonna, 640 dp.
