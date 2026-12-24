import 'dart:async';
import 'dart:io';

import '../core/ops.dart';
import '../core/prompt.dart';
import '../core/repair.dart';
import '../core/reply.dart';
import '../rules/plain_rules.dart';
import 'claude_cli.dart';
import 'media_prep.dart';
import 'repair_store.dart';

typedef AskClaude = Future<String> Function(
  String prompt, {
  required Directory folder,
  void Function(String doing)? onProgress,
});

/// Takes what the user did, and gives Claude its turn when it is due.
class RepairHost {
  RepairHost({
    required this.store,
    required this.ask,
    required this.prep,
    required this.rules,
    this.now = DateTime.now,
    this.fixRounds = 4,
  });

  final RepairStore store;
  final AskClaude ask;
  final MediaPrep prep;
  final PlainRules rules;
  final DateTime Function() now;

  /// How often a reply that breaks the rules goes back to Claude.
  final int fixRounds;

  final _running = <String, Future<void>>{};
  final _progress = <String, String>{};

  /// What Claude is doing on repair [id] right now.
  String progress(String id) => _progress[id] ?? '';

  /// Picks up the turns that a stop of this program cut off.
  void resume() {
    for (final r in store.all()) {
      _startTurn(r);
    }
  }

  /// Applies [op] and returns the repair after it.
  Repair? handle(RepairOp op) {
    final before = store.read(op.repairId);
    final after = op.apply(before);
    if (after == null) {
      store.delete(op.repairId);
    } else if (!identical(after, before)) {
      store.write(after);
      _startTurn(after);
    }
    return after;
  }

  /// Done when no turn is running.
  Future<void> idle() async {
    while (_running.isNotEmpty) {
      await Future.wait(_running.values.toList());
    }
  }

  void _startTurn(Repair repair) {
    if (repair.status != Status.thinking) return;
    _running[repair.id] ??= _turns(repair.id).whenComplete(() {
      _running.remove(repair.id);
      _progress.remove(repair.id);
    });
  }

  /// Runs turns until Claude has answered the newest message.
  Future<void> _turns(String id) async {
    while (true) {
      final repair = store.read(id);
      if (repair == null || repair.status != Status.thinking) return;
      Repair Function(Repair) change;
      try {
        final reply = await _turn(repair);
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
      final after = change(latest);
      final newer = latest.userMessages > repair.userMessages;
      store.write(
        newer && after.status != Status.failed
            ? after.copyWith(
                updatedAt: after.updatedAt,
                status: Status.thinking,
              )
            : after,
      );
    }
  }

  Future<Reply> _turn(Repair repair) async {
    final folder = store.folder(repair.id);
    void doing(String what) => _progress[repair.id] = what;

    final told = <String, String>{};
    for (final m in repair.messages.expand((m) => m.media)) {
      doing('Gets your files ready');
      told[m.id] = await prep.describe(m, folder);
    }
    doing('Thinks');
    var prompt = buildPrompt(
      repair,
      describe: (m) => told[m.id]!,
      today: now(),
    );
    for (var round = 0; ; round++) {
      final text = await ask(prompt, folder: folder, onProgress: doing);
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
      doing('Makes the words plain (${judged.problems.length} left)');
      prompt = fixPrompt(text, judged.problems);
    }
  }
}
