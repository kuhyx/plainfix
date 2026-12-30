import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/app/settings_screen.dart';

import 'screens.dart';
import 'support.dart';

void main() {
  testWidgets('links a PC and lets it go again', (t) async {
    final app = controller(pc: FakePc());
    await show(t, SettingsScreen(app: app));
    expect(find.text('Unlink'), findsNothing);
    await type(t, 'Address', 'pc');
    await type(t, 'Code', 'code');
    await tap(t, 'Link');
    expect(find.text('Linked'), findsOne);
    expect(app.host!.url, Uri.parse('http://pc:8790'));
    await tap(t, 'Unlink');
    expect(app.host, isNull);
    expect(find.text('Unlink'), findsNothing);
  });

  testWidgets('asks for the address and the code', (t) async {
    await show(t, SettingsScreen(app: controller()));
    await tap(t, 'Link');
    expect(find.text('Incomplete'), findsOne);
  });

  testWidgets('tells why the PC cannot be linked', (t) async {
    final app = controller(pc: FakePc());
    await show(t, SettingsScreen(app: app));
    await type(t, 'Address', 'pc');
    await type(t, 'Code', 'wrong');
    await tap(t, 'Link');
    expect(find.text('Unauthorized'), findsOne);
    expect(app.host, isNull);
  });
}
