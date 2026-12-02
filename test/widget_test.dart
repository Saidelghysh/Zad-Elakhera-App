import 'package:flutter_test/flutter_test.dart';
import 'package:zad_elakhera/main.dart';

void main() {
  testWidgets('home screen shows app identity and dedication', (tester) async {
    await tester.pumpWidget(const ZadElakheraApp());

    expect(find.text('زَادُ الآخِرَة'), findsOneWidget);
    expect(find.text('الحاج عبدالحميد إبراهيم الغايش'), findsOneWidget);
    expect(find.text('أبواب الخير'), findsOneWidget);
  });
}
