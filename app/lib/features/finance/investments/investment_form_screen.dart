import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:homemade/core/money/money.dart';
import 'package:homemade/design/content_column.dart';
import 'package:homemade/features/finance/detail/detail_parts.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/investment_parts.dart';
import 'package:homemade/features/finance/investments/investments_controller.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:homemade/features/finance/investments/operation_sheet.dart'
    show sharesLabel, totalCostLabel;
import 'package:homemade/features/household/household_dates.dart';
import 'package:homemade/theme/dimens.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

/// Texts of H8 (`docs/spec/investimenti.md`).
const newInvestmentTitle = 'Nuovo investimento';
const editInvestmentTitle = 'Modifica';
const investmentNameLabel = 'Nome';
const isinLabel = 'ISIN (facoltativo)';
const assetClassLabel = 'Tipo';
const alreadySavedSnack =
    'Era già stato salvato al primo tentativo: controlla i dati.';
const heldTitle = 'Cosa hai oggi';
const averagePriceLabel = 'Prezzo medio';
const averagePriceFieldLabel = 'Prezzo medio di carico';
const lastPriceLabel = 'Ultimo prezzo';
const lastPriceDayLabel = 'Del';
const yearStartPriceLabel = 'Prezzo del 31 dicembre (facoltativo)';
const investmentFormNote =
    'Trovi questi dati nella pagina degli investimenti della tua banca. Il '
    "prezzo del 31 dicembre serve solo per il guadagno dall'inizio "
    "dell'anno.";
const worthTodayLabel = 'Vale oggi';
const saveInvestmentLabel = 'Salva';
const openInvestmentLabel = "Apri l'investimento";
const _maxName = 80;

/// The fields shared by H8 and by "Modifica": name, ISIN and kind.
class _IdentityFields extends StatelessWidget {
  const new({
    required this.name,
    required this.isin,
    required this.assetClass,
    required this.onChanged,
    required this.onAssetClass,
    this.autofocus = false,
  });

  final TextEditingController name;
  final TextEditingController isin;
  final AssetClass assetClass;
  final VoidCallback onChanged;
  final ValueChanged<AssetClass> onAssetClass;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.md,
    children: [
      TextField(
        controller: name,
        autofocus: autofocus,
        textCapitalization: TextCapitalization.sentences,
        maxLength: _maxName,
        decoration: const InputDecoration(
          labelText: investmentNameLabel,
          counterText: '',
        ),
        onChanged: (_) => onChanged(),
      ),
      TextField(
        controller: isin,
        textCapitalization: TextCapitalization.characters,
        autocorrect: false,
        maxLength: 12,
        decoration: const InputDecoration(
          labelText: isinLabel,
          counterText: '',
        ),
        onChanged: (_) => onChanged(),
      ),
      DropdownButtonFormField<AssetClass>(
        initialValue: assetClass,
        style: Theme.of(context).textTheme.bodyLarge,
        decoration: const InputDecoration(labelText: assetClassLabel),
        items: [
          for (final value in AssetClass.values)
            DropdownMenuItem(value: value, child: Text(value.label)),
        ],
        onChanged: (value) {
          if (value != null) onAssetClass(value);
        },
      ),
    ],
  );
}

String? _isinOf(TextEditingController controller) {
  final isin = controller.text.trim().toUpperCase();
  return isin.isEmpty ? null : isin;
}

/// Nuovo investimento (H8): what it is and what is held today, with the
/// average price or the total cost, the last price and, if known, the one
/// of 31 December. Without shares it is saved empty, for a first purchase
/// from H7.
class InvestmentFormScreen extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<InvestmentFormScreen> createState() =>
      _InvestmentFormScreenState();
}

class _InvestmentFormScreenState extends ConsumerState<InvestmentFormScreen> {
  final _name = TextEditingController();
  final _isin = TextEditingController();
  final _shares = TextEditingController();

  /// The average price or the total cost, as [_byAverage] says.
  final _cost = TextEditingController();
  final _price = TextEditingController();
  final _yearStart = TextEditingController();
  AssetClass _assetClass = AssetClass.other;
  bool _byAverage = true;

  /// Made once: the save can go again without a second investment.
  final String _id = const Uuid().v4();
  final String _openingId = const Uuid().v4();
  late final DateTime _today = dateOnly(ref.read(wallClockProvider)());
  late DateTime _priceDate = _today;
  bool _saving = false;
  String? _error;

  /// The investment that has the same ISIN.
  String? _existing;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _isin,
      _shares,
      _cost,
      _price,
      _yearStart,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _changed() => setState(() {
    _error = null;
    _existing = null;
  });

  MicroNumber? get _quantity => MicroNumber.tryParse(_shares.text);
  MicroNumber? get _lastPrice => MicroNumber.tryParse(_price.text);
  MicroNumber? get _yearPrice => MicroNumber.tryParse(_yearStart.text);

  /// The total cost in cents; null when it is not known.
  int? get _costCents {
    if (!_byAverage) return tryParseCents(_cost.text);
    final price = MicroNumber.tryParse(_cost.text);
    final shares = _quantity;
    return price == null || shares == null ? null : shares.centsAt(price);
  }

  bool get _valid {
    bool fits(TextEditingController field, Object? value) =>
        field.text.isEmpty || value != null;
    if (_name.text.trim().isEmpty) return false;
    if (!fits(_price, _lastPrice) || !fits(_yearStart, _yearPrice)) {
      return false;
    }
    // Shares and cost together, or none.
    return _shares.text.isEmpty
        ? _cost.text.isEmpty
        : _quantity != null && _costCents != null;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
      _existing = null;
    });
    final router = GoRouter.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final isin = _isinOf(_isin);
    var alreadySaved = false;
    final yearEnd = DateTime(_today.year - 1, 12, 31);
    final quantity = _quantity;
    final outcome = await ref.read(investmentsControllerProvider.notifier).save(
      (repository) async {
        final result = await repository.createInvestment(
          id: _id,
          name: _name.text.trim(),
          isin: isin,
          assetClass: _assetClass,
          opening: quantity == null
              ? null
              : InvestmentOperation(
                  id: _openingId,
                  investmentId: _id,
                  kind: OperationKind.opening,
                  date: _today,
                  shares: quantity,
                  amountCents: _costCents!,
                  version: 1,
                ),
          prices: [
            if (_lastPrice case final price?)
              InvestmentPrice(
                investmentId: _id,
                date: _priceDate,
                price: price,
              ),
            if (_yearPrice case final price?
                when _lastPrice == null || !isSameDay(_priceDate, yearEnd))
              InvestmentPrice(investmentId: _id, date: yearEnd, price: price),
          ],
        );
        alreadySaved = result.status == 'unchanged';
        return result;
      },
    );
    if (!mounted) return;
    if (outcome.saved) {
      unawaited(router.pushReplacement<void>(investmentPath(_id)));
      if (alreadySaved) {
        // An earlier try had arrived without its answer: what was typed
        // after it is not saved.
        messenger.showSnackBar(
          const SnackBar(
            content: Text(alreadySavedSnack),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    setState(() {
      _saving = false;
      _error = investmentRefusal(outcome);
      if (outcome.key == 'isin_taken' && isin != null) {
        _existing = ref
            .read(investmentsControllerProvider)
            .data
            ?.withIsin(isin)
            ?.id;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quantity = _quantity;
    final price = _lastPrice;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Chiudi',
          icon: const Icon(Symbols.close_rounded),
          onPressed: () => context.pop(),
        ),
        title: const Text(newInvestmentTitle),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.sm),
            child: TextButton(
              onPressed: _valid && !_saving ? () => unawaited(_save()) : null,
              child: const Text(saveInvestmentLabel),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.screenMargin),
        children: [
          ContentColumn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: AppSpacing.md,
              children: [
                if (_error case final error?) SheetError(error),
                if (_existing case final id?)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () =>
                          context.pushReplacement(investmentPath(id)),
                      child: const Text(openInvestmentLabel),
                    ),
                  ),
                _IdentityFields(
                  name: _name,
                  isin: _isin,
                  assetClass: _assetClass,
                  autofocus: true,
                  onChanged: _changed,
                  onAssetClass: (value) => setState(() => _assetClass = value),
                ),
                Text(
                  heldTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                NumberField(
                  controller: _shares,
                  label: sharesLabel,
                  decimals: 6,
                  onChanged: (_) => _changed(),
                ),
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text(averagePriceLabel)),
                    ButtonSegment(value: false, label: Text(totalCostLabel)),
                  ],
                  selected: {_byAverage},
                  showSelectedIcon: false,
                  onSelectionChanged: (values) => setState(() {
                    _byAverage = values.single;
                    _cost.clear();
                  }),
                ),
                NumberField(
                  controller: _cost,
                  label: _byAverage ? averagePriceFieldLabel : totalCostLabel,
                  decimals: _byAverage ? 6 : 2,
                  euros: true,
                  onChanged: (_) => _changed(),
                ),
                FieldPair(
                  NumberField(
                    controller: _price,
                    label: lastPriceLabel,
                    decimals: 6,
                    euros: true,
                    onChanged: (_) => _changed(),
                  ),
                  DayField(
                    label: lastPriceDayLabel,
                    date: _priceDate,
                    today: _today,
                    onChanged: _saving
                        ? null
                        : (date) => setState(() => _priceDate = date),
                  ),
                ),
                NumberField(
                  controller: _yearStart,
                  label: yearStartPriceLabel,
                  decimals: 6,
                  euros: true,
                  onChanged: (_) => _changed(),
                ),
                const InvestmentNote(investmentFormNote),
                if (quantity != null && price != null)
                  ValueLine(
                    worthTodayLabel,
                    Money(quantity.centsAt(price)).format(),
                    strong: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "Modifica" of H7: name, ISIN and kind of [investment]. It pops true
/// when saved.
class InvestmentEditSheet extends ConsumerStatefulWidget {
  const new({required this.investment, super.key});

  final Investment investment;

  @override
  ConsumerState<InvestmentEditSheet> createState() =>
      _InvestmentEditSheetState();
}

class _InvestmentEditSheetState extends ConsumerState<InvestmentEditSheet> {
  late final _name = TextEditingController(text: widget.investment.name);
  late final _isin = TextEditingController(text: widget.investment.isin);
  late AssetClass _assetClass = widget.investment.assetClass;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _isin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    final investment = widget.investment;
    final outcome = await ref
        .read(investmentsControllerProvider.notifier)
        .save(
          (repository) => repository.updateInvestment(
            id: investment.id,
            version: investment.version,
            name: _name.text.trim(),
            isin: _isinOf(_isin),
            assetClass: _assetClass,
            archived: investment.archived,
          ),
        );
    if (!mounted) return;
    if (outcome.saved) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = investmentRefusal(outcome);
    });
  }

  @override
  Widget build(BuildContext context) => InvestmentSheet(
    children: [
      const SheetTitle(editInvestmentTitle),
      _IdentityFields(
        name: _name,
        isin: _isin,
        assetClass: _assetClass,
        onChanged: () => setState(() => _error = null),
        onAssetClass: (value) => setState(() => _assetClass = value),
      ),
      if (_error case final error?) SheetError(error),
      FilledButton(
        onPressed: _saving || _name.text.trim().isEmpty
            ? null
            : () => unawaited(_save()),
        child: const Text(saveInvestmentLabel),
      ),
    ],
  );
}
