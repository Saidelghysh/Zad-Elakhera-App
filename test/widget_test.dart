import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zad_elakhera/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('home panel renders the branded Quran entry point', (tester) async {
    await tester.view.setPhysicalSize(const Size(1080, 2400));
    await tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(MaterialApp(home: HomePanel(onOpen: (_) {})));
    await tester.pumpAndSettle();
    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('أكمل وِردك'), findsOneWidget);
    expect(find.text('مصحف المدينة • ٦٠٤ صفحات'), findsOneWidget);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });
}
