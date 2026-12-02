import 'package:flutter_test/flutter_test.dart';
import 'package:zad_elakhera/main.dart';

void main() {
  testWidgets('premium home presents the app dedication and main sections', (tester) async {
    await tester.pumpWidget(const ZadApp());
    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('الحاج عبدالحميد إبراهيم الغايش'), findsOneWidget);
    expect(find.text('أبواب الخير'), findsOneWidget);
    expect(find.text('المصحف الشريف'), findsOneWidget);
  });
}
