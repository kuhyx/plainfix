import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/app/talk_view.dart';
import 'package:plainfix/core/repair.dart';

import '../repairs.dart';
import 'screens.dart';
import 'support.dart';

/// The smallest PNG: one clear dot.
final _dot = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6'
  'kgAAAABJRU5ErkJggg==',
);

void main() {
  late AppController app;
  late MemoryStore store;
  setUp(() => app = controller(store: store = MemoryStore()));

  Future<void> open(WidgetTester t, Repair repair) async {
    await app.addLocal(repair);
    await show(
      t,
      ListenableBuilder(
        listenable: app,
        builder: (_, _) => TalkView(app: app, repair: app.repair(repair.id)!),
      ),
    );
  }

  testWidgets('shows what each side said, and sends more', (t) async {
    await open(
      t,
      aRepair(
        messages: [
          userSays('It is dead.', step: 0),
          Message(
            id: 'c',
            fromUser: false,
            at: t0,
            text: 'I need to know more.',
            questions: const [Question('Does it smell?', Want.text)],
          ),
        ],
      ),
    );
    expect(find.text('You · step 1'), findsOne);
    expect(find.text('Claude'), findsOne);
    expect(find.text('1. Does it smell?'), findsOne);
    await type(t, 'Write to Claude', 'No smell.');
    await tap(t, 'Send');
    expect(app.repair('repair-1')!.messages.last.text, 'No smell.');
  });

  testWidgets('shows photos, and an icon for what it cannot show', (t) async {
    store.files['good.png'] = _dot;
    store.files['bad.png'] = utf8.encode('not a picture');
    await t.runAsync(() async {
      await open(
        t,
        aRepair(
          messages: [
            userSays(
              '',
              media: const [
                Media('good.png', MediaKind.photo),
                Media('bad.png', MediaKind.photo),
                Media('gone.png', MediaKind.photo),
                Media('hum.m4a', MediaKind.sound),
              ],
            ),
          ],
        ),
      );
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await t.pump();
      }
    });
    expect(find.byType(Image), findsExactly(2));
    expect(find.byIcon(Icons.photo_outlined), findsExactly(2));
    expect(find.byIcon(Icons.graphic_eq), findsOne);
  });

  group('with no PC', () {
    final waiting = aRepair(status: Status.thinking, noGuide: true);

    testWidgets('carries the talk to Claude and back', (t) async {
      final copied = watchClipboard(t);
      await open(t, waiting);
      expect(find.text('Send'), findsNothing);
      await tap(t, 'Copy for Claude');
      expect(copied.single, contains('The port is dead.'));
      await type(
        t,
        'Paste the answer here',
        jsonEncode({
          'kind': 'ask',
          'message': 'Tell me more.',
          'questions': [
            {'text': 'Is it hot?', 'want': 'text'},
          ],
        }),
      );
      await tap(t, 'Use this answer');
      expect(app.repair('repair-1')!.status, Status.asking);
      expect(find.text('1. Is it hot?'), findsOne);
      expect(find.text('Send'), findsOne);
    });

    testWidgets('shows the faults of a bad answer', (t) async {
      final copied = watchClipboard(t);
      await open(t, waiting);
      await type(t, 'Paste the answer here', 'Hello!');
      await tap(t, 'Use this answer');
      expect(find.text('Faults in this answer: 1'), findsOne);
      await tap(t, 'Copy the faults for Claude');
      expect(copied, hasLength(1));
      // The toast lies on top of the button for a while.
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
      await tap(t, 'Use it as it is');
      expect(app.repair('repair-1')!.status, Status.thinking);
    });
  });
}
