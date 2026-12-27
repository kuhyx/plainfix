import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../repairs.dart';
import 'phone_support.dart';
import 'support.dart';

void main() {
  test('while the PC answers, the phone is not asked', () async {
    final pc = FakePc();
    final phone = FakePhoneClaude(answer: byClaude);
    final app = await linked(pc, null, phone);
    await app.act(newRepair());
    await settle();
    await app.sync();
    await settle();
    expect(phone.asks, isEmpty);
    expect(pc.repairs.keys, [repairId]);
    expect(app.waitWords(repairId), '');
  });

  test('the phone answers for a PC that is off, and it gets it once', () async {
    final pc = FakePc();
    final held = heldPhone();
    final app = await cutOff(pc, held.phone);
    expect(app.isOnPhone(repairId), isTrue);
    expect(app.stage(repairId), 'Claude on the phone works on it');
    expect(app.waitWords(repairId), '');
    await app.watch(repairId);

    // Back while the phone works: the PC must not get the question yet.
    await back(app, pc);
    expect(pc.repairs, isEmpty);
    pc.calls.clear();

    held.waits.single.complete(byClaude);
    await settle();
    expect(app.isOnPhone(repairId), isFalse);
    await app.sync();
    await settle();
    final there = pc.repairs[repairId]!;
    expect(there.messages, hasLength(2));
    expect(there.messages.last.by, PhoneBy.claude);
    expect(there.status, isNot(Status.thinking));
    expect(app.repair(repairId)!.messages.last.id, there.messages.last.id);
    await app.sync();
    expect(posts(pc), hasLength(1));
    expect(held.phone.asks, hasLength(1));
  });

  test('a PC that may have begun keeps the turn', () async {
    final pc = FakePc();
    final phone = FakePhoneClaude(answer: byClaude);
    final app = controller(pc: pc, phone: phone);
    await app.load();
    await app.connect(FakePc.address);
    // The PC takes it, and its reply gets lost.
    pc.onOp = () async {
      pc.down = true;
      throw http.ClientException('gone');
    };
    await app.act(newRepair());
    await settle();
    await app.sync();
    await settle();
    expect(phone.asks, isEmpty);
    expect(app.waitWords(repairId), contains('may have begun'));
  });

  test('an op the PC refuses leaves the repair free for the phone', () async {
    final pc = FakePc()..refuse = 'no';
    final phone = FakePhoneClaude(answer: byClaude);
    final app = await linked(pc, null, phone);
    await app.act(newRepair());
    await settle();
    expect(phone.asks, hasLength(1));
    expect(app.repair(repairId)!.messages, hasLength(2));
  });

  test(
    'without a PC the phone answers, the small model when it must',
    () async {
      final phone = FakePhoneClaude(answer: bySmall);
      final app = controller(phone: phone);
      await app.load();
      await app.act(newRepair());
      await settle();
      expect(app.repair(repairId)!.messages.last.by, PhoneBy.small);

      // "Let Claude answer".
      phone.answer = byClaude;
      await app.act(RetryTurn(repairId: repairId, at: t0));
      await settle();
      expect(app.repair(repairId)!.messages.last.by, PhoneBy.claude);
      expect(phone.asks.last.engine, PhoneEngine.claude);
    },
  );

  test('a repair of this device only is answered too', () async {
    final phone = FakePhoneClaude(answer: byClaude);
    final app = controller(phone: phone);
    await app.addLocal(aRepair(status: Status.asking));
    await app.act(say('second'));
    await settle();
    expect(app.repair(repairId)!.messages.last.by, PhoneBy.claude);
  });

  test('without the phone app all is as before', () async {
    const gone = PhoneClaudeException(PhoneClaudeException.notInstalled);
    final phone = FakePhoneClaude()..error = gone;
    final app = controller(phone: phone);
    await app.load();
    await app.act(newRepair());
    await settle();
    expect(phone.asks, isEmpty);
    expect(app.waitWords(repairId), '');
    expect(app.isOnPhone(repairId), isFalse);
  });

  test('the phone app that goes away is not asked again and again', () async {
    final phone = FakePhoneClaude();
    phone.onAsk = (_) => throw const PhoneClaudeException('not_installed');
    final app = controller(phone: phone);
    await app.act(newRepair());
    await settle();
    expect(phone.asks, hasLength(1));
    expect(app.isOnPhone(repairId), isFalse);
    expect(app.waitWords(repairId), '');
  });

  test('a repair held for a phone app that is gone is let go', () async {
    final store = MemoryStore();
    final held = heldPhone();
    final first = controller(store: store, phone: held.phone, closes: false);
    await first.act(newRepair());
    await settle();
    first.dispose();
    final gone = FakePhoneClaude()
      ..error = const PhoneClaudeException('not_installed');
    final again = AppController(
      store: store,
      rules: PlainRules(plainWords),
      phone: gone,
    );
    addTearDown(again.dispose);
    await again.load();
    await settle();
    expect(again.isOnPhone(repairId), isFalse);
    expect(jsonDecode(store.state!), containsPair('onPhone', isEmpty));
  });

  test('a new start joins the turn that runs on the phone', () async {
    final store = MemoryStore();
    final held = heldPhone();
    final pc = FakePc();
    final first = controller(
      pc: pc,
      store: store,
      phone: held.phone,
      closes: false,
    );
    await first.connect(FakePc.address);
    pc.down = true;
    await first.act(newRepair());
    await settle();
    await first.sync();
    await settle();
    expect(first.isOnPhone(repairId), isTrue);

    final phone = FakePhoneClaude(answer: byClaude);
    final again = controller(store: store, pc: pc, phone: phone);
    await again.load();
    await settle();
    expect(phone.asks.single.id, held.phone.asks.single.id);
    expect(again.repair(repairId)!.messages, hasLength(2));
    // What the app that closed still hears changes nothing.
    first.dispose();
    held.waits.single.complete(byClaude);
    await settle();
    expect(again.repair(repairId)!.messages, hasLength(2));
  });

  test(
    'after a new start a dropped repair is cancelled on the phone',
    () async {
      final store = MemoryStore();
      store.state = jsonEncode({
        'repairs': [aRepair(status: Status.thinking).toJson()],
        'localOnly': [repairId],
        'onPhone': [repairId],
        'phoneAsked': ['$repairId-1-1', 'other-1-0'],
      });
      final held = heldPhone();
      final app = controller(store: store, phone: held.phone);
      await app.load();
      await app.act(DeleteRepair(repairId: repairId, at: t0));
      await settle();
      expect(held.phone.cancelled, contains('$repairId-1-1'));
      expect(held.phone.cancelled, isNot(contains('other-1-0')));
    },
  );

  test('a turn that fails after the app closed says nothing', () async {
    final store = MemoryStore();
    final held = heldPhone();
    final app = controller(store: store, phone: held.phone, closes: false);
    await app.act(newRepair());
    await settle();
    app.dispose();
    held.waits.single.completeError(const PhoneClaudeException('limit'));
    await settle();
    expect(jsonDecode(store.state!), containsPair('onPhone', [repairId]));
  });

  test('a word written while the phone works gets its own turn', () async {
    final pc = FakePc();
    final held = heldPhone();
    final app = await cutOff(pc, held.phone);
    await app.act(say('second'));
    await settle();
    expect(held.phone.asks, hasLength(1));
    held.waits.first.complete(byClaude);
    await settle();
    expect(app.repair(repairId)!.status, Status.thinking);
    expect(held.phone.asks, hasLength(2));
    held.waits.last.complete(byClaude);
    await settle();
    pc.calls.clear();
    await back(app, pc);
    expect(pc.repairs[repairId]!.messages, hasLength(4));
    expect(pc.repairs[repairId]!.status, isNot(Status.thinking));
    expect(posts(pc), hasLength(1));
  });

  test('a delete stops the phone', () async {
    final held = heldPhone();
    final app = controller(phone: held.phone);
    await app.act(newRepair());
    await settle();
    await app.act(DeleteRepair(repairId: repairId, at: t0));
    await settle();
    expect(held.phone.cancelled, [held.phone.asks.single.id]);
    expect(app.repairs, isEmpty);
  });

  test('a pasted answer stops the phone', () async {
    final held = heldPhone();
    final app = controller(phone: held.phone);
    await app.act(newRepair());
    await settle();
    expect(await app.takeAnswer(repairId, talk), isEmpty);
    await settle();
    expect(held.phone.cancelled, hasLength(1));
    expect(app.repair(repairId)!.messages, hasLength(2));
    expect(held.phone.asks, hasLength(1));
  });

  test('a turn asked from another device stops the phone', () async {
    final pc = FakePc();
    final held = heldPhone();
    final app = await cutOff(pc, held.phone);
    pc.repairs[repairId] = app.repair(repairId)!;
    await back(app, pc);
    expect(held.phone.cancelled, hasLength(1));
    expect(app.isOnPhone(repairId), isFalse);
    expect(app.repair(repairId)!.messages, hasLength(1));
  });
}
