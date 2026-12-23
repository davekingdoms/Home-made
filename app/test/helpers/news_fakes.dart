import 'package:homemade/features/news/news.dart';
import 'package:material_symbols_icons/symbols.dart';

/// Invented news of two versions, the newest first.
const testNews = [
  NewsEntry(
    number: 3,
    version: '2.1.0',
    icon: Symbols.kitchen_rounded,
    title: 'Novità tre',
    text: 'Un testo inventato, lungo abbastanza da andare a capo sul telefono.',
  ),
  NewsEntry(
    number: 2,
    version: '2.1.0',
    icon: Symbols.lightbulb_rounded,
    title: 'Novità due',
    text: 'Un testo inventato.',
  ),
  NewsEntry(
    number: 1,
    version: '2.0.0',
    icon: Symbols.star_rounded,
    title: 'Novità uno',
    text: 'Un testo inventato.',
  ),
];
