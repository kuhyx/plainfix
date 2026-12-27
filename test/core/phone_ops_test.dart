import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/reply.dart';

import '../guides.dart';
import '../repairs.dart';

void main() {
  final t1 = t0.add(const Duration(hours: 1));
  final create = CreateRepair(
    repairId: 'repair-1',
    at: t0,
    device: const Device(name: 'Fan'),
    text: 'It is loud.',
    media: const [Media('abcd.jpg', MediaKind.photo)],
  );
  final first = create.apply(null);

  PhoneAnswered answered(
    Reply reply, {
    String id = 'answer-1',
    Set<String>? seen,
    PhoneBy by = PhoneBy.claude,
    Guide? knew,
  }) => PhoneAnswered(
    repairId: 'repair-1',
    at: t1,
    messageId: id,
    seen: seen ?? {for (final m in first.messages) m.id},
    guideMark: PhoneAnswered.markOf(knew),
    reply: reply,
    by: by,
  );

  RepairOp overTheWire(RepairOp op) => RepairOp.fromJson(
    (jsonDecode(jsonEncode(op.toJson())) as Map).cast<String, Object?>(),
  );

  test('every kind of reply comes back whole from JSON', () {
    for (final reply in [
      const AskReply('Tell me.', [
        Question('What is on the label?', Want.text),
      ]),
      GuideReply(goodGuide(), message: 'Here.', notes: 'n'),
      const StopReply('Too risky.'),
      const CheckReply('Good.', Verdict.done),
      const TalkReply('Yes.'),
    ]) {
      final op = answered(reply);
      final back = overTheWire(op) as PhoneAnswered;
      expect(back.toJson(), op.toJson());
      expect(back.reply.runtimeType, reply.runtimeType);
      expect(back.seen, op.seen);
      expect(back.by, PhoneBy.claude);
    }
  });

  test('a phone answer ends the turn, says who gave it and counts once', () {
    final op = answered(GuideReply(goodGuide()));
    final after = op.apply(first)!;
    expect(after.status, Status.ready);
    expect(after.guideBy, PhoneBy.claude);
    expect(after.messages.last.id, 'answer-1');
    expect(after.messages.last.by, PhoneBy.claude);
    expect(after.messages.last.text, 'The guide is ready.');
    expect(op.apply(after), same(after));
    expect(op.apply(null), isNull);
    expect(Repair.fromJson(after.toJson()).toJson(), after.toJson());
  });

  test('a word of the user the phone did not see starts the next turn', () {
    final more = SendMessage(
      repairId: 'repair-1',
      at: t0,
      messageId: 'm-2',
      text: 'It smells too.',
    ).apply(first)!;
    final after = answered(const TalkReply('Wait.')).apply(more)!;
    expect(after.status, Status.thinking);
    expect([for (final m in after.messages) m.id].skip(1), ['answer-1', 'm-2']);
  });

  test('proof of a step is judged on what the phone saw', () {
    final ready = aRepair(
      status: Status.thinking,
      messages: [
        userSays('Broken.'),
        userSays('Look.', id: 'proof', step: 0),
        userSays('And now?', id: 'later', step: 1),
      ],
    );
    final after = answered(
      const CheckReply('Good.', Verdict.done),
      seen: {'first', 'proof'},
      knew: ready.guide,
    ).apply(ready)!;
    expect(after.ticks, {0});
    expect([for (final m in after.messages) m.id][2], 'answer-1');
    expect(after.messages[2].step, 0);
    expect(after.status, Status.thinking);
  });

  test("a guide the PC wrote meanwhile stays, with its ticks", () {
    final onPc = aRepair(
      ticks: {0},
      messages: [
        userSays('Broken.'),
        Message(id: 'claude-1', fromUser: false, at: t0, text: 'Done.'),
      ],
    );
    final after = answered(
      GuideReply(goodGuide(title: 'Of the phone')),
      seen: {'first'},
    ).apply(onPc)!;
    expect(after.guide!.title, 'Fix the port');
    expect(after.guideBy, isNull);
    expect(after.ticks, {0});
    expect(after.status, Status.ready);
    expect(
      after.messages[1].text,
      'The phone made a guide too. The guide you see is from your PC.',
    );
    final talk = answered(
      const TalkReply('Yes.'),
      seen: {'first'},
    ).apply(onPc)!;
    expect(talk.messages[1].text, 'Yes.');
    expect(talk.messages.last.id, 'claude-1');
  });

  test("the PC's stop is not taken back", () {
    final stopped = const StopReply('Gas.').applyTo(first, t1);
    for (final onPc in [
      stopped,
      // The stop as the newest word the phone knew nothing of.
      stopped.copyWith(updatedAt: t1, status: Status.thinking),
    ]) {
      final after = answered(GuideReply(goodGuide())).apply(onPc)!;
      expect(after.status, onPc.status);
      expect(after.guide, isNull);
      expect(after.messages.last.text, 'Gas.');
      expect(after.messages[1].text, contains('It is not used.'));
    }
  });

  test('a guide the PC changed without a word stays', () {
    final knew = aRepair(messages: [userSays('Broken.')]);
    final onPc = GuideReply(goodGuide(title: 'New')).applyTo(knew, t1);
    expect(onPc.messages, hasLength(1));
    final after = answered(
      GuideReply(goodGuide(title: 'Of the phone')),
      seen: {'first'},
      knew: knew.guide,
    ).apply(onPc)!;
    expect(after.guide!.title, 'New');
    expect(after.status, Status.ready);
  });

  test('a batch sent again after a new word starts no turn by itself', () {
    final retry = RetryTurn(repairId: 'repair-1', at: t1);
    final answer = answered(const TalkReply('Wait.'), by: PhoneBy.small);
    final failed = first.copyWith(updatedAt: t1, status: Status.failed);
    final batch = Batch([retry, answer]);
    final once = batch.apply(failed)!;
    expect(once.status, isNot(Status.thinking));
    expect(batch.apply(once), same(once));
    // A retry asked after the answer still counts.
    expect(Batch([answer, retry]).apply(once)!.status, Status.thinking);
  });

  test('a batch counts as one op, however often it comes', () {
    final batch = Batch([create, answered(GuideReply(goodGuide()))]);
    final back = overTheWire(batch) as Batch;
    expect(back.toJson(), batch.toJson());
    expect(back.media.single.id, 'abcd.jpg');
    final after = back.apply(null)!;
    expect(after.status, Status.ready);
    expect(back.apply(after), same(after));
  });

  test('a correction of a tick is not made again when it comes twice', () {
    final guided = GuideReply(goodGuide()).applyTo(first, t1);
    final ticked = guided.copyWith(updatedAt: t1, ticks: {0});
    final op = answered(const CheckReply('Not yet.', Verdict.notDone));
    final step = ticked.copyWith(
      updatedAt: t1,
      messages: [
        ...ticked.messages,
        Message(id: 'proof', fromUser: true, at: t1, text: 'Look.', step: 0),
      ],
      status: Status.thinking,
    );
    final judged = PhoneAnswered(
      repairId: op.repairId,
      at: op.at,
      messageId: op.messageId,
      seen: {for (final m in step.messages) m.id},
      guideMark: PhoneAnswered.markOf(step.guide),
      reply: op.reply,
      by: op.by,
    );
    final after = judged.apply(step)!;
    expect(after.ticks, isEmpty);
    // Ticked again by the user; then the answer comes once more.
    final again = after.copyWith(updatedAt: t1, ticks: {0});
    expect(overTheWire(judged).apply(again), same(again));
  });

  test('a batch is about one repair', () {
    final other = DeleteRepair(repairId: 'repair-2', at: t0);
    for (final ops in [
      <RepairOp>[],
      [create, other],
    ]) {
      expect(
        () => RepairOp.fromJson({
          'op': 'batch',
          'repairId': 'repair-1',
          'at': t0.toIso8601String(),
          'ops': [for (final o in ops) o.toJson()],
        }),
        throwsFormatException,
      );
    }
  });

  test('Claude is asked to look at the small model answer once', () {
    final retry = RetryTurn(repairId: 'repair-1', at: t1);
    final small = answered(
      const TalkReply('Wait.'),
      by: PhoneBy.small,
    ).apply(first)!;
    expect(small.endsSmall, isTrue);
    final again = retry.apply(small)!;
    expect(again.status, Status.thinking);
    expect(retry.apply(again), same(again));
    final by = answered(
      const TalkReply('Yes.'),
      id: 'answer-2',
      seen: {for (final m in small.messages) m.id},
    ).apply(small)!;
    expect(retry.apply(by), same(by));
  });

  test('the PC answers the small model with a guide of its own', () {
    final small = answered(
      GuideReply(goodGuide(title: 'Small')),
      by: PhoneBy.small,
    ).apply(first)!;
    expect(small.guideBy, PhoneBy.small);
    final after = GuideReply(goodGuide()).applyTo(small, t1);
    expect(after.guideBy, isNull);
    expect(after.messages.last.text, 'The guide is ready.');
  });
}
