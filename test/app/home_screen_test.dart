import 'package:flutter_test/flutter_test.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/app.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/app/home_screen.dart';
import 'package:plainfix/app/new_repair_screen.dart';
import 'package:plainfix/app/repair_screen.dart';
import 'package:plainfix/app/settings_screen.dart';
import 'package:plainfix/core/repair.dart';

import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

void main() {
  test('says in one line where a repair stands', () {
    String line(Repair r, {bool byHand = false}) =>
        statusLine(r, byHand: byHand, stage: 'Reads ifixit.com');
    final thinking = aRepair(status: Status.thinking);
    expect(line(thinking), 'Reads ifixit.com');
    expect(line(thinking, byHand: true), 'Copy');
    expect(line(aRepair(status: Status.asking)), 'Question');
    expect(line(aRepair(ticks: {0})), '1/2');
    expect(line(aRepair(ticks: {0, 1})), 'Done');
    expect(line(aRepair(status: Status.stopped)), 'Unsafe');
    expect(line(aRepair(status: Status.failed)), 'Failed');
  });

  testWidgets('starts a repair from all the user knows', (t) async {
    FakePicker();
    final app = controller();
    await t.pumpWidget(PlainfixApp(app: app));
    await tap(t, 'Repair');
    await type(t, 'Problem', ' The port is dead. ');
    await type(t, 'Item', 'HP 840');
    await type(t, 'Serial', 'S1');
    await type(t, 'Notes', 'Poland');
    await tap(t, 'Photo');
    await tap(t, 'Start');

    expect(find.byType(RepairScreen), findsOne);
    final made = app.repairs.single;
    expect(made.status, Status.thinking);
    expect(
      (made.device.name, made.device.serial, made.device.more),
      ('HP 840', 'S1', 'Poland'),
    );
    expect(made.messages.single.text, 'The port is dead.');
    expect(made.messages.single.media, hasLength(1));
  });

  testWidgets('needs at least a word or a file', (t) async {
    await show(t, NewRepairScreen(app: controller()));
    await tap(t, 'Start');
    expect(find.text('Say what is wrong, or add a photo or video.'), findsOne);
  });

  testWidgets('leaving the form starts nothing', (t) async {
    final app = controller();
    await show(t, HomeScreen(app: app));
    await tap(t, 'Repair');
    expect(find.byType(NewRepairScreen), findsOne);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(app.repairs, isEmpty);
    expect(find.text('Repair'), findsOne);
  });

  testWidgets('opens a sample guide', (t) async {
    final app = controller();
    await show(t, HomeScreen(app: app));
    await tap(t, 'Sample');
    expect(find.byType(RepairScreen), findsOne);
    expect(find.text('The hinge pins have no oil.'), findsOne);
    expect(find.text('Loud door'), findsOne);
  });

  testWidgets('lists each repair with its state, and opens it', (t) async {
    final app = controller();
    for (final s in Status.values) {
      await app.addLocal(
        aRepair(
          id: s.name,
          status: s,
          device: Device(name: s.name),
        ),
      );
    }
    await app.addLocal(aRepair(id: 'done', ticks: {0, 1}));
    await show(t, HomeScreen(app: app));
    for (final icon in [
      Icons.hourglass_top,
      Icons.help_outline,
      Icons.build_outlined,
      Icons.check_circle_outline,
      Icons.block,
      Icons.error_outline,
    ]) {
      expect(find.byIcon(icon), findsOne);
    }
    await tap(t, 'Done');
    expect(find.byType(RepairScreen), findsOne);
  });

  testWidgets('offers to link a PC', (t) async {
    await show(t, HomeScreen(app: controller()));
    await tap(t, 'Link');
    expect(find.byType(SettingsScreen), findsOne);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await tap(t, Icons.computer);
    expect(find.byType(SettingsScreen), findsOne);
  });

  testWidgets('does not speak of a PC where none can be linked', (t) async {
    await show(t, HomeScreen(app: controller(), canLink: false));
    expect(find.text('Link'), findsNothing);
    expect(find.byIcon(Icons.computer), findsNothing);
  });

  testWidgets('a full list ends with the credit where no PC can be linked', (
    t,
  ) async {
    final app = controller();
    await app.addLocal(aRepair(id: 'one'));
    await show(t, HomeScreen(app: app, canLink: false));
    final credit = find.descendant(
      of: find.byType(ListView),
      matching: find.byType(KuhyCredit),
    );
    expect(credit, findsOne);
    expect(
      t.getTopLeft(credit).dy,
      greaterThan(t.getBottomLeft(find.byType(ListTile)).dy - 1),
    );
  });

  testWidgets('tells when the PC is gone, and tries again', (t) async {
    final pc = FakePc();
    final AppController app = controller(pc: pc);
    await app.connect(FakePc.address);
    pc.down = true;
    await app.sync();
    await show(t, HomeScreen(app: app));
    expect(find.text(app.trouble), findsOne);
    pc.down = false;
    await tap(t, 'Retry');
    expect(find.text('Retry'), findsNothing);
    await unlink(t, app);
  });
}
