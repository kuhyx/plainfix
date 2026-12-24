import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/app/guide_view.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/repair.dart';

import '../guides.dart';
import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

void main() {
  late AppController app;
  late int needsOpened;

  /// Shows the guide of [repair], fresh each time the app changes.
  Future<void> open(WidgetTester t, Repair repair) async {
    app = controller();
    needsOpened = 0;
    await app.addLocal(repair);
    await show(
      t,
      ListenableBuilder(
        listenable: app,
        builder: (_, _) => GuideView(
          app: app,
          repair: app.repair(repair.id)!,
          onNeeds: () => needsOpened++,
        ),
      ),
    );
  }

  Future<void> openRead(WidgetTester t, Repair repair) async {
    await open(t, repair);
    await app.dangersRead(repair);
    await t.pumpAndSettle();
  }

  testWidgets('makes the user read the dangers, then starts', (t) async {
    final links = FakeLauncher();
    await open(t, aRepair());
    expect(find.text('This is likely, but not sure.'), findsOne);
    expect(find.text(dangerWarnings[Danger.battery]!), findsOne);
    expect(find.text('Go to step 1'), findsNothing);
    await tap(t, 'Service guide');
    expect(links.opened, ['https://example.com/guide']);
    await tap(t, 'I have read this');
    await tap(t, 'Go to step 1');
    expect(find.text('Step 1 of 2'), findsOne);
    expect(find.text('You turn the screw.'), findsOne);
    expect(find.text('You see the screw move.'), findsOne);
  });

  testWidgets('names what to get before the first step', (t) async {
    const start = 'Get these first';
    await open(t, aRepair());
    expect(find.text(start), findsNothing, reason: 'the dangers come first');
    await tap(t, 'I have read this');
    expect(find.text(start), findsOne);
    expect(find.text('new port'), findsOne);
    await tap(t, 'Tick what you have, buy the rest');
    expect(needsOpened, 1);
    await app.addLocal(aRepair(have: {'new port'}));
    await t.pumpAndSettle();
    expect(find.text(start), findsNothing);
  });

  testWidgets('goes on by itself with each tick, to the end', (t) async {
    await openRead(t, aRepair());
    await tap(t, 'Go to step 1');
    await tap(t, 'Done');
    expect(find.text('You do not bend it.'), findsOne);
    await tap(t, 'Done');
    expect(find.text('All steps are done.'), findsOne);
    expect(app.repair('repair-1')!.isDone, isTrue);
    await tap(t, 'Back to the steps');
    await tap(t, 'All steps');
    await tap(t, '2. You lift the battery.');
    expect(find.text('Step 2 of 2'), findsOne);
    await tap(t, 'Not done yet');
    expect(app.repair('repair-1')!.ticks, {0});
    await tap(t, 'Back');
    expect(find.text('Step 1 of 2'), findsOne);
    await tap(t, 'Next');
    await tap(t, 'Next');
    expect(find.text('Steps not done yet: 1'), findsOne);
  });

  testWidgets('opens where the user left off', (t) async {
    await openRead(t, aRepair(ticks: {0}));
    expect(find.text('Step 2 of 2'), findsOne);
  });

  testWidgets('opens at the end when all is done', (t) async {
    await openRead(t, aRepair(ticks: {0, 1}));
    expect(find.text('All steps are done.'), findsOne);
  });

  testWidgets('closing the list of steps stays on the step', (t) async {
    await openRead(t, aRepair(ticks: {0}));
    await tap(t, 'All steps');
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.text('Step 2 of 2'), findsOne);
  });

  testWidgets('sends a message about the step, and shows the answer', (
    t,
  ) async {
    await openRead(t, aRepair(ticks: {0}));
    await tap(t, 'Show Claude, or ask');
    await type(t, 'What do you see?', 'It is stuck.');
    await tap(t, 'Send');
    final said = app.repair('repair-1')!.messages.last;
    expect((said.text, said.step), ('It is stuck.', 1));

    await app.addLocal(
      aRepair(
        ticks: {0},
        messages: [
          said,
          Message(
            id: 'c',
            fromUser: false,
            at: t0,
            text: 'Pull it up.',
            step: 1,
          ),
        ],
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Claude: Pull it up.'), findsOne);
  });

  testWidgets('tells how sure it is, and that words may be hard', (t) async {
    Guide guide(Sureness sureness) => Guide(
      title: 'Port',
      cause: 'It is bent.',
      sureness: sureness,
      steps: goodGuide().steps,
      sources: const [Source('A book', 'page 5')],
      brokenRules: const ['too long'],
    );
    await open(t, aRepair(guide: guide(Sureness.sure)));
    expect(find.text('Claude is sure of this.'), findsOne);
    expect(find.text('Some words in this guide may be hard.'), findsOne);
    expect(find.text('page 5'), findsOne);
    expect(
      t.widget<ListTile>(find.widgetWithText(ListTile, 'A book')).onTap,
      isNull,
    );
    await app.addLocal(aRepair(guide: guide(Sureness.guess)));
    await t.pumpAndSettle();
    expect(find.text('This is a guess. It may be wrong.'), findsOne);
  });
}
