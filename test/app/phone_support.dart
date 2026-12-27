import 'dart:async';

import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';

import '../repairs.dart';
import 'support.dart';

const talk = '{"kind":"talk","message":"Yes."}';
const byClaude = PhoneAnswer(text: talk);
const bySmall = PhoneAnswer(text: talk, engine: 'local');
const repairId = 'repair-1';

CreateRepair newRepair([String id = repairId]) => CreateRepair(
  repairId: id,
  at: t0,
  device: const Device(name: 'Fan'),
  text: 'Loud',
);

SendMessage say(String messageId) =>
    SendMessage(repairId: repairId, at: t0, messageId: messageId, text: 'And?');

/// A phone whose answer the test gives when it wants to.
({FakePhoneClaude phone, List<Completer<PhoneAnswer>> waits}) heldPhone() {
  final waits = <Completer<PhoneAnswer>>[];
  final phone = FakePhoneClaude();
  phone.onAsk = (_) {
    waits.add(Completer<PhoneAnswer>());
    return waits.last.future;
  };
  return (phone: phone, waits: waits);
}

/// An app linked to a PC that is off now, with one new repair.
Future<AppController> cutOff(
  FakePc pc,
  PhoneClaude phone, [
  MemoryStore? store,
]) async {
  final app = await linked(pc, store, phone);
  pc.down = true;
  await app.act(newRepair());
  await settle();
  await app.sync();
  await settle();
  return app;
}

Future<void> back(AppController app, FakePc pc) async {
  pc.down = false;
  await app.sync();
  await settle();
}

Iterable<String> posts(FakePc pc) => pc.calls.where((c) => c == 'POST ops');
