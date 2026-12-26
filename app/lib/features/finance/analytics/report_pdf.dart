import 'dart:typed_data';

import 'package:homemade/core/money/money.dart';
import 'package:homemade/features/finance/analytics/analysis_repository.dart';
import 'package:homemade/features/finance/analytics/analysis_texts.dart';
import 'package:homemade/features/finance/analytics/reports_repository.dart';
import 'package:homemade/features/finance/analytics/reports_texts.dart';
import 'package:homemade/features/household/household_dates.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// The PDFs to print of G2.3 (`docs/spec/analisi.md`): black on white, on
/// A4 sheets, in the font of the app.
class ReportPdf {
  /// [font] holds the bytes of the font of the app; [today] is the day
  /// written at the bottom.
  new({required ByteData font, required this.overview, required this.today})
    : _font = pw.Font.ttf(font),
      _glyphs = TtfParser(font).charToGlyphIndexMap;

  final pw.Font _font;

  /// The characters of the font: the others, as the emoji of a name, would
  /// be boxes on paper.
  final Map<int, int> _glyphs;
  final AnalysisOverview overview;
  final DateTime today;

  static const PdfColor _line = PdfColors.grey400;
  static const PdfColor _faint = PdfColors.grey700;

  /// "Riepilogo dell'anno": what was spent and earned in [year], and the
  /// spending by category.
  Future<Uint8List> year(int year, AnalysisNumbers numbers) {
    final personal = numbers.personal;
    final income = numbers.income;
    final alone = overview.alone;
    final whole = numbers.whole.categories;
    final own = {
      for (final category in numbers.own.categories)
        category.id: category.cents,
    };
    return _document("Riepilogo dell'anno $year", _daysOf(year), [
      _numbers([
        ('Le tue spese', personal.cents),
        ('Le tue entrate', income.ownCents),
        if (numbers.leftCents case final left?) ('Ti resta', left),
      ]),
      _title('Le tue spese per categoria'),
      _table(
        const ['Categoria', 'Importo', 'Sul totale'],
        [
          for (final category in personal.categories)
            [
              categoryName(category),
              _money(category.cents),
              percentText(category.cents, _positive(personal.categories)),
            ],
        ],
        total: ['Totale', _money(personal.cents), ''],
      ),
      if (!alone && whole.isNotEmpty) ...[
        _title('Spese condivise per categoria'),
        _table(
          const ['Categoria', 'Importo intero', 'La tua parte'],
          [
            for (final category in whole)
              [
                categoryName(category),
                _money(category.cents),
                _money(own[category.id] ?? 0),
              ],
          ],
          total: [
            'Totale',
            _money(numbers.whole.cents),
            _money(numbers.own.cents),
          ],
        ),
        if (overview.activeMembers > 2) _note(involvedNote),
      ],
    ]);
  }

  /// "Spese per il 730" of [year]: the total of each payer, by category.
  Future<Uint8List> deductions(int year, List<Deduction> rows) =>
      _document('$deductionsTitle · $year', _daysOf(year), [
        for (final payer in deductionsByPayer(rows)) ...[
          _title('Pagate da ${_nameOf(payer.memberId)}'),
          if (payer.memberId != overview.memberId) _note(onlySharedNote),
          _table(
            const ['Categoria', 'Spese', 'Importo'],
            [
              for (final row in payer.rows)
                [deductionLabel(row), '${row.expenses}', _money(row.cents)],
            ],
            total: ['Totale', '', _money(payer.cents)],
          ),
        ],
        pw.SizedBox(height: 12),
        _note(deductionsNote),
      ]);

  /// The real name, for the own member too: on paper "te" says nothing.
  String _nameOf(String memberId) {
    for (final member in overview.members) {
      if (member.id == memberId) {
        return member.name ?? incomeMemberName(overview, memberId);
      }
    }
    return incomeMemberName(overview, memberId);
  }

  /// "Dal 1° gennaio al 18 settembre 2027": the days of [year] with
  /// movements, from the start date to today.
  String _daysOf(int year) {
    final start = overview.startDate.year == year
        ? overview.startDate
        : DateTime(year);
    final end = today.year == year ? today : DateTime(year, 12, 31);
    return reportDays(start, end);
  }

  Future<Uint8List> _document(
    String title,
    String subtitle,
    List<pw.Widget> content,
  ) {
    final document =
        pw.Document(
          title: title,
          creator: 'Home-made',
          theme: pw.ThemeData.withFont(base: _font, bold: _font),
        )..addPage(
          pw.MultiPage(
            pageFormat: PdfPageFormat.a4,
            margin: const pw.EdgeInsets.all(48),
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            footer: (context) => pw.Padding(
              padding: const pw.EdgeInsets.only(top: 16),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  _note(
                    'Home-made · Creato il ${formatItalianDate(today)} · '
                    'Solo ciò che vede ${_nameOf(overview.memberId)}',
                  ),
                  _note('${context.pageNumber} di ${context.pagesCount}'),
                ],
              ),
            ),
            build: (_) => [
              pw.Text(title, style: const pw.TextStyle(fontSize: 24)),
              pw.SizedBox(height: 4),
              _note(subtitle),
              ...content,
            ],
          ),
        );
    return document.save();
  }

  /// [text] with the characters of the font only.
  String _known(String text) => String.fromCharCodes([
    for (final rune in text.runes)
      if (_glyphs.containsKey(rune)) rune,
  ]).trim();

  pw.Widget _title(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 24, bottom: 4),
    child: pw.Text(_known(text), style: const pw.TextStyle(fontSize: 15)),
  );

  pw.Widget _note(String text) => pw.Text(
    _known(text),
    style: const pw.TextStyle(fontSize: 9, color: _faint),
  );

  pw.Widget _numbers(List<(String, int)> numbers) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 20),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        for (final (label, cents) in numbers)
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _note(label),
                pw.SizedBox(height: 2),
                pw.Text(_money(cents), style: const pw.TextStyle(fontSize: 17)),
              ],
            ),
          ),
      ],
    ),
  );

  /// A table with a name on the left and numbers on the right; its head
  /// comes back on every sheet.
  pw.Widget _table(
    List<String> head,
    List<List<String>> rows, {
    required List<String> total,
  }) {
    pw.TableRow row(
      List<String> cells, {
      PdfColor? color,
      double size = 11,
      bool repeat = false,
      double border = 0.5,
    }) => pw.TableRow(
      repeat: repeat,
      decoration: pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: _line, width: border),
        ),
      ),
      children: [
        for (final (index, cell) in cells.indexed)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 5),
            child: pw.Text(
              _known(cell),
              textAlign: index == 0 ? pw.TextAlign.left : pw.TextAlign.right,
              style: pw.TextStyle(fontSize: size, color: color),
            ),
          ),
      ],
    );

    return pw.Table(
      columnWidths: const {
        0: pw.FlexColumnWidth(3),
        1: pw.FlexColumnWidth(2),
        2: pw.FlexColumnWidth(2),
      },
      children: [
        row(head, color: _faint, size: 9, repeat: true, border: 1),
        for (final cells in rows) row(cells),
        row(total, size: 12, border: 1),
      ],
    );
  }

  static String _money(int cents) => Money(cents).format();

  static int _positive(List<AnalysisCategory> categories) => categories.fold(
    0,
    (sum, category) => category.cents > 0 ? sum + category.cents : sum,
  );
}
