import '../rules/plain_rules.dart';
import 'prompt.dart';
import 'reply.dart';

/// Which Claude writes the guides, on the PC and on the phone alike.
const claudeModel = 'claude-opus-5-6';
const claudeEffort = 'high';
const turnTime = Duration(minutes: 40);

/// How often a reply that breaks the rules goes back to Claude.
const maxFixRounds = 4;

/// The small model is slow, and a reply it cannot mend in two tries stays bad.
const smallFixRounds = 2;

/// No reply could be read, not even after all tries.
class UnreadableReply implements Exception {
  const UnreadableReply(this.problem);

  final String problem;

  @override
  String toString() => 'Claude sent a reply that cannot be read: $problem';
}

/// Asks with [prompt] until the reply keeps the rules: the same on the PC and
/// on the phone. [ask] gets the number of the round, from 0. A guide of Claude's
/// that stays hard is handed over with the words that are too hard named.
///
/// When [small] says that the small model answers, it is held more tightly: it
/// may ask, talk or say stop, but it writes no guide and judges no step.
Future<Reply> askUntilGood(
  String prompt, {
  required Future<String> Function(String prompt, int round) ask,
  required PlainRules rules,
  int fixRounds = maxFixRounds,
  bool Function()? small,
  void Function(int problems, int round, int rounds)? onFix,
}) async {
  var next = prompt;
  for (var round = 0; ; round++) {
    final text = await ask(next, round);
    final bySmall = small?.call() ?? false;
    final read = judge(text, rules);
    final reply = read.reply;
    final judged = switch (reply) {
      CheckReply() when bySmall => const Judged(null, [
        'only Claude may judge a step: send a "talk"',
      ]),
      GuideReply() when bySmall => const Judged(null, [
        'only Claude may write a guide: send an "ask" or a "talk"',
      ]),
      _ => read,
    };
    if (judged.isGood) {
      return reply!;
    }
    final last = bySmall ? smallFixRounds : fixRounds;
    if (round >= last) {
      // The research is worth more than the last few words.
      if (reply is GuideReply && !bySmall) {
        return reply.withBrokenRules(judged.problems);
      }
      throw UnreadableReply(judged.problems.first);
    }
    onFix?.call(judged.problems.length, round + 1, last);
    next = fixPrompt(text, judged.problems);
  }
}
