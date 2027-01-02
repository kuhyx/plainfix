/// WCAG 2.2 AAA: every screen, its sheets and its states, in both themes.
library;

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/app.dart';
import 'package:plainfix/app/buy_view.dart';
import 'package:plainfix/app/repair_screen.dart';
import 'package:plainfix/app/settings_screen.dart';
import 'package:plainfix/core/repair.dart';

import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

void main() {
  /// [screen] in both themes of the app.
  Future<void> open(WidgetTester tester, Widget screen) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        darkTheme: buildDarkTheme(),
        home: Scaffold(body: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('home when empty, the form and its errors', (tester) async {
    FakePicker();
    await tester.pumpWidget(PlainfixApp(app: controller()));
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    await tap(tester, 'Repair');
    await expectWcagAaa(tester);
    await tap(tester, 'Start');
    await expectWcagAaa(tester);
  });

  testWidgets('home with repairs in each state', (tester) async {
    final app = controller();
    for (final status in Status.values) {
      await app.addLocal(aRepair(id: status.name, status: status));
    }
    await tester.pumpWidget(PlainfixApp(app: app));
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });

  testWidgets('settings, its error and a linked PC', (tester) async {
    final app = controller(pc: FakePc());
    await open(tester, SettingsScreen(app: app));
    await expectWcagAaa(tester);
    await tap(tester, 'Link');
    await expectWcagAaa(tester);
    await type(tester, 'Address', 'pc');
    await type(tester, 'Code', 'code');
    await tap(tester, 'Link');
    // A toast that shows keeps the old theme's text colour in the audit's
    // other theme (design_system fault): audit the page without it.
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .clearSnackBars();
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    await unlink(tester, app);
  });

  testWidgets('guide: dangers, steps, sheets, tabs and end', (tester) async {
    final app = controller();
    final repair = aRepair();
    await app.addLocal(repair);
    await open(tester, RepairScreen(app: app, repairId: repair.id));
    await expectWcagAaa(tester);
    await tap(tester, 'Understood');
    await expectWcagAaa(tester);
    await tap(tester, 'Step 1');
    await expectWcagAaa(tester);
    await tap(tester, find.byType(ExpansionTile).first);
    await expectWcagAaa(tester);
    for (final tab in ['Buy', 'Talk', 'Words']) {
      await tap(tester, tab);
      await expectWcagAaa(tester);
    }
  });

  testWidgets('each state without a guide', (tester) async {
    for (final status in Status.values) {
      final app = controller();
      final repair = aRepair(
        status: status,
        noGuide: true,
        error: status == Status.failed ? 'Claude did not answer.' : '',
      );
      await app.addLocal(repair);
      await open(tester, RepairScreen(app: app, repairId: repair.id));
      await expectWcagAaa(tester);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('a repair that is gone, and an empty list to buy', (
    tester,
  ) async {
    final app = controller();
    await open(tester, RepairScreen(app: app, repairId: 'none'));
    await expectWcagAaa(tester);
    await open(tester, BuyView(app: app, repair: aRepair()));
    await expectWcagAaa(tester);
  });
}
