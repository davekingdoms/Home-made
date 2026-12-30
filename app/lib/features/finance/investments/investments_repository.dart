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

  /// Every day with a price, or whose price was deleted, of the investment
  /// [id], the most recent first.
  Future<List<PriceDay>> readPriceHistory(String id);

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
  /// when it was typed. A new one can come with the line of its movement,
  /// or with [linkDismissed] when the movements proposed were refused, and
  /// with the payment of a savings plan it is.
  Future<OpResult> saveOperation(
    InvestmentOperation operation, {
    required bool isNew,
    MicroNumber? price,
    bool linkDismissed = false,
  });

  /// The movements that can be the one of an operation of [kind], the
  /// nearest to [date] first.
  Future<List<MovementCandidate>> lineCandidates({
    required OperationKind kind,
    required int amountCents,
    required DateTime date,
  });

  Future<OpResult> linkOperation({
    required String id,
    required int version,
    required String lineId,
  });

  /// "Scollega", and "No" to the movements proposed. An operation the
  /// server had linked is deleted, and its movement is to classify again.
  Future<OpResult> unlinkOperation({required String id, required int version});

  /// [plan], new or at its version. When payments were already made and the
  /// schedule changes, the plan is closed and [successorId] takes its place.
  Future<OpResult> savePlan(
    InvestmentPlan plan, {
    required bool isNew,
    String? successorId,
  });

  Future<OpResult> deletePlan({required String id, required int version});

  /// "Salta", or its "Annulla".
  Future<OpResult> skipPayment({
    required String planId,
    required DateTime dueDate,
    required bool skipped,
  });

  Future<OpResult> deleteOperation({required String id, required int version});

  /// All the [prices] or none.
  Future<OpResult> savePrices(List<PriceEntry> prices);

  /// Turns on the automatic price of the investment [id], or reads it again
  /// now: the server finds the fund from its ISIN and saves its last price.
  Future<OpResult> startAutoPrice(String id);

  /// Turns it off: the prices already saved stay.
  Future<OpResult> stopAutoPrice(String id);

  /// "Conferma" ([accepted]) or "Scarta" of the price of [date] that waits.
  Future<OpResult> resolveAutoPrice({
    required String id,
    required DateTime date,
    required bool accepted,
  });
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
InvestmentsRepository investmentsRepository(Ref ref) => throw StateError(
  'investmentsRepositoryProvider must be overridden at startup',
);
