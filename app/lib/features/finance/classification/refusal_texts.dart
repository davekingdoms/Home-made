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
  'line_linked': 'il movimento è collegato a un giroconto o a un conguaglio',
  'conflict': 'modificato altrove',
};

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
