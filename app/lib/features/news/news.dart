import 'package:flutter/widgets.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'news.g.dart';

/// Something new for the users of the app, told once after the update that
/// brings it (`docs/spec/novita.md`).
@immutable
class NewsEntry {
  const new({
    required this.number,
    required this.version,
    required this.icon,
    required this.title,
    required this.text,
  });

  /// Grows by one at each entry and never changes: the device keeps the
  /// highest one seen.
  final int number;

  /// The version of the app that brings it, as in `pubspec.yaml`.
  final String version;

  final IconData icon;
  final String title;

  /// One or two lines, for who uses the app.
  final String text;
}

/// Every news of the app, the newest first.
///
/// A pull request that changes something the users notice adds its entry on
/// top, with the next number and the version of `pubspec.yaml`. The
/// repository is public: generic texts, no personal data.
const newsEntries = <NewsEntry>[
  NewsEntry(
    number: 39,
    version: '0.8.0',
    icon: Symbols.bedtime_rounded,
    title: 'Di notte il cane dorme',
    text:
        "Nella casa dell'hub, quando fa buio, il Labrador si addormenta "
        'nello studio accanto alla scrivania.',
  ),
  NewsEntry(
    number: 38,
    version: '0.8.0',
    icon: Symbols.redo_rounded,
    title: 'Se paga qualcun altro per te',
    text:
        'In Pagato da scegli una persona esterna: Saldi ricorda quanto devi. '
        'Puoi anche pareggiare con i tuoi anticipi.',
  ),
  NewsEntry(
    number: 37,
    version: '0.8.0',
    icon: Symbols.undo_rounded,
    title: 'Rimborsi più chiari',
    text:
        'Scegli Rimborso e l’app chiede quale: reso di un negozio e soldi '
        'restituiti contano nel bilancio, gli anticipi no.',
  ),
  NewsEntry(
    number: 36,
    version: '0.8.0',
    icon: Symbols.history_rounded,
    title: 'Tutte le modifiche ai prezzi',
    text:
        'Lo storico dei prezzi di un investimento mostra ogni variazione e '
        'tiene anche i prezzi corretti o eliminati.',
  ),
  NewsEntry(
    number: 35,
    version: '0.8.0',
    icon: Symbols.swap_vert_rounded,
    title: 'Cambiare tipo a un movimento',
    text:
        'Se il nuovo tipo vuole una categoria, la scegli subito e il '
        'movimento si salva al primo colpo.',
  ),
  NewsEntry(
    number: 34,
    version: '0.8.0',
    icon: Symbols.toys_rounded,
    title: 'Il cane con il peluche',
    text:
        'In "Animali di casa" puoi scegliere se il Labrador cammina nella '
        "casa dell'hub con un peluche in bocca.",
  ),
  NewsEntry(
    number: 33,
    version: '0.8.0',
    icon: Symbols.pets_rounded,
    title: 'Il Labrador cammina meglio',
    text:
        "Nella casa dell'hub il passo è più naturale. Ora ci sono anche il "
        'Labrador nero e quello marrone.',
  ),
  NewsEntry(
    number: 32,
    version: '0.8.0',
    icon: Symbols.currency_exchange_rounded,
    title: 'Categoria Rimborsi',
    text:
        'Una nuova categoria tra le entrate, per i rimborsi non collegati '
        'a un movimento.',
  ),
  NewsEntry(
    number: 31,
    version: '0.8.0',
    icon: Symbols.monitoring_rounded,
    title: 'Patrimonio in Analisi',
    text:
        'In Personale conti e investimenti nel periodo che scegli. I '
        'trimestri sono sempre Q1, Q2, Q3 e Q4.',
  ),
  NewsEntry(
    number: 30,
    version: '0.8.0',
    icon: Symbols.show_chart_rounded,
    title: 'Grafici di andamento',
    text:
        'Conti, investimenti e salvadanai nel tempo. In Conti scorri la card '
        'in alto; tieni premuto per leggere un giorno.',
  ),
  NewsEntry(
    number: 29,
    version: '0.8.0',
    icon: Symbols.palette_rounded,
    title: 'Palette Brescia',
    text:
        'Una nuova palette bordeaux in Aspetto. I movimenti fuori dal '
        'bilancio hanno un colore tutto loro.',
  ),
  NewsEntry(
    number: 28,
    version: '0.8.0',
    icon: Symbols.payments_rounded,
    title: 'Entrate nel Riepilogo',
    text:
        'Le tue entrate del mese sotto le spese. Il tuo saldo e il totale '
        'dei conti sono in una card più visibile.',
  ),
  NewsEntry(
    number: 27,
    version: '0.8.0',
    icon: Symbols.block_rounded,
    title: 'Pagamenti prima dell’inizio',
    text:
        'Un addebito PayPal di un pagamento precedente alla data di inizio '
        'resta fuori dal bilancio, e il dettaglio lo spiega.',
  ),
  NewsEntry(
    number: 26,
    version: '0.8.0',
    icon: Symbols.edit_note_rounded,
    title: 'Nome, nota e ora',
    text:
        'Cambia il nome di un movimento e aggiungi una nota. L’ora arriva '
        'dalla banca, quando c’è, o la scrivi tu.',
  ),
  NewsEntry(
    number: 25,
    version: '0.7.1',
    icon: Symbols.keyboard_rounded,
    title: 'Importi con la tua tastiera',
    text:
        'Importi, saldi e prezzi si scrivono con la tastiera del telefono, '
        'non più con quella dell’app.',
  ),
  NewsEntry(
    number: 24,
    version: '0.7.1',
    icon: Symbols.account_balance_rounded,
    title: 'Conti più chiari',
    text:
        'Il totale in una card, nomi dei conti per intero e, sul tablet, la '
        'barra laterale sempre ferma.',
  ),
  NewsEntry(
    number: 23,
    version: '0.7.1',
    icon: Symbols.receipt_rounded,
    title: 'Più spese nel 730',
    text:
        'Ora contano anche quelle fuori dal bilancio e quelle rimborsabili, '
        'per la parte non ancora rimborsata.',
  ),
  NewsEntry(
    number: 22,
    version: '0.7.0',
    icon: Symbols.notifications_rounded,
    title: 'Notifiche sulle spese',
    text:
        'Quando un mese è chiuso e quando una categoria supera la tua media. '
        'Si spengono in Impostazioni, Notifiche.',
  ),
  NewsEntry(
    number: 21,
    version: '0.7.0',
    icon: Symbols.savings_rounded,
    title: 'Salvadanai',
    text:
        'Dal Riepilogo: metti da parte per un obiettivo, da solo o con altri '
        'membri della casa.',
  ),
  NewsEntry(
    number: 20,
    version: '0.7.0',
    icon: Symbols.receipt_rounded,
    title: 'Report',
    text:
        'Da Analisi: il costo di un viaggio, le spese per il 730 e i tuoi '
        'dati in una tabella o in PDF.',
  ),
  NewsEntry(
    number: 19,
    version: '0.7.0',
    icon: Symbols.bar_chart_rounded,
    title: 'Analisi',
    text:
        'Quanto spendi e in cosa, le entrate, le rate e le spese '
        'ricorrenti, per qualunque periodo.',
  ),
  NewsEntry(
    number: 18,
    version: '0.6.0',
    icon: Symbols.event_repeat_rounded,
    title: 'PAC e movimenti collegati',
    text:
        'Collega gli addebiti ai tuoi investimenti. Con un PAC l’app '
        'riconosce i versamenti da sola.',
  ),
  NewsEntry(
    number: 17,
    version: '0.6.0',
    icon: Symbols.account_circle_rounded,
    title: 'La tua foto',
    text:
        'Da Impostazioni › Account scegli la foto del profilo: quella di '
        "Google, una tua o l'iniziale.",
  ),
  NewsEntry(
    number: 16,
    version: '0.6.0',
    icon: Symbols.delete_rounded,
    title: 'Elimina conti e movimenti',
    text:
        'Elimini un conto manuale dal suo menu e un movimento inserito a mano '
        'dal suo dettaglio.',
  ),
  NewsEntry(
    number: 15,
    version: '0.6.0',
    icon: Symbols.group_rounded,
    title: 'Notifiche della casa',
    text:
        'Ti avvisano di spese condivise, conguagli, consensi in scadenza e '
        'modifiche alla casa.',
  ),
  NewsEntry(
    number: 14,
    version: '0.6.0',
    icon: Symbols.trending_up_rounded,
    title: 'Investimenti',
    text:
        'In Conti puoi inserire i tuoi fondi: quote, prezzi e guadagno. Li '
        'vedi solo tu.',
  ),
  NewsEntry(
    number: 13,
    version: '0.6.0',
    icon: Symbols.currency_exchange_rounded,
    title: 'PayPal in valuta estera',
    text:
        'Un pagamento in dollari, sterline o franchi prende il costo in euro '
        'dell’addebito in banca.',
  ),
  NewsEntry(
    number: 12,
    version: '0.6.0',
    icon: Symbols.notifications_rounded,
    title: 'Notifiche',
    text:
        'Home-made ti avvisa dei nuovi movimenti e delle nuove versioni. '
        'Scegli quali ricevere in Impostazioni.',
  ),
  NewsEntry(
    number: 11,
    version: '0.6.0',
    icon: Symbols.swap_horiz_rounded,
    title: 'Addebiti PayPal senza doppioni',
    text:
        'Dal Riepilogo trasformi in giroconti quelli già classificati: '
        'categoria, quote e tag passano al pagamento.',
  ),
  NewsEntry(
    number: 10,
    version: '0.6.0',
    icon: Symbols.category_rounded,
    title: 'Categorie e tag',
    text:
        'In Impostazioni rinomini, sposti, unisci e archivi le categorie e '
        'i tag, e scegli quali condividere.',
  ),
  NewsEntry(
    number: 9,
    version: '0.6.0',
    icon: Symbols.calendar_month_rounded,
    title: 'Piani a rate',
    text:
        'Vedi quanto resta da pagare e le prossime rate. Puoi annullare un '
        'piano riconosciuto e ripristinarlo.',
  ),
  NewsEntry(
    number: 8,
    version: '0.6.0',
    icon: Symbols.contacts_rounded,
    title: 'Persone esterne',
    text:
        'Vedi in Saldi chi ti deve soldi, segna i rimborsi e manda un '
        'promemoria. In Impostazioni trovi la Rubrica.',
  ),
  NewsEntry(
    number: 7,
    version: '0.6.0',
    icon: Symbols.person_add_rounded,
    title: 'Anticipi e rimborsi',
    text:
        'Segna una spesa come rimborsabile da una persona esterna e abbina i '
        'rimborsi che arrivano.',
  ),
  NewsEntry(
    number: 6,
    version: '0.6.0',
    icon: Symbols.balance_rounded,
    title: 'Riepilogo e Saldi',
    text:
        'Chi deve quanto a chi, con i pagamenti proposti e il collegamento a '
        'PayPal.Me.',
  ),
  NewsEntry(
    number: 5,
    version: '0.6.0',
    icon: Symbols.add_circle_rounded,
    title: 'Movimenti a mano',
    text: 'Aggiungi un movimento dal tasto "+", anche senza connessione.',
  ),
  NewsEntry(
    number: 4,
    version: '0.6.0',
    icon: Symbols.account_balance_rounded,
    title: 'Conti',
    text:
        'Il dettaglio di ogni conto, i conti manuali e la sincronizzazione '
        'quando vuoi tu.',
  ),
  NewsEntry(
    number: 3,
    version: '0.6.0',
    icon: Symbols.settings_rounded,
    title: 'Impostazioni',
    text: 'Casa e membri, quote predefinite, blocco automatico e PayPal.',
  ),
  NewsEntry(
    number: 2,
    version: '0.6.0',
    icon: Symbols.partly_cloudy_day_rounded,
    title: 'Il cielo della casa',
    text:
        "Segue l'ora e il meteo del luogo che scegli in Impostazioni, "
        'Aspetto.',
  ),
  NewsEntry(
    number: 1,
    version: '0.6.0',
    icon: Symbols.pets_rounded,
    title: 'Animali di casa',
    text:
        'Aggiungi i tuoi in Casa e membri. Il Labrador miele passeggia nella '
        "casa dell'hub.",
  ),
];

/// The news of the app, the newest first. Tests override it.
@Riverpod(keepAlive: true)
List<NewsEntry> news(Ref ref) => newsEntries;

/// The entries of [news] with a number above [seen].
List<NewsEntry> unseenNews(List<NewsEntry> news, {required int seen}) => [
  for (final entry in news)
    if (entry.number > seen) entry,
];
