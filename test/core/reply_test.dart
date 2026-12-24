import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/reply.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../guides.dart';
import '../repairs.dart';

void main() {
  final rules = PlainRules(plainWords);
  final t1 = t0.add(const Duration(hours: 1));
  Judged read(Object? json) =>
      judge('```json\n${jsonEncode(json)}\n```', rules);
  Map<String, Object?> guideReply(Guide guide) => {
    'kind': 'guide',
    'guide': guide.toJson(),
    'notes': 'found it',
  };

  test('a good guide replaces the old one and keeps the notes', () {
    final judged = read(guideReply(goodGuide()));
    expect(judged.problems, isEmpty);
    expect(judged.isGood, isTrue);
    final after = judged.reply!.applyTo(
      aRepair(noGuide: true, status: Status.thinking),
      t1,
    );
    expect(after.status, Status.ready);
    expect(after.guide!.title, 'Fix the port');
    expect(after.notes, 'found it');
    expect(after.updatedAt, t1);
    expect(after.messages, hasLength(1), reason: 'no empty message');
  });

  test('ticks survive a new guide as far as it starts the same', () {
    final changed = goodGuide(
      steps: const [
        GuideStep('You turn the screw.', done: 'You see the screw move.'),
        GuideStep('You lift the lid.', done: 'You see the board.'),
      ],
    );
    final after = GuideReply(changed).applyTo(aRepair(ticks: {0, 1}), t1);
    expect(after.ticks, {0});
  });

  test('pictures move along with the steps that stay the same', () {
    GuideStep step(String text) => GuideStep(text, done: 'x');
    final old = goodGuide(steps: [for (final s in 'abcd'.split('')) step(s)]);
    final changed = GuideReply(
      goodGuide(steps: [for (final s in 'axycd'.split('')) step(s)]),
    );
    final repair = aRepair(
      guide: old,
      pictures: {0: 'a.png', 1: 'b.png', 2: 'c.png', 3: 'd.png'},
      pictureError: 'old',
    );
    final after = changed.applyTo(repair, t1);
    expect(after.pictures, {0: 'a.png', 3: 'c.png', 4: 'd.png'});
    expect(after.pictureError, '');
    expect(changed.applyTo(aRepair(guide: old), t1).pictures, isNull);
    expect(GuideReply(old).applyTo(repair, t1).pictures, repair.pictures);
  });

  test('steps with the same words keep pictures only in the same number', () {
    Guide guide(String steps) => goodGuide(
      steps: [for (final s in steps.split('')) GuideStep(s, done: 'x')],
    );
    final repair = aRepair(
      guide: guide('abcb'),
      pictures: {0: 'a.png', 1: 'b1.png', 3: 'b2.png'},
    );
    Map<int, String>? after(String steps) =>
        GuideReply(guide(steps)).applyTo(repair, t1).pictures;
    expect(after('xabcyb'), {1: 'a.png', 2: 'b1.png', 5: 'b2.png'});
    expect(after('babcb'), {1: 'a.png'});
  });

  test('a guide that uses a thing it does not list goes back', () {
    final judged = read(guideReply(goodGuide(parts: const [])));
    expect(judged.problems.single, contains('step 2 uses "new port"'));
  });

  test('a guide with hard words is named as broken', () {
    final judged = read(guideReply(goodGuide(title: 'Remove connector')));
    expect(judged.isGood, isFalse);
    expect(judged.problems, hasLength(2));
    final kept = (judged.reply! as GuideReply).withBrokenRules(judged.problems);
    expect(kept.guide.brokenRules, judged.problems);
    expect(kept.notes, 'found it');
  });

  test('questions wait for the user', () {
    final reply = read({
      'kind': 'ask',
      'message': 'I need more.',
      'questions': [
        {'text': 'What is it?', 'want': 'photo'},
      ],
    }).reply!;
    final first = reply.applyTo(aRepair(noGuide: true), t1);
    expect(first.status, Status.asking);
    expect(first.messages.last.questions.single.want, Want.photo);
    expect(reply.applyTo(aRepair(), t1).status, Status.ready);
    expect(
      read({'kind': 'ask', 'questions': <Object?>[]}).problems.single,
      contains('must not be empty'),
    );
  });

  test('stop ends the repair', () {
    final reply = read({'kind': 'stop', 'message': 'Call a pro.'}).reply!;
    final after = reply.applyTo(aRepair(noGuide: true, notes: 'old'), t1);
    expect(after.status, Status.stopped);
    expect(after.notes, 'old', reason: 'empty notes keep the old ones');
  });

  test('a check sets or clears the tick of the step it is about', () {
    Repair check(String verdict, {int? step = 1}) =>
        read({'kind': 'check', 'verdict': verdict, 'message': 'I looked.'})
            .reply!
            .applyTo(
              aRepair(
                ticks: {0},
                messages: [userSays('Look', step: step)],
              ),
              t1,
            );
    expect(check('done').ticks, {0, 1});
    expect(check('done').messages.last.step, 1);
    expect(check('notDone', step: 0).ticks, isEmpty);
    expect(check('unsure', step: 0).ticks, {0});
    expect(check('done', step: null).ticks, {0});
  });

  test('talk answers on the same step', () {
    final after = read({'kind': 'talk', 'message': 'Yes.'}).reply!
        .applyTo(aRepair(messages: [userSays('Is it right?', step: 1)]), t1);
    expect(after.messages.last.text, 'Yes.');
    expect(after.messages.last.step, 1);
    expect(after.status, Status.ready);
  });

  test('replies that cannot be read say why', () {
    String problem(String text) => judge(text, rules).problems.single;
    expect(problem('no idea'), contains('holds no JSON object'));
    expect(problem('} and {'), contains('holds no JSON object'));
    expect(problem('{"kind": oops}'), contains('cannot be read'));
    expect(problem('{"kind":"sing"}'), contains('got sing'));
    expect(problem('{"kind":"guide"}'), contains('must be an object'));
    expect(judge('nope', rules).reply, isNull);
  });

  test('the last block counts, and a bare object works too', () {
    final two = judge(
      '```json\n{"kind":"talk","message":"one"}\n```\n'
      'Better:\n```\n{"kind":"talk","message":"two"}\n```',
      rules,
    );
    expect((two.reply! as TalkReply).message, 'two');
    final bare = judge('Here: {"kind":"talk","message":"x"} ok', rules);
    expect((bare.reply! as TalkReply).message, 'x');
  });
}
