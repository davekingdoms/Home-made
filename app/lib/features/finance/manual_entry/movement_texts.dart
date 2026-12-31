import 'package:homemade/features/finance/classification/refusal_texts.dart';

/// Texts of F2 and of the queue of the new movements
/// (`docs/spec/inserimento.md`).
const newMovementTitle = 'Nuovo movimento';
const editMovementTitle = 'Modifica movimento';
const amountLabel = 'Importo';
const saveLabel = 'Salva';
const saveAndNewLabel = 'Salva e nuovo';
const savedSnack = 'Salvato';
const queuedSnack = 'Salvato · verrà inviato appena sei online';
const chooseValue = 'Scegli';
const optionalValue = 'Facoltativa';
const optionalTagsValue = 'Facoltativi';
const noAccountValue = 'Nessun conto';
const descriptionTitle = 'Descrizione';
const payerTitle = 'Pagato da';
const payerPeopleTitle = 'Persone esterne';
const payerPeopleNote =
    'Se ha pagato una persona esterna, la spesa conta nel tuo bilancio e in '
    'Saldi vedi quanto devi restituire.';
const newPersonOption = 'Nuova persona';
const payerNote =
    'Se ha pagato un altro membro, la spesa non va su un tuo conto: la '
    'vedrete tu e chi ha pagato.';
const unsentLabel = 'Da inviare';
const notSentLabel = 'Non inviato';
const unsentNote = 'Verrà inviato appena sei online.';
const correctLabel = 'Correggi';
const deleteLabel = 'Elimina';
const deleteTitle = 'Eliminare il movimento?';
const deleteText =
    'Il movimento non conterà più nei conti, nel bilancio e nei saldi.';
const deleteTransferText =
    'Il movimento non conterà più nei conti, nel bilancio e nei saldi, e il '
    'giroconto si annulla.';
const deleteRefundText =
    'Il movimento non conterà più nei conti e nei saldi, e l’anticipo si '
    'riapre per questo importo.';
const deleteRepaymentText =
    'Il movimento non conterà più nei conti, e devi di nuovo questi soldi.';
const deleteDebtText =
    'La spesa non conterà più nel bilancio e nei saldi, e non risulterà più '
    'che devi restituire questi soldi.';
const deletedSnack = 'Movimento eliminato';
const linkedAccountNote = 'Già collegato: si riconosce da solo';
const moveToCashLabel = 'Sposta sui miei Contanti';
const movedToCashSnack = 'Spostata sui tuoi Contanti';
const separateLabel = 'Non è la stessa spesa';
const separateTitle = 'Separare le due spese?';
const separateAction = 'Separa';
const separatedSnack = 'Spese separate';
const mergedLabel = 'Unita';

/// "La spesa inserita da Anna torna com'era e questo movimento torna da
/// classificare." (F-7).
String separateText(String name) =>
    "La spesa inserita da $name torna com'era e questo movimento torna da "
    'classificare.';

/// "Inserita a mano da Anna · 5 dic": E1 of a movement of the bank merged
/// with a manual one.
String mergedFromText(String name, String day) =>
    'Inserita a mano da $name · $day';

/// "Inserita da Anna": E1 of an expense without account, for who paid it.
String enteredByText(String name) => 'Inserita da $name';

/// "La vedrà anche Bruno, che può correggerla. Se arriva dalla sua banca,
/// la uniamo da sola." (F-6).
String otherPayerNote(String name) =>
    'La vedrà anche $name, che può correggerla. Se arriva dalla sua banca, '
    'la uniamo da sola.';

/// "Dovrai restituire 40,00 € a Marta: lo trovi in Saldi. Quando li
/// restituisci, il pagamento non conta una seconda volta."
String creditorNote(String name, String amount) =>
    'Dovrai restituire $amount a $name: lo trovi in Saldi. Quando li '
    'restituisci, il pagamento non conta una seconda volta.';

/// "Il prelievo arriverà da Banca Alfa: lo collegheremo da solo."
String withdrawalNote(String account) =>
    'Il prelievo arriverà da $account: lo collegheremo da solo.';

/// "Il versamento arriverà su Banca Alfa: lo collegheremo da solo."
String depositNote(String account) =>
    'Il versamento arriverà su $account: lo collegheremo da solo.';

/// "La casa parte il 1° gen: da quel giorno potrai inserire movimenti".
String notStartedSnack(String day) =>
    'La casa parte il $day: da quel giorno potrai inserire movimenti';

/// Why Supabase refused a new movement, inside a sentence: the keys of
/// `save_manual_movement` (`docs/spec/schema.md`, section 5), then those of
/// `classify_lines`. Never a value of the movement.
const movementRefusalTexts = {
  'payer_not_allowed': 'solo una spesa senza conto può pagarla un altro membro',
  'account_not_allowed': 'questo conto non si può usare qui',
  'movement_in_future': 'la data è nel futuro',
  'movement_before_start_date': 'la data è prima del tuo inizio',
  'transfer_already_recorded': 'questo prelievo è già arrivato dalla banca',
  'invalid_movement': 'il movimento non è valido',
};

/// The reason of the refusal [key], inside a sentence.
String movementRefusal(String? key, {String? memberName}) =>
    movementRefusalTexts[key] ?? refusalText(key, memberName: memberName);

/// The reason of the refusal [key] as a snackbar of F2: "La data è prima
/// del tuo inizio".
String movementRefusalSnack(String? key, {String? memberName}) {
  final text = movementRefusal(key, memberName: memberName);
  return '${text[0].toUpperCase()}${text.substring(1)}';
}

/// "Non inviato: la data è prima del tuo inizio." in E1.
String notSentText(String? key) => '$notSentLabel: ${movementRefusal(key)}.';
