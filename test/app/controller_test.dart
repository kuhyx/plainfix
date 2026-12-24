import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/work.dart';
import 'package:plainfix/host/work_log.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../guides.dart';
import '../repairs.dart';
import 'support.dart';

void main() {
  CreateRepair create({String id = 'repair-1', List<Media> media = const []}) =>
      CreateRepair(
        repairId: id,
        at: t0,
        device: const Device(name: 'Fan'),
        text: 'Loud',
        media: media,
      );
  final delete = DeleteRepair(repairId: 'repair-1', at: t0);
  final bytes = Uint8List.fromList([1, 2]);

  /// An app linked to [pc].
  Future<AppController> linked(FakePc pc, [MemoryStore? store]) async {
    final app = controller(pc: pc, store: store);
    await app.connect(FakePc.address);
    return app;
  }

  test('all is still there after a restart', () async {
    final store = MemoryStore();
    final app = controller(store: store);
    await app.load();
    await app.act(create());
    await app.addLocal(aRepair(id: 'repair-2'));
    await app.dangersRead(aRepair(id: 'repair-2'));

    final again = controller(store: store);
    await again.load();
    expect(again.repairs, hasLength(2));
    expect(again.byHand('repair-2'), isTrue);
    expect(again.mustReadDangers(aRepair(id: 'repair-2')), isFalse);
    expect(again.mustReadDangers(aRepair()), isTrue);
  });

  test('files of a kind Claude cannot take are left out', () async {
    final store = MemoryStore();
    final kept = await controller(store: store).keep([
      (name: 'IMG 1.JPG', bytes: bytes),
      (name: 'notes.pdf', bytes: bytes),
      (name: 'clip.mp4', bytes: bytes),
    ]);
    expect(kept.map((m) => m.kind), [MediaKind.photo, MediaKind.video]);
    expect(isSafeMediaId(kept.first.id), isTrue);
    expect(store.files.keys, kept.map((m) => m.id));
  });

  test('what the user does goes to the PC, files first', () async {
    final pc = FakePc();
    final store = MemoryStore();
    final app = await linked(pc, store);
    final media = await app.keep([(name: 'a.jpg', bytes: bytes)]);
    pc.calls.clear();
    await app.act(create(media: media));
    await settle();
    expect(pc.calls, [
      'GET media/repair-1',
      'PUT media/repair-1/${media.single.id}',
      'POST ops',
      'GET repairs',
    ]);
    expect(pc.repairs.keys, ['repair-1']);
    expect(app.byHand('repair-1'), isFalse);

    await app.act(delete);
    await settle();
    expect(app.repairs, isEmpty);
    expect(pc.repairs, isEmpty);
    expect(store.files, isEmpty);
  });

  test('doing the same thing twice sends it once', () async {
    final pc = FakePc();
    final app = await linked(pc);
    await app.act(create());
    await settle();
    pc.calls.clear();
    await app.act(create());
    await settle();
    expect(pc.calls, isEmpty);
  });

  test('Claude\'s work on the PC shows up here', () async {
    final pc = FakePc();
    final app = await linked(pc);
    pc.repairs['repair-1'] = aRepair(noGuide: true, status: Status.thinking);
    pc.progress['repair-1'] = 'Searches: fan';
    await app.sync();
    expect(app.repair('repair-1')!.status, Status.thinking);
    expect(app.stage('repair-1'), 'Searches: fan');
    pc.repairs['repair-1'] = aRepair();
    await app.sync();
    expect(app.repair('repair-1')!.guide, isNotNull);
    expect(app.stage('none'), contains('Asks your PC how far it is'));
  });

  test('says that files are still on their way to the PC', () async {
    final pc = FakePc();
    final app = await linked(pc);
    final stages = <String>[];
    pc
      ..onFile = (() async => stages.add(app.stage('repair-1')))
      ..onOp = () async {
        stages.add(app.stage('repair-1'));
        await app.watch('repair-1'); // Nothing to ask before the PC has it.
        expect(app.isSending, isFalse);
      };
    final media = await app.keep([
      (name: 'a.jpg', bytes: Uint8List(1700000)),
      (name: 'b.jpg', bytes: bytes),
    ]);
    await app.act(create(media: media));
    await settle();
    expect(stages, [
      'Sends file 1 of 2 to your PC (1.7 MB)',
      'Sends file 2 of 2 to your PC (0.0 MB)',
      'Waits to go to your PC',
    ]);
    expect(pc.calls.where((c) => c.contains('work')), isEmpty);
  });

  test('stays awake while something waits, but not for ever', () {
    fakeAsync((time) {
      final pc = FakePc();
      final asked = <bool>[];
      final app = AppController(
        store: MemoryStore(),
        rules: PlainRules(plainWords),
        client: pc.client,
        stayAwake: ({required on}) async => asked.add(on),
      );
      // The phone may be awake already: an update starts the app like that.
      unawaited(app.load());
      time.flushMicrotasks();
      expect(asked, [false]);
      unawaited(app.connect(FakePc.address));
      time.flushMicrotasks();
      expect(asked, isNot(contains(true)));

      pc.down = true;
      unawaited(app.act(create()));
      time.flushMicrotasks();
      expect(asked.last, isTrue);
      time.elapse(const Duration(minutes: 20));
      expect(asked.last, isFalse);

      // The PC is back: a file on its way must not wait for the user.
      pc.down = false;
      asked.clear();
      unawaited(
        app.act(
          SendMessage(
            repairId: 'repair-1',
            at: t0,
            messageId: 'm-2',
            text: 'More',
            media: const [Media('abcd.jpg', MediaKind.photo)],
          ),
        ),
      );
      time.elapse(const Duration(seconds: 20));
      expect(asked, contains(true));
      expect(asked.last, isFalse);

      pc.down = true;
      unawaited(app.act(create(id: 'repair-2')));
      time.flushMicrotasks();
      expect(asked.last, isTrue);
      unawaited(app.disconnect());
      expect(asked.last, isFalse);
      app.dispose();
    });
  });

  test('sends only the files the PC lacks', () async {
    final pc = FakePc();
    final app = await linked(pc);
    final media = await app.keep([
      (name: 'a.jpg', bytes: bytes),
      (name: 'b.jpg', bytes: bytes),
    ]);
    // The PC took it, but its "done" never came back.
    pc.files[media.first.id] = bytes;
    await app.act(create(media: media));
    await settle();
    expect(pc.calls.where((c) => c.startsWith('PUT')), [
      'PUT media/repair-1/${media.last.id}',
    ]);
    expect(pc.repairs.keys, ['repair-1']);
  });

  test('takes in Claude\'s work bit by bit, then the reply', () async {
    final pc = FakePc();
    final app = await linked(pc);
    pc.repairs['repair-1'] = aRepair(noGuide: true, status: Status.thinking);
    await app.sync();
    await app.watch('repair-1');
    expect(app.work('repair-1'), isNull);

    final log = pc.work['repair-1'] = WorkLog(() => t0);
    log.put(StepKind.think, 'Thinks');
    await app.watch('repair-1');
    log
      ..put(StepKind.think, 'Thinks', text: 'Hm.', grows: true)
      ..put(StepKind.search, 'Searches: fan');
    await app.watch('repair-1');
    expect(app.work('repair-1')!.steps.map((s) => s.text), ['Hm.', '']);
    expect(app.stage('repair-1'), 'Searches: fan');

    // A net that drops for a moment takes nothing away.
    pc.down = true;
    await app.watch('repair-1');
    expect(app.stage('repair-1'), 'Searches: fan');
    pc.down = false;

    // The list of repairs moves on too, when nobody watches this one.
    log.put(StepKind.read, 'Reads ifixit.com');
    await app.sync();
    expect(app.stage('repair-1'), 'Reads ifixit.com');

    pc.work.clear();
    pc.repairs['repair-1'] = aRepair();
    await app.watch('repair-1');
    await settle();
    expect(app.work('repair-1'), isNull);
    expect(app.repair('repair-1')!.status, Status.ready);
    await app.disconnect();
    await app.watch('repair-1');
  });

  test('a new turn does not start with the steps of the last one', () async {
    final pc = FakePc();
    final app = await linked(pc);
    pc.repairs['repair-1'] = aRepair(noGuide: true, status: Status.thinking);
    pc.work['repair-1'] = WorkLog(() => t0)..put(StepKind.think, 'Thinks');
    await app.sync();
    await app.watch('repair-1');
    expect(app.work('repair-1'), isNotNull);
    pc.work.clear();
    pc.repairs['repair-1'] = aRepair();
    await app.sync();
    expect(app.work('repair-1'), isNull);
  });

  test('with the PC down, work waits and is sent later', () async {
    final pc = FakePc()..repairs['repair-1'] = aRepair();
    final app = await linked(pc);
    pc.down = true;
    await app.act(
      SetTick(
        repairId: 'repair-1',
        at: t0,
        step: 0,
        stepText: goodGuide().steps.first.text,
        done: true,
      ),
    );
    await settle();
    expect(app.repair('repair-1')!.ticks, {0});
    expect(app.trouble, 'Your PC does not answer.');
    pc.down = false;
    await app.sync();
    expect(app.trouble, '');
    expect(pc.repairs['repair-1']!.ticks, {0});
  });

  test('what the user does during a sync is kept on top', () async {
    final pc = FakePc()..repairs['repair-1'] = aRepair();
    final app = await linked(pc);
    SetTick tick(int step) => SetTick(
      repairId: 'repair-1',
      at: t0,
      step: step,
      stepText: goodGuide().steps[step].text,
      done: true,
    );
    // The second tick comes after the outbox was emptied, before the list is
    // in: hold the last call by adding it when the PC takes the first.
    pc.onOp = () async {
      pc.onOp = null;
      await app.act(tick(1));
    };
    await app.act(tick(0));
    await settle();
    expect(app.repair('repair-1')!.ticks, {0, 1});
    expect(pc.repairs['repair-1']!.ticks, {0, 1});
  });

  test('a thing the PC refuses is told and not sent again', () async {
    final pc = FakePc();
    final app = await linked(pc);
    pc.refuse = 'bad op';
    await app.act(create());
    await settle();
    expect(app.trouble, 'Your PC refused something you did: bad op');
    expect(
      app.byHand('repair-1'),
      isTrue,
      reason: 'the PC does not know it, so it lives on here',
    );
  });

  test('a repair the PC lost is not lost here', () async {
    final pc = FakePc()..repairs['repair-1'] = aRepair();
    final app = await linked(pc);
    pc.repairs.clear();
    await app.sync();
    expect(app.repair('repair-1'), isNotNull);
    expect(app.byHand('repair-1'), isTrue);
    pc.repairs['repair-1'] = aRepair(ticks: {0});
    await app.sync();
    expect(app.repair('repair-1')!.ticks, isEmpty, reason: 'this one is ours');
  });

  test('linking fails when the PC says no, and unlinking stops it', () async {
    final pc = FakePc()..answerWith = 401;
    final app = controller(pc: pc);
    await expectLater(app.connect(FakePc.address), throwsException);
    expect(app.host, isNull);
    pc.answerWith = null;
    await app.connect(FakePc.address);
    expect(app.host, isNotNull);
    await app.disconnect();
    expect(app.host, isNull);
    pc.calls.clear();
    await app.sync();
    expect(pc.calls, isEmpty);
  });

  group('by hand', () {
    String guide(String title) => jsonEncode({
      'kind': 'guide',
      'guide': goodGuide(title: title).toJson(),
    });

    test(
      'the text for Claude holds the rules, the talk and the files',
      () async {
        final app = controller();
        const media = [
          Media('abcd.jpg', MediaKind.photo),
          Media('abce.mp4', MediaKind.video),
        ];
        await app.act(create(media: media));
        final text = app.handPrompt(app.repair('repair-1')!);
        expect(text, contains('THE WORD RULES'));
        expect(text, contains('photo 1, added to this chat'));
        expect(text, contains('video 2, added to this chat'));
      },
    );

    test('an answer is checked before it is used', () async {
      final app = controller();
      await app.act(create());
      expect(await app.takeAnswer('repair-1', 'hm'), hasLength(1));
      expect(await app.takeAnswer('repair-1', 'hm', anyway: true), isNotEmpty);
      final hard = guide('Remove it');
      expect(await app.takeAnswer('repair-1', hard), hasLength(1));
      expect(app.repair('repair-1')!.guide, isNull);
      expect(await app.takeAnswer('repair-1', hard, anyway: true), isEmpty);
      expect(app.repair('repair-1')!.guide!.brokenRules, hasLength(1));
      expect(
        await app.takeAnswer('repair-1', guide('Fix it'), anyway: true),
        isEmpty,
      );
      expect(app.repair('repair-1')!.guide!.brokenRules, isEmpty);
    });

    test('an answered repair stays here when a PC is linked later', () async {
      final pc = FakePc();
      final app = controller(pc: pc);
      await app.act(create());
      await app.takeAnswer('repair-1', '{"kind":"talk","message":"x"}');
      await app.connect(FakePc.address);
      expect(pc.repairs, isEmpty);
      expect(app.byHand('repair-1'), isTrue);
      await app.act(delete);
      expect(app.repairs, isEmpty);
    });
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

  test('the defaults use the real clock, chance and network', () {
    final app = AppController(store: MemoryStore(), rules: controller().rules);
    addTearDown(app.dispose);
    expect(app.newId(), isNot(app.newId()));
    expect(isSafeId(app.newId()), isTrue);
  });
}
