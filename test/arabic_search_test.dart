import 'package:flutter_test/flutter_test.dart';
import 'package:zad_elakhera/arabic_search.dart';

void main() {
  group('normalizeArabicSearch', () {
    test('hamza forms fold to plain alef', () {
      expect(normalizeArabicSearch('الإسراء'), 'الاسرا');
      expect(normalizeArabicSearch('آل عمران'), 'ال عمران');
      expect(normalizeArabicSearch('أبو العينين'), 'ابو العينين');
    });

    test('diacritics and tatweel are stripped', () {
      expect(normalizeArabicSearch('سُورَةُ الْكَهْفِ'), 'سوره الكهف');
      expect(normalizeArabicSearch('المنشـــاوي'), 'المنشاوي');
    });

    test('ta marbuta and alef maksura fold', () {
      expect(normalizeArabicSearch('سورة مريم'), 'سوره مريم');
      expect(normalizeArabicSearch('موسى'), 'موسي');
      expect(normalizeArabicSearch('الغاشية'), 'الغاشيه');
    });

    test('hamza on waw/ya folds, standalone hamza drops', () {
      expect(normalizeArabicSearch('المؤمنون'), 'المومنون');
      expect(normalizeArabicSearch('القراء'), 'القرا');
    });

    test('arabic-indic digits and latin case fold', () {
      expect(normalizeArabicSearch('الكهف ١٠٧'), 'الكهف 107');
      expect(normalizeArabicSearch('MP3'), 'mp3');
    });
  });

  group('arabicSearchMatches', () {
    test('query without hamza/diacritics finds vocalised title', () {
      expect(arabicSearchMatches('سورة الإسراء 70-87 — الأموي', 'الاسراء'),
          isTrue);
      expect(arabicSearchMatches('سُورَةُ مَرْيَمَ', 'مريم'), isTrue);
    });

    test('ة/ه and ي/ى typed either way', () {
      expect(arabicSearchMatches('سورة الغاشية', 'الغاشيه'), isTrue);
      expect(arabicSearchMatches('سورة موسى', 'موسي'), isTrue);
      expect(arabicSearchMatches('الصلاة على النبي', 'الصلاه'), isTrue);
    });

    test('every query word must match, order free', () {
      expect(arabicSearchMatches('الكهف وقصار السور — الأموي 1952', 'قصار الكهف'),
          isTrue);
      expect(arabicSearchMatches('الكهف وقصار السور', 'الكهف يوسف'), isFalse);
    });

    test('empty query matches everything, non-match stays false', () {
      expect(arabicSearchMatches('أي عنوان', '  '), isTrue);
      expect(arabicSearchMatches('سورة يوسف', 'هود'), isFalse);
    });
  });
}
