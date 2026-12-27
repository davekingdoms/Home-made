import 'package:homemade/core/links/file_sharer.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';

import 'analysis_fakes.dart';

TagSpending _tag(
  String name,
  DateTime first,
  DateTime last,
  List<(String, int, int)> categories,
) => TagSpending(
  tagId: 'tag-${name.toLowerCase().replaceAll(' ', '-')}',
  name: name,
  firstDate: first,
  lastDate: last,
  cents: categories.fold(0, (sum, category) => sum + category.$2),
  ownCents: categories.fold(0, (sum, category) => sum + category.$3),
  categories: [
    for (final (name, cents, own) in categories)
      (
        id: 'cat-${name.toLowerCase().replaceAll(' ', '-')}',
        name: name,
        cents: cents,
        ownCents: own,
      ),
  ],
);

/// Seven invented tags, as in the board of G2: name, days, and categories
/// with the whole amount and the own part.
final List<TagSpending> reportTags = [
  _tag('Weekend al lago', DateTime(2027, 8, 12), DateTime(2027, 8, 15), const [
    ('Viaggi', 26800, 13400),
    ('Cibo', 16450, 8225),
    ('Tempo libero', 5350, 5350),
  ]),
  _tag('Bagno nuovo', DateTime(2027, 5, 3), DateTime(2027, 7, 20), const [
    ('Casa', 294000, 147000),
  ]),
  _tag('Compleanni', DateTime(2027, 2, 8), DateTime(2027, 9, 2), const [
    ('Regali e donazioni', 21500, 21500),
  ]),
  _tag('Corso di cucina', DateTime(2027, 3), DateTime(2027, 4, 30), const [
    ('Formazione', 18000, 18000),
  ]),
  _tag('Montagna', DateTime(2027, 2, 20), DateTime(2027, 2, 21), const [
    ('Viaggi', 14200, 7100),
  ]),
  _tag('Balcone', DateTime(2027, 4, 10), DateTime(2027, 4, 10), const [
    ('Casa', 8650, 4325),
  ]),
  _tag('Capodanno', DateTime(2026, 12, 30), DateTime(2027, 1, 2), const [
    ('Viaggi', 31000, 15500),
  ]),
];

/// The invented expenses for the 730 of the board of G2.
final List<Deduction> reportDeductions = [
  Deduction(
    paidByMemberId: analysisAnna.id,
    categoryId: 'cat-salute',
    category: 'Salute',
    parent: null,
    expenses: 4,
    cents: 18640,
  ),
  Deduction(
    paidByMemberId: analysisAnna.id,
    categoryId: 'cat-veterinario',
    category: 'Veterinario',
    parent: 'Animali',
    expenses: 1,
    cents: 6200,
  ),
  Deduction(
    paidByMemberId: analysisBruno.id,
    categoryId: 'cat-salute',
    category: 'Salute',
    parent: null,
    expenses: 2,
    cents: 6400,
  ),
];

/// The reports in memory. [error], while it is set, is thrown by every
/// read; [years] are the years of the 730 asked for.
class FakeReportsRepository implements ReportsRepository {
  new({List<TagSpending>? tags, Map<int, List<Deduction>>? deductions})
    : tags = tags ?? reportTags,
      deductions = deductions ?? {2027: reportDeductions};

  List<TagSpending> tags;
  Map<int, List<Deduction>> deductions;
  Exception? error;
  final List<int> years = [];

  @override
  Future<List<TagSpending>> readTags() async {
    if (error case final error?) throw error;
    return tags;
  }

  @override
  Future<List<Deduction>> readDeductions(int year) async {
    years.add(year);
    if (error case final error?) throw error;
    return deductions[year] ?? const [];
  }
}

/// Keeps the files in place of the share sheet of the system.
class FakeFileSharer implements FileSharer {
  new({this.works = true});

  bool works;
  final List<SharedFile> files = [];
  int cleared = 0;

  @override
  Future<bool> share(SharedFile file) async {
    if (works) files.add(file);
    return works;
  }

  @override
  Future<void> clear() async => cleared++;
}
