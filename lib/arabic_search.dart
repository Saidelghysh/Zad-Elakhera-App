// Arabic-insensitive search normalisation for the audio library.
//
// Elderly users often type a title without hamzas or diacritics
// («الاسراء» for «الإسراء», «مريم» with or without tashkeel), so both
// the query and the catalogue text are folded to one plain form before
// comparing. Pure Dart, no dependencies, unit-tested in
// test/arabic_search_test.dart.

/// Folds [input] to a search form:
/// - strips diacritics (tashkeel), superscript marks and tatweel (ـ)
/// - إ أ آ ٱ → ا, ة → ه, ى → ي, ؤ → و, ئ → ي, standalone ء removed
/// - Arabic-Indic digits (٠١٢٣٤٥٦٧٨٩ / ۰۱۲۳۴۵۶۷۸۹) → 0-9
/// - Latin letters lower-cased, runs of whitespace collapsed
String normalizeArabicSearch(String input) {
  final out = StringBuffer();
  for (final rune in input.runes) {
    // Diacritics and marks: fathatan..sukun (064B-065F), superscript
    // alef (0670), Qur'anic annotation marks (06D6-06ED), tatweel (0640).
    if ((rune >= 0x064B && rune <= 0x065F) ||
        rune == 0x0670 ||
        (rune >= 0x06D6 && rune <= 0x06ED) ||
        rune == 0x0640) {
      continue;
    }
    switch (rune) {
      case 0x0625: // إ
      case 0x0623: // أ
      case 0x0622: // آ
      case 0x0671: // ٱ
        out.writeCharCode(0x0627); // ا
      case 0x0629: // ة
        out.writeCharCode(0x0647); // ه
      case 0x0649: // ى
      case 0x0626: // ئ
        out.writeCharCode(0x064A); // ي
      case 0x0624: // ؤ
        out.writeCharCode(0x0648); // و
      case 0x0621: // ء standalone hamza: «القراء» found by «القرا»/«القراء»
        break;
      default:
        if (rune >= 0x0660 && rune <= 0x0669) {
          out.writeCharCode(0x30 + rune - 0x0660);
        } else if (rune >= 0x06F0 && rune <= 0x06F9) {
          out.writeCharCode(0x30 + rune - 0x06F0);
        } else {
          out.writeCharCode(rune);
        }
    }
  }
  return out
      .toString()
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

/// True when every word of [query] appears in [haystack], ignoring
/// hamzas, diacritics, ة/ه and ي/ى differences. Empty query matches all.
bool arabicSearchMatches(String haystack, String query) {
  final q = normalizeArabicSearch(query);
  if (q.isEmpty) return true;
  final h = normalizeArabicSearch(haystack);
  for (final word in q.split(' ')) {
    if (word.isNotEmpty && !h.contains(word)) return false;
  }
  return true;
}
