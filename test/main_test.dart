import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/main.dart' as app;

void main() {
  testWidgets('the app starts and asks what broke', (tester) async {
    app.main();
    await tester.pump();
    expect(find.text('What broke?'), findsOneWidget);
  });
}
