# Hub

Specifica dell'hub (B1). **Per ora descrive solo la casa**; il resto della schermata arriva con le prossime iterazioni. Disegno e colori della casa in [`stile.md`](stile.md), sezione 9; rotte in [`navigazione.md`](navigazione.md). Esempi inventati.

## 1. Casa

### 1.1 Principi
- L'hub mostra **solo le sezioni disponibili**: oggi Finanze.
- La casa è **notturna e ferma**: notte anche nel tema chiaro, nei colori della palette dell'utente; nessuna animazione oltre lo stato premuto, quindi con "riduci animazioni" non cambia nulla.
- La casa occupa tutta la card che riceve (raggio 32). **Sotto 180 dp di altezza** non si disegna nulla e il lettore di schermo non la trova.

### 1.2 Stanze e luce

| Stanza | Posizione | Sezione | Nella fase 1 |
|---|---|---|---|
| `studio` | in alto a sinistra | Finanze | accesa e arredata, sempre |
| `camera` | in alto a destra | nessuna | buia e vuota |
| `cucina` | in basso a sinistra | nessuna | buia e vuota |
| `ingresso` | in basso a destra, con la porta | nessuna | buia e vuota |

- La luce dice che la sezione **esiste**, non che c'è qualcosa da fare: i movimenti da classificare si vedono nel badge, non nella luce. La cuccia in giardino non ha stato.

### 1.3 Etichetta
- Solo sullo studio, **fuori dalla stanza**, a sinistra della casa, centrata sull'altezza della stanza.
- Due forme, a scelta dell'utente (la scelta arriva con le impostazioni dell'hub; predefinita: icone):
  - **Icone:** segnaposto tondo da 36 dp (icona 18), 40 dp (icona 20) nella classe di larghezza estesa; fondo `tertiary`, icona `onTertiary`, bordo 2 dp nel colore del cielo notturno. Badge in alto a destra.
  - **Testo:** pillola "Finanze" alta 20 dp, `onTertiary` su `tertiary`, con il badge dopo il testo.
- **Badge:** il numero di movimenti da classificare, piani compresi. Nascosto con 0; da 100 in su "99+". Colori del badge del contatore (`stile.md`, sezione 2.1).
- **Testo di sistema** limitato al 130%: pillola e badge crescono col testo, il segnaposto tondo no.
- L'etichetta non sta **mai a meno di 8 dp dal bordo sinistro** della card: se non c'è spazio si sposta a destra, sopra il muro.

### 1.4 Tocco
- Lo studio e la sua etichetta aprono Finanze: stato premuto, anello del fuoco, area di almeno 48 × 48 ciascuno. Se lo studio disegnato è più piccolo, la sua area si allarga attorno al centro.
- Le altre stanze, la cuccia, il giardino e il cielo non reagiscono.

### 1.5 Lettore di schermo
- La casa è un'immagine: "Casa: lo studio acceso è Finanze, le altre stanze sono vuote".
- Un solo tasto per lo studio: "Finanze, 8 da classificare"; "Finanze" quando non c'è niente da classificare. Il numero è quello vero, anche oltre 99.
- Le etichette disegnate sono nascoste al lettore.
