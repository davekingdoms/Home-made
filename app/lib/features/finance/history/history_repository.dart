import 'package:homemade/features/finance/history/history_model.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'history_repository.g.dart';

/// The lines of the trend charts on Supabase (`docs/spec/schema.md`,
/// "Grafici di andamento"). Every method throws when they cannot be read.
abstract interface class HistoryRepository {
  /// The three totals of H1, only those there are.
  Future<Map<HistoryKind, HistoryLine>> readTotals(DateTime today);

  /// The line of an account, an investment or a piggy bank; null without
  /// data.
  Future<HistoryLine?> read(HistoryKind kind, String id, DateTime today);
}

/// The repository of the app. `main` overrides it; tests use a fake.
@Riverpod(keepAlive: true)
HistoryRepository historyRepository(Ref ref) =>
    throw StateError('historyRepositoryProvider must be overridden at startup');
