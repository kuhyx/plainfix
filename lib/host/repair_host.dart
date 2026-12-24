import 'dart:async';
import 'dart:io';

import '../core/ops.dart';
import '../core/prompt.dart';
import '../core/repair.dart';
import '../core/reply.dart';
import '../core/work.dart';
import '../rules/plain_rules.dart';
import 'claude_cli.dart';
import 'lasting_run.dart';
import 'media_prep.dart';
import 'repair_store.dart';
import 'step_drawer.dart';
import 'work_log.dart';

typedef AskClaude = Future<String> Function(
  String prompt, {
  required Directory folder,
  required WorkLog log,
  required LastingRun run,
});

/// Takes what the user did, and gives Claude its turn when it is due.
class RepairHost {
  RepairHost({
    required this.store,
    required this.ask,
    required this.prep,
    required this.rules,
    AskClaude? draw,
    this.now = DateTime.now,
    this.fixRounds = 4,
  }) : _drawer = draw == null
           ? null
           : StepDrawer(store: store, ask: draw, prep: prep, now: now);

  final RepairStore store;
  final AskClaude ask;
  final MediaPrep prep;
  final PlainRules rules;
  final DateTime Function() now;

  /// How often a reply that breaks the rules goes back to Claude.
  final int fixRounds;

  /// Null when nobody draws.
  final StepDrawer? _drawer;

  final _running = <String, Future<void>>{};
  final _work = <String, WorkLog>{};

  /// What was done in the turn that runs on repair [id]; null when none does.
  WorkLog? work(String id) => _work[id];

  /// Goes on with the turns and the pictures this program left off at.
  void resume() {
    for (final r in store.all()) {
      _start(r);
    }
  }

  /// Applies [op] and returns the repair after it.
  Repair? handle(RepairOp op) {
    final before = store.read(op.repairId);
    final after = op.apply(before);
    if (after == null) {
      for (var round = 0; round <= fixRounds; round++) {
        _run(op.repairId, round).kill();
      }
      _drawer?.kill(op.repairId);
      store.delete(op.repairId);
    } else if (!identical(after, before)) {
      store.write(after);
      _start(after);
    }
    return after;
  }

  /// Done when no turn is running and nothing is drawn.
  Future<void> idle() async {
    while (_running.isNotEmpty) {
      await Future.wait(_running.values.toList());
    }
    await _drawer?.idle();
  }

  void _start(Repair repair) {
    _drawer?.start(repair);
    if (repair.status != Status.thinking) return;
    _running[repair.id] ??= _turns(repair.id).whenComplete(() {
      _running.remove(repair.id);
      _work.remove(repair.id);
    });
  }

  LastingRun _run(String id, int round) =>
      LastingRun('${store.job(id, Job.turn).path}/$round');

  /// Runs turns until Claude has answered the newest message.
  Future<void> _turns(String id) async {
    while (true) {
      var repair = store.jobStart(id, Job.turn);
      if (repair == null) {
        repair = store.read(id);
        if (repair == null || repair.status != Status.thinking) return;
        store.beginJob(repair, Job.turn);
      }
      final log = _work[id] = WorkLog(
        now,
        File('${store.job(id, Job.turn).path}/times'),
      );
      Repair Function(Repair) change;
      try {
        final reply = await _turn(repair, log);
        change = (latest) => reply.applyTo(latest, now().toUtc());
      } on Exception catch (e) {
        change = (latest) => latest.copyWith(
          updatedAt: now().toUtc(),
          status: Status.failed,
          error: '$e',
        );
      }
      // The user may have ticked, written or deleted while Claude worked.
      final latest = store.read(id);
      if (latest == null) return;
      store.endJob(id, Job.turn);
      final after = change(latest);
      final newer = latest.userMessages > repair.userMessages;
      final next = newer && after.status != Status.failed
          ? after.copyWith(updatedAt: after.updatedAt, status: Status.thinking)
          : after;
      store.write(next);
      _drawer?.start(next);
    }
  }

  /// One turn. A host that goes on with it comes by the same rounds, and finds
  /// their runs done or still going.
  Future<Reply> _turn(Repair repair, WorkLog log) async {
    final folder = store.folder(repair.id);
    void doing(String what) => log.put(StepKind.stage, what);

    final told = <String, String>{};
    final media = [...repair.messages.expand((m) => m.media)];
    for (final (i, m) in media.indexed) {
      doing(
        'Gets your files ready: ${m.kind.name}, ${i + 1} of ${media.length}',
      );
      told[m.id] = await prep.describe(m, folder);
    }
    doing('Hands it all to Claude');
    var prompt = buildPrompt(
      repair,
      describe: (m) => told[m.id]!,
      today: now(),
    );
    for (var round = 0; ; round++) {
      final text = await ask(
        prompt,
        folder: folder,
        log: log,
        run: _run(repair.id, round),
      );
      final judged = judge(text, rules);
      final reply = judged.reply;
      if (judged.isGood) return reply!;
      if (round == fixRounds) {
        // The research is worth more than the last few words: hand the guide
        // over and name the words that are still too hard.
        if (reply is GuideReply) return reply.withBrokenRules(judged.problems);
        throw ClaudeFailure(
          'Claude sent a reply that cannot be read: ${judged.problems.first}',
        );
      }
      doing(
        'Sends hard words back to Claude: ${judged.problems.length} left, '
        'try ${round + 1} of $fixRounds',
      );
      prompt = fixPrompt(text, judged.problems);
    }
  }
}
