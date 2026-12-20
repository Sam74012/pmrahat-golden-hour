import 'package:flutter_test/flutter_test.dart';
import 'package:pmrahat_app/main.dart';

void main() {
  testWidgets('PM-RAHAT app loads successfully', (WidgetTester tester) async {
    await tester.pumpWidget(const PmRahatApp());

    expect(find.text('PM-RAHAT Golden-Hour'), findsOneWidget);
    expect(find.text('Field Match'), findsOneWidget);
    expect(find.text('ER Console'), findsOneWidget);
    expect(find.text('eDAR & GRO'), findsOneWidget);
  });
}
