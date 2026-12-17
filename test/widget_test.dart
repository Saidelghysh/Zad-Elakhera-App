import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zad_elakhera/main.dart';

void main() {
  testWidgets('home screen presents the app dedication and main sections', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: HomeScreen(go: (_) {}, onRadio: () async {}, openLibrarySection: (_) {})),
      ),
    );
    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('الحاج عبدالحميد إبراهيم الغايش'), findsOneWidget);
    expect(find.text('أبواب الخير'), findsOneWidget);
    expect(find.text('المصحف الشريف'), findsOneWidget);
  });
}

// CI re-trigger after repository made public.

// CI re-trigger for 2.3.12 logo build.
