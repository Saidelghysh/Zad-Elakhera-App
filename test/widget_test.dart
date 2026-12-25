import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zad_elakhera/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home screen presents the app dedication and main sections', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomeScreen(go: (_) {}, onRadio: () async {}, openLibrarySection: (_) {})),
      ),
    );
    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('على روح الحاج عبدالحميد إبراهيم الغايش'), findsOneWidget);
    // The radio card sits below the tall hero in the CustomScrollView, so it
    // is not built until scrolled into view in the test viewport.
    await tester.scrollUntilVisible(
      find.text('إذاعة القرآن الكريم من القاهرة'),
      200,
    );
    expect(find.text('إذاعة القرآن الكريم من القاهرة'), findsOneWidget);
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
}

// CI re-trigger after repository made public.

// CI re-trigger for 2.3.12 logo build.
