import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/core/ops.dart';

import '../repairs.dart';
import 'support.dart';

void main() {
  final bytes = Uint8List.fromList([1, 2]);

  test('asks the PC again soon while it draws', () {
    fakeAsync((time) {
      final pc = FakePc()..repairs['repair-1'] = aRepair(pictures: {});
      unawaited(linked(pc));
      time.flushMicrotasks();
      pc.calls.clear();
      time.elapse(const Duration(seconds: 4));
      expect(pc.calls, ['GET repairs']);
      pc.repairs['repair-1'] = aRepair(
        pictures: {0: 'step-1-7.png', 1: 'step-2-7.png'},
      );
      time.elapse(const Duration(seconds: 3));
      pc.calls.clear();
      time.elapse(const Duration(seconds: 15));
      expect(pc.calls, isEmpty);
    });
  });

  test('pictures of steps leave this device when they are replaced', () async {
    const first = 'step-1-7.png';
    const next = 'step-1-8.png';
    final pc = FakePc()
      ..repairs['repair-1'] = aRepair(pictures: {0: first})
      ..files[first] = bytes
      ..files[next] = bytes;
    final store = MemoryStore();
    final app = await linked(pc, store);
    expect(await app.media('repair-1', first), bytes);
    pc.repairs['repair-1'] = aRepair(pictures: {0: next});
    await app.sync();
    expect(store.files, isEmpty);
    expect(await app.media('repair-1', next), bytes);
    await app.act(DeleteRepair(repairId: 'repair-1', at: t0));
    expect(store.files, isEmpty);
  });

  test('files come from here first, then from the PC', () async {
    final pc = FakePc()
      ..repairs['repair-1'] = aRepair()
      ..files['abcd.jpg'] = bytes;
    final store = MemoryStore();
    final app = await linked(pc, store);
    expect(await app.media('repair-1', 'abcd.jpg'), bytes);
    expect(store.files.keys, ['abcd.jpg']);
    expect(await app.media('repair-1', 'none.jpg'), isNull);
    pc.down = true;
    expect(await app.media('repair-1', 'abcd.jpg'), bytes);
    expect(await app.media('repair-1', 'none.jpg'), isNull);
    expect(await controller().media('repair-1', 'abcd.jpg'), isNull);
  });
}
