/// Why Supabase refused a classification, as the screens say it after
/// "Non salvato: " (`docs/spec/dettaglio.md`, section 1): the keys of
/// `docs/spec/schema.md`, section 5. Never a value of the line.
const refusalTexts = {
  'category_required': 'manca la categoria',
  'category_kind_mismatch': 'la categoria non va con il tipo',
  'category_archived': 'la categoria è stata archiviata',
  'personal_category_not_owned': 'la categoria non è più disponibile',
  'personal_tag_not_owned': 'un tag non è più disponibile',
  'shared_line_personal_category':
      'una spesa condivisa usa una categoria condivisa',
  'shared_line_personal_tag': 'una spesa condivisa usa solo tag condivisi',
  'shared_line_cash_difference': 'la Differenza di cassa non si divide',
  'kind_not_allowed': 'questo tipo non è possibile per questo movimento',
  'saving_not_personal': 'un risparmio è solo di chi ha pagato',
  'no_members': 'nessun membro nella ripartizione',
  'line_linked':
      'il movimento è collegato a un giroconto, a un conguaglio, a un '
      'anticipo o a un investimento',
  'conflict': 'modificato altrove',
  // The direct actions of E1 and E6 (PR 5.5).
  'invalid_parts': 'la prima riga non può restare a zero o cambiare segno',
  'invalid_amount': 'la prima riga non può restare a zero o cambiare segno',
  'first_line': 'la prima riga tiene il resto',
  'movement_before_start_date': "la data è prima dell'inizio",
  'plan_deleted': "il piano non c'è più",
  'funding_account_not_valid': 'questo conto non può addebitare PayPal',
  // Advances and refunds (E4, E5.3, E1.11).
  'currency_not_supported': 'solo in euro per ora',
  'invalid_advance': 'questo movimento non può essere un anticipo',
  'split_not_allowed': 'questa riga non si può dividere',
  'contact_not_valid': 'la persona non è più nella tua rubrica',
  'advance_has_refunds': "l'anticipo ha già dei rimborsi",
  'advance_not_found': "l'anticipo non c'è più",
  'advance_not_open': "l'anticipo è già chiuso",
  'refund_exceeds_residual':
      "il rimborso supera quello che resta dell'anticipo",
  // Debts, repayments and settlements with a person (docs/spec/debiti.md).
  'debt_not_found': "il debito non c'è più",
  'debt_not_open': 'il debito è già chiuso',
  'debt_has_repayments': 'il debito ha già delle restituzioni',
  'repayment_exceeds_residual':
      'la restituzione supera quello che resta da restituire',
  'invalid_debt': 'questo movimento non può essere un debito',
  'offset_linked': 'fa parte di un pareggio: annulla quello',
  'contact_mismatch': 'le voci non sono tutte della stessa persona',
  'not_balanced': 'gli importi sono cambiati: ricontrolla le voci',
  'movement_in_future': 'la data è nel futuro',
  'account_not_allowed': 'il conto Contanti non è disponibile',
  // Deleting a manual account (H2).
  'account_has_advances':
      'togli prima gli anticipi dei suoi movimenti e i loro rimborsi',
  // A payment in another currency that took the euro of its charge.
  'funded_payment_linked':
      'il pagamento PayPal è collegato a un anticipo, a un rimborso o a un '
      'conguaglio: togli prima quello',
};

/// `not_found` of a transfer being undone (E1.11).
const transferGone = "il giroconto non c'è più";

/// The key of a member who cannot have a share at the date of the line.
const memberNotEligible = 'member_not_eligible';

/// Text of any other key.
const unexpectedRefusal = 'errore imprevisto';

/// The text of the refusal [key]. For `member_not_eligible` [memberName] is
/// the member the app found among those who left or start later; without
/// it, a member in general.
String refusalText(String? key, {String? memberName}) {
  if (key == memberNotEligible) {
    return memberName == null
        ? 'un membro non può avere una quota in questa data'
        : '$memberName non può avere una quota in questa data';
  }
  return refusalTexts[key] ?? unexpectedRefusal;
}

/// What the outcomes of a transfer by hand say (E5.3).
const transferRefusalTexts = {
  'account_not_allowed': 'Questo conto non può fare giroconti a mano',
  'transfer_side_not_valid': 'Il movimento scelto non è più collegabile',
};
