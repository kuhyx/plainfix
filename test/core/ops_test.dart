import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';

import '../repairs.dart';

void main() {
  const photo = Media('abcd.jpg', MediaKind.photo);
  final create = CreateRepair(
    repairId: 'repair-1',
    at: t0,
    device: const Device(name: 'Fan'),
    text: 'It is loud.',
    media: const [photo],
  );
  final send = SendMessage(
    repairId: 'repair-1',
    at: t0,
    messageId: 'm-1',
    text: 'Look',
    media: const [photo],
    step: 1,
  );
  SetTick tick({
    int step = 0,
    String text = 'You turn the screw.',
    bool done = true,
  }) => SetTick(
    repairId: 'repair-1',
    at: t0,
    step: step,
    stepText: text,
    done: done,
  );

  SetHave have({bool have = true}) =>
      SetHave(repairId: 'repair-1', at: t0, what: 'new port', have: have);

  test('every op comes back whole from JSON', () {
    for (final op in [
      create,
      send,
      tick(),
      have(),
      RetryTurn(repairId: 'repair-1', at: t0),
      DeleteRepair(repairId: 'repair-1', at: t0),
    ]) {
      final j = (jsonDecode(jsonEncode(op.toJson())) as Map)
          .cast<String, Object?>();
      final back = RepairOp.fromJson(j);
      expect(back.runtimeType, op.runtimeType);
      expect(back.toJson(), op.toJson());
      expect(back.media.length, op.media.length);
    }
  });

  test('a bad id or an unknown op is refused', () {
    final j = create.toJson();
    expect(
      () => RepairOp.fromJson({...j, 'repairId': '../x'}),
      throwsFormatException,
    );
    expect(
      () => RepairOp.fromJson({...j, 'op': 'burn'}),
      throwsFormatException,
    );
  });

  test('create makes a repair once', () {
    final made = create.apply(null);
    expect(made.status, Status.thinking);
    expect(made.device.name, 'Fan');
    expect(made.messages.single.media.single.id, 'abcd.jpg');
    expect(create.apply(made), same(made));
  });

  test('a message gives Claude the turn, once', () {
    final after = send.apply(aRepair(error: 'old'))!;
    expect(after.status, Status.thinking);
    expect(after.error, '');
    expect(after.messages.last.step, 1);
    expect(send.apply(after), same(after));
    expect(send.apply(null), isNull);
  });

  test('a tick lands only on the step it was made for', () {
    final repair = aRepair();
    expect(tick().apply(repair)!.ticks, {0});
    expect(tick(done: false).apply(aRepair(ticks: {0}))!.ticks, isEmpty);
    expect(tick(text: 'You do else.').apply(repair), same(repair));
    expect(tick(step: 9).apply(repair), same(repair));
    expect(tick(step: -1).apply(repair), same(repair));
    expect(tick().apply(null), isNull);
  });

  test('retry works only on a failed turn', () {
    final retry = RetryTurn(repairId: 'repair-1', at: t0);
    final failed = aRepair(status: Status.failed, error: 'x');
    expect(retry.apply(failed)!.status, Status.thinking);
    expect(retry.apply(failed)!.error, '');
    final ready = aRepair();
    expect(retry.apply(ready), same(ready));
  });

  test('retry has Claude draw again', () {
    final retry = RetryTurn(repairId: 'repair-1', at: t0);
    final after = retry.apply(aRepair(pictures: {}, pictureError: 'x'))!;
    expect(after.status, Status.ready);
    expect(after.pictureError, '');
    expect(after.isDrawing, isTrue);
    expect(retry.apply(null), isNull);
  });

  test('the user marks what is in the house, and takes it back', () {
    final repair = aRepair();
    expect(repair.missing.single.what, 'new port');
    final after = have().apply(repair)!;
    expect(after.have, {'new port'});
    expect(after.missing, isEmpty);
    expect(have().apply(after), same(after));
    expect(have(have: false).apply(after)!.have, isEmpty);
    expect(have().apply(null), isNull);
  });

  test('delete leaves nothing', () {
    final op = DeleteRepair(repairId: 'repair-1', at: t0);
    expect(op.apply(aRepair()), isNull);
  });

  test('steps are drawn anew once, also when the op comes twice', () {
    final repair = aRepair(
      pictures: {0: 'step-1-5.png', 1: 'step-2-5.png'},
      pictureError: 'no room',
    );
    RepairOp op(List<String> pictures) => RepairOp.fromJson(
      RedrawSteps(repairId: 'repair-1', at: t0, pictures: pictures).toJson(),
    );
    final after = op(['step-2-5.png']).apply(repair)!;
    expect(after.pictures, {0: 'step-1-5.png'});
    expect(after.pictureError, '');
    expect(after.undrawn, [1]);
    final drawn = after.copyWith(
      updatedAt: t0,
      pictures: {...after.pictures!, 1: 'step-2-6.png'},
    );
    expect(op(['step-2-5.png']).apply(drawn), same(drawn));
    expect(op(['step-2-5.png']).apply(null), isNull);
    final done = aRepair(ticks: {0, 1}, pictures: {0: 'step-1-5.png'});
    expect(op(['step-1-5.png']).apply(done), same(done));
  });
}
