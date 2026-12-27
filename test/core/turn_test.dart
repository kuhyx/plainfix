import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/prompt.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/reply.dart';
import 'package:plainfix/core/small_prompt.dart';
import 'package:plainfix/core/turn.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../guides.dart';
import '../repairs.dart';

void main() {
  final rules = PlainRules(plainWords);
  String guide(Guide g) => jsonEncode({'kind': 'guide', 'guide': g.toJson()});
  final hard = guide(goodGuide(cause: 'The capacitor is defective.'));
  const talk = '{"kind":"talk","message":"Yes."}';
  const check = '{"kind":"check","message":"Good.","verdict":"done"}';

  late List<String> prompts;
  setUp(() => prompts = []);

  Future<Reply> turn(List<String> answers, {bool small = false}) =>
      askUntilGood(
        'the prompt',
        rules: rules,
        small: () => small,
        ask: (prompt, round) async {
          expect(round, prompts.length);
          prompts.add(prompt);
          return answers[round < answers.length ? round : answers.length - 1];
        },
      );

  test(
    "Claude's guide that stays hard is handed over with its faults",
    () async {
      final reply = await turn([hard]);
      expect(prompts, hasLength(maxFixRounds + 1));
      expect((reply as GuideReply).guide.brokenRules, isNotEmpty);
    },
  );

  test("the small model's guide that breaks a rule never is", () async {
    await expectLater(
      turn([hard], small: true),
      throwsA(isA<UnreadableReply>()),
    );
    expect(prompts, hasLength(smallFixRounds + 1));
  });

  test("the small model's good guide counts as a guess", () async {
    final reply = await turn([hard, guide(goodGuide())], small: true);
    expect((reply as GuideReply).guide.sureness, Sureness.guess);
    expect(reply.guide.brokenRules, isEmpty);
  });

  test('only Claude says that a step is done', () async {
    expect(await turn([check]), isA<CheckReply>());
    prompts = [];
    expect(await turn([check, talk], small: true), isA<TalkReply>());
    expect(prompts.last, contains('only Claude may judge a step'));
  });

  Message helper(String text, PhoneBy? by) =>
      Message(id: text, fromUser: false, at: t0, text: text, by: by);

  test('Claude is told which words and which guide are not its own', () {
    String prompt(PhoneBy? by) => buildPrompt(
      Repair(
        id: 'r',
        createdAt: t0,
        updatedAt: t0,
        device: const Device(name: 'Fan'),
        messages: [userSays('Loud.'), helper('Wait.', by), userSays('Now?')],
        guide: goodGuide(),
        guideBy: by,
      ),
      describe: (m) => m.id,
      today: t0,
    );
    expect(
      prompt(PhoneBy.small),
      allOf(
        contains('A small model on the phone, not you, and maybe wrong'),
        contains('a small model wrote it: check it all'),
      ),
    );
    for (final by in [null, PhoneBy.claude]) {
      expect(prompt(by), isNot(contains('small model')));
    }
  });

  group('the small prompt', () {
    test('asks for questions before there is a guide', () {
      final text = buildSmallPrompt(
        aRepair(
          noGuide: true,
          messages: [
            userSays('Dead.', media: const [Media('a.jpg', MediaKind.photo)]),
          ],
        ),
      );
      expect(text, contains('"kind":"ask"'));
      expect(text, isNot(contains('"kind":"talk"')));
      expect(text, contains('The user sent 1 files. You cannot see them.'));
    });

    test('asks for an answer from the guide after', () {
      final text = buildSmallPrompt(
        aRepair(messages: [userSays('Dead.'), userSays('Is it on?', step: 1)]),
      );
      expect(text, contains('"kind":"talk"'));
      expect(text, contains('Step 2 (the user is here)'));
      expect(text, contains('Care: You do not bend it.'));
      expect(text, contains('Dangers: battery'));
    });

    test('stays short however long the talk is', () {
      final long = 'many words ' * 500;
      final step = GuideStep(long, done: long, warning: long);
      final text = buildSmallPrompt(
        aRepair(
          device: Device(name: long, more: long),
          guide: goodGuide(title: long, cause: long, steps: [step, step, step]),
          ticks: {0},
          messages: [
            for (var i = 0; i < 20; i++) ...[
              userSays(long, id: 'u$i'),
              Message(
                id: 'c$i',
                fromUser: false,
                at: t0,
                text: long,
                questions: [
                  for (var q = 0; q < 9; q++) Question(long, Want.text),
                ],
              ),
            ],
          ],
        ),
      );
      // Some 4 letters are one token.
      expect((smallSystemPrompt.length + text.length) / 4, lessThan(1500));
    });
  });
}
