import 'package:flutter_test/flutter_test.dart';
import 'package:zad_elakhera/main.dart';

void main() {
  testWidgets('home screen presents the memorial identity and key destinations', (tester) async {
    await tester.pumpWidget(const ZadElakheraApp());
    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('الحاج عبدالحميد إبراهيم الغايش'), findsOneWidget);
    expect(find.text('تصفّح أبواب الخير'), findsOneWidget);
    expect(find.text('المصحف الشريف'), findsOneWidget);
  });
}
