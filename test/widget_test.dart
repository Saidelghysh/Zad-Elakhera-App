import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zad_elakhera/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('home panel shows the app identity and memorial dedication', (tester) async {
    await tester.pumpWidget(MaterialApp(home: HomePanel(onOpen: (_) {})));
    await tester.pump();
    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('الحاج عبدالحميد إبراهيم الغايش'), findsOneWidget);
    expect(find.text('تصفّح أبواب الخير'), findsOneWidget);
  });
}
