import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/app/repair_screen.dart';
import 'package:plainfix/core/repair.dart';

import '../guides.dart';
import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

/// Taps [word] inside a longer text.
Future<void> _tapWord(WidgetTester t, String word) async {
  final spans = <TextSpan>[];
  for (final e in find.byType(RichText).evaluate()) {
    (e.widget as RichText).text.visitChildren((s) {
      if (s is TextSpan && s.text == word && s.recognizer != null) spans.add(s);
      return true;
    });
  }
  (spans.last.recognizer! as TapGestureRecognizer).onTap!();
  await t.pumpAndSettle();
}

void main() {
  late AppController app;
  setUp(() => app = controller());

  Future<void> open(WidgetTester t, Repair repair) async {
    await app.addLocal(repair);
    await show(t, RepairScreen(app: app, repairId: repair.id));
    await t.pumpAndSettle();
  }

  testWidgets('has a tab for each part of the guide', (t) async {
    await open(t, aRepair());
    expect(find.text('Fix the port'), findsOne);
    expect(find.text('What is wrong'), findsOne);
    await tap(t, 'Talk');
    expect(find.text('The port is dead.'), findsOne);
    await tap(t, 'Buy');
    expect(find.text('HP 837846-001'), findsOne);
    await tap(t, 'Words');
    expect(find.text('battery'), findsOne);
  });

  testWidgets('goes from the guide to the things to get', (t) async {
    await app.dangersRead(aRepair());
    await open(t, aRepair());
    await tap(t, 'Tick what you have, buy the rest');
    expect(find.text('Still to get: 1'), findsOne);
  });

  testWidgets('keeps half-written text while another tab shows', (t) async {
    await open(t, aRepair());
    await tap(t, 'Talk');
    await type(t, 'Write to Claude', 'half');
    await tap(t, 'Words');
    await tap(t, 'Talk');
    expect(find.text('half'), findsOne);
  });

  testWidgets('a tap on a hard word shows what it means', (t) async {
    await open(t, aRepair(guide: goodGuide(cause: 'The batteries are flat.')));
    await _tapWord(t, 'batteries');
    expect(find.text('battery'), findsOne);
    expect(find.text('It holds charge.'), findsOne);
  });

  testWidgets('says so when there are no hard words', (t) async {
    await open(t, aRepair(guide: goodGuide(glossary: const [])));
    await tap(t, 'Words');
    expect(find.text('No hard words'), findsOne);
  });

  testWidgets('shows only the talk while there is no guide', (t) async {
    await open(t, aRepair(status: Status.asking, noGuide: true));
    expect(find.byType(TabBar), findsNothing);
    expect(find.text('Write to Claude'), findsOne);
  });

  testWidgets('deletes only when the user is sure', (t) async {
    await open(t, aRepair());
    await tap(t, Icons.delete_outline);
    await tap(t, 'Cancel');
    expect(app.repair('repair-1'), isNotNull);
    await tap(t, Icons.delete_outline);
    await tap(t, 'Delete');
    expect(app.repair('repair-1'), isNull);
  });

  testWidgets('says so when the repair is gone', (t) async {
    await show(t, RepairScreen(app: app, repairId: 'none'));
    expect(find.text('This repair is gone'), findsOne);
  });

  testWidgets('says out loud not to fix it at home', (t) async {
    await open(
      t,
      aRepair(
        status: Status.stopped,
        noGuide: true,
        messages: [userSays('It leaks gas.')],
      ),
    );
    expect(find.text('Do not fix this at home. It leaks gas.'), findsOne);
  });

  testWidgets('tells what went wrong, and tries again', (t) async {
    await open(
      t,
      aRepair(status: Status.failed, noGuide: true, error: 'no net'),
    );
    expect(find.text('Something went wrong: no net'), findsOne);
    await tap(t, 'Try again');
    expect(app.repair('repair-1')!.status, Status.thinking);
  });

  testWidgets('tells what Claude does on the PC', (t) async {
    final pc = FakePc();
    pc.repairs['repair-1'] = aRepair(status: Status.thinking, noGuide: true);
    app = controller(pc: pc);
    await app.connect(FakePc.address);
    await show(t, RepairScreen(app: app, repairId: 'repair-1'));
    expect(find.textContaining('Asks your PC how far it is'), findsOne);
    pc.progress['repair-1'] = 'Reads ifixit.com';
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.text('Reads ifixit.com'), findsOne);

    // No word of work when nobody knows.
    pc.down = true;
    await t.pump(const Duration(seconds: 3));
    await t.pump();
    expect(find.text('Your PC does not answer.'), findsOne);
    expect(find.text('Reads ifixit.com'), findsNothing);
    pc.down = false;
    await t.tap(find.text('Try again'));
    await t.pump();
    await t.pump();
    expect(find.text('Reads ifixit.com'), findsOne);
    await unlink(t, app);
  });
}
