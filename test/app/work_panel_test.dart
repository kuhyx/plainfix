import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/repair_screen.dart';
import 'package:plainfix/app/work_panel.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/work.dart';
import 'package:plainfix/host/work_log.dart';

import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

void main() {
  test('seconds read like a clock', () {
    expect([0, 9, 75, 600].map(clock), ['0:00', '0:09', '1:15', '10:00']);
  });

  testWidgets('shows live what Claude does and thinks', (t) async {
    final pc = FakePc();
    pc.repairs['repair-1'] = aRepair(status: Status.thinking, noGuide: true);
    final log = pc.work['repair-1'] = WorkLog(() => t0)
      ..by = 'Claude Opus 5.6, high effort';
    for (final kind in StepKind.values) {
      log.put(kind, 'Step ${kind.name}');
    }
    final app = controller(pc: pc);
    await app.connect(FakePc.address);
    await show(t, RepairScreen(app: app, repairId: 'repair-1'));
    await t.pump();
    await t.pump();
    expect(find.text('Claude Opus 5.6, high effort · 0:00'), findsOne);
    // The newest step: at the top, and at the foot of the list.
    expect(find.text('Step write'), findsNWidgets(2));

    Future<void> more(String text) async {
      log.put(StepKind.think, 'Thinks', text: text);
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      await t.pump();
    }

    ScrollPosition list() => t
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(WorkPanel),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    await more('The pin is bent. ' * 60);
    expect(list().pixels, list().maxScrollExtent);
    expect(list().pixels, greaterThan(0));

    // A user who reads further up is left there.
    list().jumpTo(0);
    await more('It must be the port. ' * 60);
    expect(list().pixels, 0);

    await t.tap(find.byTooltip('Show less'));
    await t.pump();
    expect(find.text('Step look'), findsNothing);
    expect(find.text('Thinks'), findsOne);
    await t.tap(find.byTooltip('Show all Claude does'));
    await t.pump();
    expect(find.text('Step look'), findsOne);

    // The end of the turn brings its reply at once.
    pc.work.clear();
    pc.repairs['repair-1'] = aRepair();
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    await t.pump();
    expect(find.byType(WorkPanel), findsNothing);
    expect(find.text('What is wrong'), findsOne);
    await unlink(t, app);
  });
}
