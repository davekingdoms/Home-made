import 'package:homemade/features/finance/classification/classification_remote.dart';
import 'package:homemade/features/finance/investments/investment_model.dart';
import 'package:homemade/features/finance/investments/micro_number.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'investments_repository.g.dart';

/// A price to save: a null `price` deletes the one of that day.
typedef PriceEntry = ({String investmentId, DateTime date, MicroNumber? price});

/// The investments on Supabase (`docs/spec/schema.md`, section 11). Every
/// method throws when Supabase cannot be reached or answers with an error
/// without a key; a refusal with a key comes as an [OpResult].
abstract interface class InvestmentsRepository {
  /// Everything, with the numbers of the year of [today].
  Future<InvestmentsData> read(DateTime today);

  /// A new investment with the [id] made on the device, so that one more
  /// try does not make a second one. [opening] is what is held today.
  Future<OpResult> createInvestment({
    required String id,
    required String name,
    required AssetClass assetClass,
    String? isin,
    InvestmentOperation? opening,
    List<InvestmentPrice> prices = const [],
  });

  /// Name, ISIN, kind and archive of the investment [id] at [version].
  Future<OpResult> updateInvestment({
    required String id,
    required int version,
    required String name,
    required AssetClass assetClass,
    required bool archived,
    String? isin,
  });

  /// [operation], new or at its version. [price] is the one of that day,
  /// when it was typed.
  Future<OpResult> saveOperation(
    InvestmentOperation operation, {
    required bool isNew,
    MicroNumber? price,
  });

  Future<OpResult> deleteOperation({required String id, required int version});

  /// All the [prices] or none.
  Future<OpResult> savePrices(List<PriceEntry> prices);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
InvestmentsRepository investmentsRepository(Ref ref) => throw StateError(
  'investmentsRepositoryProvider must be overridden at startup',
);
