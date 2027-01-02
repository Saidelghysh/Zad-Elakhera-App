import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:zad_elakhera/main.dart';
import 'package:zad_elakhera/khatma.dart';
import 'dart:convert';
import 'package:zad_elakhera/hero_data.dart';
import 'package:zad_elakhera/logo_data.dart';
import 'package:zad_elakhera/opening_pages_data.dart';
import 'package:zad_elakhera/prayer_mosque_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('hijri conversion inside and outside the Umm al-Qura table', () {
    // Verified table date: 19 Dec 2026 = 10 Rajab 1448.
    expect(hijriFromGregorian(DateTime(2026, 12, 19)), (1448, 7, 10));
    // Outside the table it must fall back, never throw RangeError.
    expect(hijriFromGregorian(DateTime(2010, 6, 15)).$1, 1431);
    expect(hijriFromGregorian(DateTime(2050, 1, 1)).$1, 1472);
  });

  test('version comparison includes build number', () {
    expect(zadIsNewerVersion('v2.3.61', '2.3.60+93'), isTrue);
    expect(zadIsNewerVersion('v2.3.61+94', '2.3.61+93'), isTrue);
    expect(zadIsNewerVersion('v2.3.61', '2.3.61+94'), isFalse);
    expect(zadIsNewerVersion('v2.3.60', '2.3.61+94'), isFalse);
  });

  test('safe version file name', () {
    expect(zadSafeVersionForFile('v2.3.61-rc1'), '2.3.61');
    expect(zadSafeVersionForFile('v2.3.61+94'), '2.3.61');
  });


  test('embedded images keep expected formats and stay light', () {
    bool isWebp(List<int> b) =>
        String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
        String.fromCharCodes(b.sublist(8, 12)) == 'WEBP';
    // Logo: lossless WebP (pixel-identical to the former PNG), hero/prayer
    // already WebP; opening Madani pages stay untouched JPEG.
    expect(isWebp(base64Decode(zadLogoWebpBase64)), isTrue);
    expect(base64Decode(zadLogoWebpBase64).length, lessThan(50000));
    expect(isWebp(base64Decode(umayyadSunsetWebpBase64)), isTrue);
    expect(isWebp(base64Decode(prayerMosqueWebpBase64)), isTrue);
    for (final page in [openingPage1Base64, openingPage2Base64]) {
      final bytes = base64Decode(page);
      expect(bytes.sublist(0, 2), [0xFF, 0xD8]); // JPEG SOI, never recompressed
    }
  });

  testWidgets('home screen presents the app dedication and main sections', (tester) async {
    // Idle player: never loaded, so no platform audio is touched in tests.
    final player = AudioPlayer();
    addTearDown(player.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HomeScreen(
            go: (_) {},
            player: player,
            isRadioCurrent: false,
            radioError: false,
            onRadioToggle: () async {},
            openLibrarySection: (_) {},
          ),
        ),
      ),
    );
    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('على روح الحاج عبدالحميد إبراهيم الغايش'), findsOneWidget);
    // The radio card sits below the tall hero in the CustomScrollView, so it
    // is not built until scrolled into view in the test viewport.
    await tester.scrollUntilVisible(
      find.text('إذاعة القرآن'),
      200,
    );
    expect(find.text('إذاعة القرآن'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('أقسام التطبيق'), 200);
    expect(find.text('أقسام التطبيق'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('تلاوات نادرة'), 200);
    expect(find.text('تلاوات نادرة'), findsOneWidget);
  });

  testWidgets('settings screen lists requested sections', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      MaterialApp(home: Directionality(textDirection: TextDirection.rtl,
        child: ZadSettingsScreen(onUpdate: () {}, onShare: () {}, onAbout: () {}))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('طريقة الحساب'), findsOneWidget);
    expect(find.text('الأصوات والتنبيهات'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('قائمة الفجر'), 200);
    expect(find.text('قائمة الفجر'), findsOneWidget);
  });

  testWidgets('Quran screen search finds a reciter by name', (tester) async {
    // Said 2027-01-02: «البحث مش شغال» — the search only filtered the
    // seven section titles, so a reciter name matched nothing.
    SharedPreferences.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '/tmp',
    );
    await tester.pumpWidget(
      MaterialApp(home: Directionality(textDirection: TextDirection.rtl,
        child: Scaffold(body: AudioScreen(onPlay: (u, t, {album = '', isRadio = false}) async {})))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('القرآن الكريم'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'المنشاوي');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('محمد صديق المنشاوي'), findsWidgets);
    expect(find.text('لا توجد نتائج مطابقة'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'شبيب');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('محمد شبيب'), findsWidgets);
  });
  testWidgets('surah chip searches surahs inside the Quran page', (tester) async {
    // Said 2027-01-02: tapping «السور» left the page instead of searching
    // by surah in place.
    SharedPreferences.setMockInitialValues({});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => '/tmp',
    );
    await tester.pumpWidget(
      MaterialApp(home: Directionality(textDirection: TextDirection.rtl,
        child: Scaffold(body: AudioScreen(onPlay: (u, t, {album = '', isRadio = false}) async {})))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('السور'));
    await tester.pump(const Duration(milliseconds: 300));
    // Still on the Quran page, now listing surahs.
    expect(find.text('القرآن الكريم'), findsOneWidget);
    expect(find.text('سورة الفاتحة'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'الرحمن');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('سورة الرحمن'), findsOneWidget);
    expect(find.text('سورة الفاتحة'), findsNothing);
    await tester.tap(find.text('سورة الرحمن'));
    await tester.pump(const Duration(milliseconds: 300));
    // Picked surah detail stays in the same page.
    expect(find.text('القرآن الكريم'), findsOneWidget);
    expect(find.textContaining('خواطر الشيخ الشعراوي — سورة الرحمن'), findsOneWidget);
  });

  testWidgets('Khatma screen matches approved design elements', (tester) async {
    SharedPreferences.setMockInitialValues({'last_mushaf_page': 42, 'khatma_daily_goal': 5});
    await tester.pumpWidget(MaterialApp(home: Directionality(
      textDirection: TextDirection.rtl,
      child: KhatmaScreen(onContinue: () {}, surahLabel: (pg) => 'سورة البقرة • الآية 255'))));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('خَتْمَة'), findsOneWidget);
    expect(find.text('تقدم الختمة'), findsOneWidget);
    expect(find.text('القراءة الحالية'), findsOneWidget);
    expect(find.text('متابعة القراءة'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -700));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('تقدم الأجزاء'), findsOneWidget);
    expect(find.textContaining('خَيْرُكُمْ'), findsOneWidget);
    expect(find.textContaining('أحمد'), findsNothing);
  });

}

// CI re-trigger after repository made public.

// CI re-trigger for 2.3.12 logo build.