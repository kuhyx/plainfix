import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/prompt.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/reply.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../repairs.dart';

void main() {
  String prompt(Repair r) =>
      buildPrompt(r, describe: (m) => 'read media/${m.id}', today: t0);

  test('the first turn holds all the user gave', () {
    final text = prompt(
      aRepair(
        noGuide: true,
        device: const Device(name: 'Fan'),
        messages: [
          userSays('', media: const [Media('abcd.jpg', MediaKind.photo)]),
        ],
      ),
    );
    expect(text, contains('Today is 2026-12-24.'));
    expect(text, contains('- What it is: Fan'));
    expect(text, contains('- Serial number: not given'));
    expect(text, contains('User: (no text)'));
    expect(text, contains('- file: read media/abcd.jpg'));
    expect(text, contains('Find out what is wrong.'));
    expect(text, isNot(contains('YOUR NOTES')));
    expect(text, isNot(contains('THE GUIDE THE USER HAS NOW')));
  });

  test('later turns hold the talk, the notes and the guide', () {
    final text = prompt(
      aRepair(
        notes: 'It is the G3.',
        ticks: {1, 0},
        have: {'new port'},
        messages: [
          userSays('Dead port'),
          Message(
            id: 'c',
            fromUser: false,
            at: t0,
            text: 'Hm',
            questions: const [Question('Any light?', Want.video)],
            step: 0,
            verdict: Verdict.unsure,
          ),
          userSays('No light', id: 'm2'),
        ],
      ),
    );
    expect(text, contains('You (on step 1) (verdict: unsure): Hm'));
    expect(text, contains('- asked (video): Any light?'));
    expect(text, contains('YOUR NOTES\nIt is the G3.'));
    expect(text, contains('Steps done: 1, 2'));
    expect(text, contains('Things the user has: new port'));
    expect(text, contains('Answer the last message'));
  });

  test('proof of a step asks for a check', () {
    final text = prompt(aRepair(messages: [userSays('Done', step: 1)]));
    expect(text, contains('Steps done: none'));
    expect(text, contains('Things the user has: none marked'));
    expect(text, contains('The last message is about step 2.'));
  });

  test('a broken reply goes back with its faults', () {
    final text = fixPrompt('{"a":1}', ['title: "x" is hard']);
    expect(text, contains('- title: "x" is hard'));
    expect(text, endsWith('{"a":1}'));
  });

  test('the shapes shown to Claude are ones the app can read', () {
    // The example words in the prompt must keep the rules it teaches.
    const entry = GlossaryEntry(
      'battery',
      'It holds charge for the board.',
      forms: ['batteries'],
    );
    expect(systemPrompt, contains('"meaning":"${entry.meaning}"'));
    expect(shapeProblem(entry.meaning, subjects: {'it'}), isNull);
    expect(
      wordsOf(entry.meaning).where((w) => !plainWords.contains(w)),
      isEmpty,
    );
    for (final kind in ['ask', 'guide', 'stop', 'check', 'talk']) {
      expect(systemPrompt, contains('{"kind":"$kind"'));
    }
    expect(
      judge(
        '{"kind":"check","verdict":"notDone","message":"m"}',
        PlainRules(plainWords),
      ).isGood,
      isTrue,
    );
    for (final d in Danger.values) {
      expect(systemPrompt, contains(d.name));
    }
  });
}
