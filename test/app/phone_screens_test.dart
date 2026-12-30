import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/app/repair_screen.dart';
import 'package:plainfix/app/step_picture.dart';
import 'package:plainfix/cli/in_words.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/reply.dart';

import '../guides.dart';
import '../repairs.dart';
import 'phone_support.dart';
import 'screens.dart';
import 'support.dart';

/// Lets the turns go on; the line of a turn never comes to rest.
Future<void> turns(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> open(WidgetTester tester, AppController app) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RepairScreen(app: app, repairId: repairId),
    ),
  );
  await turns(tester);
}

/// Takes the screen and the app down, so that no timer outlives the test.
Future<void> shut(WidgetTester tester, AppController app) async {
  await tester.pumpWidget(const SizedBox());
  app.dispose();
  await tester.pump(const Duration(seconds: 2));
}

/// The word of the "who answered" label.
Finder byLabel(String word) => find.descendant(
  of: find.byType(AnsweredByLabel),
  matching: find.text(word),
);

void main() {
  testWidgets('the phone at work, then its answer by name', (tester) async {
    final held = heldPhone();
    final app = controller(phone: held.phone, closes: false);
    await app.act(newRepair());
    await open(tester, app);
    expect(find.text('PC'), findsOneWidget);
    expect(find.text('Copy'), findsNothing);

    held.waits.last.complete(byClaude);
    await turns(tester);
    expect(byLabel('Claude'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('Claude'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
      findsNothing,
    );
    final words = [for (final m in app.repair(repairId)!.messages) m];
    expect(words.last.by, PhoneBy.claude);
    expect(inWords(app.repair(repairId)!), contains('Claude on the phone'));
    await shut(tester, app);
  });

  testWidgets('Claude can be asked about the small model', (tester) async {
    final app = controller(
      phone: FakePhoneClaude(answer: bySmall),
      closes: false,
    );
    await app.act(newRepair());
    await open(tester, app);
    expect(byLabel('Check'), findsOneWidget);
    expect(
      inWords(app.repair(repairId)!),
      contains('the small model on the phone, check it'),
    );
    await tap2(
      tester,
      find.ancestor(
        of: find.text('Claude'),
        matching: find.bySubtype<ButtonStyleButton>(),
      ),
    );
    expect(app.repair(repairId)!.messages, isNotEmpty);
    await shut(tester, app);
  });

  testWidgets('why the phone gave nothing, and another try', (tester) async {
    final phone = FakePhoneClaude(error: const PhoneClaudeException('limit'));
    final app = controller(phone: phone, closes: false);
    await app.act(newRepair());
    await open(tester, app);
    expect(find.textContaining('Limit'), findsOneWidget);
    phone.error = null;
    phone.answer = byClaude;
    await tap2(tester, find.text('Retry'));
    expect(byLabel('Claude'), findsOneWidget);
    await shut(tester, app);
  });

  testWidgets('a stop says who on the phone gave it', (tester) async {
    for (final (by, words) in [
      (PhoneBy.small, 'Check'),
      (PhoneBy.claude, 'Claude'),
    ]) {
      final stopped = const StopReply('Gas.')
          .applyTo(aRepair(noGuide: true), t0, by: by);
      final pc = FakePc()..repairs[stopped.id] = stopped;
      final app = await linked(pc);
      await tester.pumpWidget(
        MaterialApp(
          home: RepairScreen(app: app, repairId: stopped.id),
        ),
      );
      await tester.pump();
      expect(find.text('Unsafe: Gas.'), findsOneWidget);
      // The stop notice names it, and so does the message in the talk.
      expect(byLabel(words), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
      await unlink(tester, app);
    }
  });

  testWidgets('a guide from the phone, its steps drawn later', (tester) async {
    final guided = GuideReply(goodGuide())
        .applyTo(aRepair(noGuide: true), t0, by: PhoneBy.claude);
    final pc = FakePc()..repairs[guided.id] = guided;
    final app = await linked(pc);
    await show(tester, StepPicture(app: app, repair: guided, step: 0));
    expect(find.text('PC'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: RepairScreen(app: app, repairId: guided.id),
      ),
    );
    await tester.pump();
    expect(byLabel('Claude'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await unlink(tester, app);
  });
}

/// As [tap], where a moving line would never come to rest.
Future<void> tap2(WidgetTester tester, Finder finder) async {
  await Scrollable.maybeOf(tester.element(finder))?.position
      .ensureVisible(tester.renderObject(finder), alignment: 0.5);
  await tester.pump();
  await tester.tap(finder);
  await turns(tester);
}
