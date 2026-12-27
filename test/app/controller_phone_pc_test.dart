import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/core/host_client.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/host/host_server.dart';
import 'package:plainfix/host/media_prep.dart';
import 'package:plainfix/host/repair_host.dart';
import 'package:plainfix/host/repair_store.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../real_http.dart';
import '../repairs.dart';
import 'phone_support.dart';
import 'support.dart';

void main() {
  test('a turn that failed on the PC goes to the phone once', () async {
    final pc = FakePc();
    final phone = FakePhoneClaude()
      ..onAsk = (_) => throw const PhoneClaudeException('offline');
    final app = await linked(pc, null, phone);
    await app.act(newRepair());
    await settle();
    expect(phone.asks, isEmpty);
    pc.repairs[repairId] = pc.repairs[repairId]!.copyWith(
      status: Status.failed,
      updatedAt: t0,
      error: 'broke',
    );
    await app.sync();
    await settle();
    await app.sync();
    await settle();
    expect(phone.asks, hasLength(1));

    // Asked again only on a tap, and its answer goes to the PC.
    phone.onAsk = (_) => byClaude;
    app.askAgain(repairId);
    await settle();
    await app.sync();
    await settle();
    expect(pc.repairs[repairId]!.messages.last.by, PhoneBy.claude);
    expect(pc.repairs[repairId]!.status, isNot(Status.failed));
  });

  test('a failed turn that the phone holds is taken up again', () async {
    final store = MemoryStore();
    store.state = jsonEncode({
      'repairs': [aRepair(status: Status.failed).toJson()],
      'onPhone': [repairId],
      'mayRun': <String>[],
    });
    final phone = FakePhoneClaude(answer: byClaude);
    final app = controller(store: store, phone: phone);
    await app.load();
    await settle();
    expect(app.repair(repairId)!.messages.last.by, PhoneBy.claude);
  });

  test('a state file from before counts the PC as maybe at work', () async {
    final store = MemoryStore();
    store.state = jsonEncode({
      'repairs': [aRepair(status: Status.thinking).toJson()],
    });
    final phone = FakePhoneClaude(answer: byClaude);
    final app = controller(store: store, phone: phone);
    await app.load();
    await settle();
    expect(phone.asks, isEmpty);
    expect(app.waitWords(repairId), contains('may have begun'));
  });

  test('a PC too old for the answer gets it later', () async {
    final pc = FakePc();
    final held = heldPhone();
    final app = await cutOff(pc, held.phone);
    held.waits.single.complete(byClaude);
    await settle();
    pc.refuse = 'unknown op';
    await app.act(newRepair('repair-2'));
    await back(app, pc);
    expect(app.trouble, contains('scripts/install_host.sh'));
    expect(app.repair(repairId)!.messages, hasLength(2));
    pc.refuse = '';
    await app.sync();
    await settle();
    expect(app.trouble, '');
    expect(pc.repairs[repairId]!.messages, hasLength(2));
  });

  test('each way the phone fails is told and tried again in time', () {
    for (final (code, words, wait) in [
      ('limit', 'at its limit', const Duration(minutes: 30)),
      ('offline', 'no internet', const Duration(minutes: 2)),
      ('busy_update', 'away', const Duration(minutes: 1)),
      ('disconnected', 'away', const Duration(minutes: 1)),
      ('not_logged_in', 'not signed in', const Duration(minutes: 5)),
      ('not_set_up', 'not set up', const Duration(minutes: 5)),
      ('no_local_model', 'small model', const Duration(minutes: 10)),
      ('model_error', 'could not answer. Turn your PC on', null),
      ('not_allowed', 'Install the newest', null),
    ]) {
      fakeAsync((time) {
        final phone = FakePhoneClaude()
          ..onAsk = (_) => throw PhoneClaudeException(code);
        final app = controller(phone: phone, closes: false);
        unawaited(app.act(newRepair()));
        time.flushMicrotasks();
        expect(app.waitWords(repairId), contains(words), reason: code);
        final asked = phone.asks.length;
        time.elapse(wait ?? const Duration(days: 1));
        expect(phone.asks.length > asked, wait != null, reason: code);
        app.dispose();
      });
    }
  });

  test('a limit is waited out, a minute at least', () {
    for (final (resets, wait) in [
      (t0.add(const Duration(hours: 2)), const Duration(hours: 2)),
      (t0, const Duration(minutes: 1)),
    ]) {
      fakeAsync((time) {
        final phone = FakePhoneClaude()
          ..onAsk = (_) => throw PhoneClaudeException('limit', '', resets);
        final app = controller(phone: phone, closes: false);
        unawaited(app.act(newRepair()));
        time
          ..flushMicrotasks()
          ..elapse(wait - const Duration(seconds: 1));
        expect(phone.asks, hasLength(1));
        time.elapse(const Duration(seconds: 1));
        expect(phone.asks, hasLength(2));
        app.dispose();
      });
    }
  });

  test('an answer that cannot be read is told', () async {
    final phone = FakePhoneClaude(answer: const PhoneAnswer(text: 'no'));
    final app = controller(phone: phone);
    await app.act(newRepair());
    await settle();
    expect(
      app.waitWords(repairId),
      'The answer of the phone could not be read.',
    );
    expect(app.repair(repairId)!.status, Status.thinking);
  });

  useRealHttp();
  test('against the real host, the answer arrives once', () async {
    final data = Directory.systemTemp.createTempSync('plainfix-phone');
    addTearDown(() => data.deleteSync(recursive: true));
    var turns = 0;
    final host = RepairHost(
      store: RepairStore(Directory('${data.path}/repairs')),
      ask: (_, {required folder, required log, required run}) async {
        turns++;
        return talk;
      },
      prep: MediaPrep(speechModel: File('${data.path}/none')),
      rules: PlainRules(plainWords),
    );
    Future<HttpServer> listen(int port) => HostServer(
      host,
      code: 'code',
    ).listen(InternetAddress.loopbackIPv4, port);
    var server = await listen(0);
    final port = server.port;
    final phone = FakePhoneClaude(answer: byClaude);
    final client = http.Client();
    final app = AppController(
      store: MemoryStore(),
      rules: PlainRules(plainWords),
      client: client,
      phone: phone,
    );
    addTearDown(app.dispose);
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 500 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await app.sync();
      }
      expect(done(), isTrue);
    }

    await app.connect(HostAddress(Uri.parse('http://127.0.0.1:$port'), 'code'));
    await server.close(force: true);
    await app.act(newRepair());
    await until(() => app.repair(repairId)!.messages.length == 2);

    server = await listen(port);
    addTearDown(() => server.close(force: true));
    await until(() => host.store.read(repairId) != null);
    await host.idle();
    await app.sync();
    final there = host.store.read(repairId)!;
    expect(there.messages.map((m) => m.id), [
      for (final m in app.repair(repairId)!.messages) m.id,
    ]);
    expect(there.messages, hasLength(2));
    expect(turns, 0);
    expect(phone.asks, hasLength(1));
  });
}
