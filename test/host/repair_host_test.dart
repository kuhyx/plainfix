import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/work.dart';
import 'package:plainfix/host/claude_cli.dart';
import 'package:plainfix/host/lasting_run.dart';
import 'package:plainfix/host/media_prep.dart';
import 'package:plainfix/host/repair_host.dart';
import 'package:plainfix/host/repair_store.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../guides.dart';
import '../repairs.dart';

void main() {
  late Directory root;
  late RepairStore store;
  late List<String> prompts;
  late List<LastingRun> runs;

  setUp(() {
    root = Directory.systemTemp.createTempSync('plainfix-host');
    store = RepairStore(Directory('${root.path}/repairs'));
    prompts = [];
    runs = [];
  });
  tearDown(() => root.deleteSync(recursive: true));

  String guide(Guide g) => jsonEncode({'kind': 'guide', 'guide': g.toJson()});
  const talk = '{"kind":"talk","message":"Yes."}';

  /// Answers each prompt with the next of [answers].
  RepairHost host(List<FutureOr<String> Function()> answers) => RepairHost(
    store: store,
    prep: MediaPrep(run: (_, _) async => ProcessResult(1, 1, '', '')),
    rules: PlainRules(plainWords),
    now: () => t0,
    fixRounds: 2,
    ask: (prompt, {required folder, required log, required run}) async {
      runs.add(run);
      prompts.add(prompt);
      log.put(StepKind.search, 'Searches');
      return answers[prompts.length - 1]();
    },
  );
  CreateRepair create() => CreateRepair(
    repairId: 'repair-1',
    at: t0,
    device: const Device(),
    text: 'Dead port',
    media: const [Media('abcd.jpg', MediaKind.photo)],
  );
  SendMessage send(String id) =>
      SendMessage(repairId: 'repair-1', at: t0, messageId: id, text: 'More');

  test('a new repair gets its guide', () async {
    late RepairHost h;
    h = host([
      () {
        expect(h.work('repair-1')!.line, 'Searches');
        return guide(goodGuide());
      },
    ]);
    expect(h.handle(create())!.status, Status.thinking);
    final log = h.work('repair-1')!;
    expect(log.line, 'Gets your files ready: photo, 1 of 1');
    await h.idle();
    expect(h.work('repair-1'), isNull);
    expect(log.steps[1].line, 'Hands it all to Claude');
    expect(prompts.single, contains('a photo, read media/abcd.jpg'));
    final repair = store.read('repair-1')!;
    expect(repair.status, Status.ready);
    expect(store.all().single.id, 'repair-1');
  });

  test('hard words go back to Claude until they are plain', () async {
    final h = host([
      () => guide(goodGuide(title: 'Remove it')),
      () => guide(goodGuide()),
    ]);
    h.handle(create());
    final log = h.work('repair-1')!;
    await h.idle();
    expect(prompts[1], contains('"remove" is hard'));
    expect(runs.map((r) => r.base.split('/').last), ['0', '1']);
    expect(
      log.steps.map((s) => s.line),
      contains('Sends hard words back to Claude: 1 left, try 1 of 2'),
    );
    expect(store.read('repair-1')!.guide!.brokenRules, isEmpty);
  });

  test('a guide that stays hard is still handed over', () async {
    final bad = guide(goodGuide(title: 'Remove it'));
    final h = host([() => bad, () => bad, () => bad]);
    h.handle(create());
    await h.idle();
    final repair = store.read('repair-1')!;
    expect(repair.status, Status.ready);
    expect(repair.guide!.brokenRules.single, contains('"remove"'));
  });

  test('replies that stay unreadable fail the turn, and retry works', () async {
    final h = host([() => 'a', () => 'b', () => 'c', () => guide(goodGuide())]);
    h.handle(create());
    await h.idle();
    final failed = store.read('repair-1')!;
    expect(failed.status, Status.failed);
    expect(failed.error, contains('cannot be read'));
    h.handle(RetryTurn(repairId: 'repair-1', at: t0));
    await h.idle();
    expect(store.read('repair-1')!.status, Status.ready);
  });

  test('a failure of Claude is shown', () async {
    final h = host([() => throw const ClaudeFailure('Your plan is used up.')]);
    h.handle(create());
    await h.idle();
    expect(store.read('repair-1')!.error, 'Your plan is used up.');
  });

  test('a message sent while Claude works gets its own turn', () async {
    final gate = Completer<String>();
    final h = host([() => gate.future, () => talk]);
    h.handle(create());
    await pumpEventQueue();
    h.handle(send('m-2'));
    gate.complete(guide(goodGuide()));
    await h.idle();
    expect(prompts, hasLength(2));
    expect(prompts[1], contains('User: More'));
    final repair = store.read('repair-1')!;
    expect(repair.status, Status.ready);
    expect(repair.messages.last.text, 'Yes.');
  });

  test('a repair deleted while Claude works stays gone', () async {
    final gate = Completer<String>();
    final h = host([() => gate.future]);
    h.handle(create());
    await pumpEventQueue();
    expect(h.handle(DeleteRepair(repairId: 'repair-1', at: t0)), isNull);
    gate.complete(talk);
    await h.idle();
    expect(store.all(), isEmpty);
    store.delete('repair-1');
  });

  test('a new host goes on with the turn of the one before it', () async {
    final before = host([() => Completer<String>().future])..handle(create());
    await pumpEventQueue();
    before.handle(send('m-2'));
    final began = runs.single.base;
    prompts.clear();

    final h = host([() => guide(goodGuide()), () => talk])..resume();
    await h.idle();
    // The run knows nothing of the newer message, so that gets a turn after it.
    expect(runs[1].base, began);
    expect(prompts[0], isNot(contains('User: More')));
    expect(prompts[1], contains('User: More'));
    final repair = store.read('repair-1')!;
    expect(repair.messages.last.text, 'Yes.');
    expect(store.job('repair-1', Job.turn).existsSync(), isFalse);
  });

  test('deleting a repair ends the run that works on it', () async {
    final h = RepairHost(
      store: store,
      prep: MediaPrep(run: (_, _) async => ProcessResult(1, 1, '', '')),
      rules: PlainRules(plainWords),
      ask: (_, {required folder, required log, required run}) async {
        runs.add(run);
        await run.start(
          'sleep',
          ['20'],
          input: '',
          folder: folder,
          environment: {'PATH': Platform.environment['PATH']!},
        );
        await run.lines.drain<void>();
        return '';
      },
    )..handle(create());
    while (runs.isEmpty || !runs.single.isAlive) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final number = File('${runs.single.base}.pid').readAsStringSync().trim();
    h.handle(DeleteRepair(repairId: 'repair-1', at: t0));
    await h.idle();
    while (Directory('/proc/$number').existsSync()) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(store.all(), isEmpty);
  });

  test('a turn cut off by a stop is picked up again', () async {
    store
      ..write(aRepair(noGuide: true, status: Status.thinking))
      ..write(aRepair(id: 'repair-2'));
    final h = host([() => guide(goodGuide())])..resume();
    await h.idle();
    expect(prompts, hasLength(1));
    expect(store.read('repair-1')!.status, Status.ready);
  });
}
