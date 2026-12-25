import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/cli/in_words.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/repair.dart';

import '../guides.dart';
import '../repairs.dart';

void main() {
  const soap = Part(what: 'soap', why: 'To wash.', exactName: 'dish soap');

  test('shows the whole guide', () {
    final port = goodGuide().parts.single;
    final repair = aRepair(
      guide: goodGuide(
        parts: [
          port,
          soap,
          Part.fromJson(
            {...port.toJson(), 'what': 'pad', 'optional': true}
              ..['seen'] = false,
          ),
        ],
      ),
      ticks: {0},
      have: {'soap'},
      pictureError: 'no room',
    );
    final text = inWords(repair);
    for (final part in [
      'The pictures failed: no room',
      'The port is bent. This is likely, but not sure.',
      '! A bent or cut battery can burn.',
      '[ ] new port: The old port is bent.\n'
          '      HP 837846-001 · 12.50 USD · eBay · 2026-12-24 · '
          'https://example.com/port\n',
      '[x] soap: To wash.\n[ ] pad (if you like)',
      'price not checked in the shop',
      '[x] 1. You turn the screw.\n      Worked when: You see the screw move.',
      '[ ] 2. You lift the battery.',
      '      Care: You do not bend it.',
      'HARD WORDS\n- battery: It holds charge.',
      'SOURCES\n- Service guide: https://example.com/guide',
    ]) {
      expect(text, contains(part));
    }
    expect(
      inWords(aRepair(guide: goodGuide(parts: [soap]))),
      contains('      dish soap · no price found\n'),
    );
  });

  test('with no guide it shows what Claude asks', () {
    final asks = Message(
      id: 'm-2',
      fromUser: false,
      at: t0,
      text: 'I need more.',
      questions: const [Question('What is on the label?', Want.photo)],
    );
    final text = inWords(
      aRepair(noGuide: true, status: Status.asking, messages: [asks]),
    );
    expect(text, contains('I need more.\n? What is on the label? (photo)'));
    final failed = aRepair(
      noGuide: true,
      status: Status.failed,
      error: 'no plan',
      messages: [],
    );
    expect(inWords(failed), endsWith('Laptop\nClaude failed: no plan'));
  });

  test('shows the talk with steps, files and verdicts', () {
    final text = talkInWords(
      aRepair(
        messages: [
          userSays(
            'Good?',
            step: 1,
            media: [const Media('abcd.jpg', MediaKind.photo)],
          ),
          Message(id: 'm', fromUser: false, at: t0, verdict: Verdict.done),
        ],
      ),
    );
    expect(text, contains(' · step 2\nGood?\n- photo abcd.jpg\n\nClaude · '));
    expect(text, endsWith(' · done'));
  });
}
