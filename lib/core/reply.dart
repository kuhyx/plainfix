import 'dart:convert';

import '../rules/plain_rules.dart';
import 'guide.dart';
import 'json_read.dart';
import 'repair.dart';

/// What Claude sent back for one turn.
sealed class Reply {
  const Reply({this.notes = ''});

  factory Reply.fromJson(Json j) {
    final notes = j.optStr('notes');
    switch (j['kind']) {
      case 'ask':
        final questions = j.objects('questions', Question.fromJson);
        if (questions.isEmpty) {
          throw const FormatException('"questions" must not be empty');
        }
        return AskReply(j.optStr('message'), questions, notes: notes);
      case 'guide':
        return GuideReply(
          Guide.fromJson(
            j['guide'] is Map
                ? (j['guide']! as Map).cast()
                : throw const FormatException('"guide" must be an object'),
          ),
          message: j.optStr('message'),
          notes: notes,
        );
      case 'stop':
        return StopReply(j.str('message'), notes: notes);
      case 'check':
        return CheckReply(
          j.str('message'),
          j.oneOf('verdict', Verdict.values),
          notes: notes,
        );
      case 'talk':
        return TalkReply(j.str('message'), notes: notes);
      case final other:
        throw FormatException(
          '"kind" must be ask, guide, stop, check or talk, got $other',
        );
    }
  }

  /// Research notes to keep for later turns; empty keeps the old ones.
  final String notes;

  /// [repair] once this reply is in. [by] names who on the phone wrote it.
  Repair applyTo(Repair repair, DateTime at, {PhoneBy? by});

  Json toJson();

  Json _json(String kind, String message, [Json more = const {}]) => {
    'kind': kind,
    'message': message,
    'notes': notes,
    ...more,
  };

  Repair _say(
    Repair repair,
    DateTime at,
    String text, {
    PhoneBy? by,
    Status? status,
    List<Question> questions = const [],
    Guide? guide,
    Set<int>? ticks,
    Map<int, String>? pictures,
    Verdict? verdict,
    int? step,
  }) => repair.copyWith(
    updatedAt: at,
    status: status ?? (repair.guide == null ? Status.asking : Status.ready),
    error: '',
    guide: guide,
    guideBy: by,
    ticks: ticks,
    pictures: pictures,
    pictureError: pictures == null ? null : '',
    notes: notes.isEmpty ? null : notes,
    messages: [
      ...repair.messages,
      if (text.isNotEmpty || questions.isNotEmpty)
        Message(
          id: 'claude-${repair.messages.length}',
          fromUser: false,
          at: at,
          text: text,
          questions: questions,
          verdict: verdict,
          step: step,
          by: by,
        ),
    ],
  );
}

/// Claude needs to know more first.
class AskReply extends Reply {
  const AskReply(this.message, this.questions, {super.notes});

  final String message;
  final List<Question> questions;

  @override
  Json toJson() => _json('ask', message, {
    'questions': [for (final q in questions) q.toJson()],
  });

  @override
  Repair applyTo(Repair repair, DateTime at, {PhoneBy? by}) => _say(
    repair,
    at,
    message,
    by: by,
    questions: questions,
    status: repair.guide == null ? Status.asking : Status.ready,
  );
}

class GuideReply extends Reply {
  const GuideReply(this.guide, {this.message = '', super.notes});

  final Guide guide;
  final String message;

  GuideReply withBrokenRules(List<String> rules) =>
      GuideReply(guide.withBrokenRules(rules), message: message, notes: notes);

  GuideReply get asGuess =>
      GuideReply(guide.asGuess, message: message, notes: notes);

  @override
  Json toJson() => _json('guide', message, {'guide': guide.toJson()});

  /// Steps done so far stay done as far as the new guide starts the same.
  /// Pictures move along with their steps.
  @override
  Repair applyTo(Repair repair, DateTime at, {PhoneBy? by}) {
    final old = repair.guide?.steps ?? const [];
    var same = 0;
    while (same < old.length &&
        same < guide.steps.length &&
        old[same].text == guide.steps[same].text) {
      same++;
    }
    return _say(
      repair,
      at,
      // An answer of the phone, and one to the small model's, leaves its mark
      // in the talk: that is how it is known to have come.
      message.isEmpty && (by != null || repair.endsSmall)
          ? 'The guide is ready.'
          : message,
      by: by,
      status: Status.ready,
      guide: guide,
      ticks: repair.ticks.where((i) => i < same).toSet(),
      pictures: _pictures(repair),
    );
  }

  /// The pictures of [repair] that still fit. Words that come up more often or
  /// less often than before may now stand for another place, such as the other
  /// arm of a pair of glasses: those steps are drawn again.
  Map<int, String>? _pictures(Repair repair) {
    final had = repair.pictures;
    if (had == null) return null;
    final before = _places(repair.guide!);
    final now = _places(guide);
    return {
      for (final MapEntry(key: text, value: from) in before.entries)
        if (now[text] case final to? when to.length == from.length)
          for (final (n, i) in from.indexed) to[n]: ?had[i],
    };
  }

  /// Where each step's text is in [guide], from 0.
  static Map<String, List<int>> _places(Guide guide) {
    final places = <String, List<int>>{};
    for (final (i, s) in guide.steps.indexed) {
      (places[s.text] ??= []).add(i);
    }
    return places;
  }
}

/// Too risky to do at home.
class StopReply extends Reply {
  const StopReply(this.message, {super.notes});

  final String message;

  @override
  Json toJson() => _json('stop', message);

  @override
  Repair applyTo(Repair repair, DateTime at, {PhoneBy? by}) =>
      _say(repair, at, message, by: by, status: Status.stopped);
}

/// Whether the user really did a step, judged from what they sent.
class CheckReply extends Reply {
  const CheckReply(this.message, this.verdict, {super.notes});

  final String message;
  final Verdict verdict;

  @override
  Json toJson() => _json('check', message, {'verdict': verdict.name});

  @override
  Repair applyTo(Repair repair, DateTime at, {PhoneBy? by}) {
    final step = repair.messages.lastWhere((m) => m.fromUser).step;
    return _say(
      repair,
      at,
      message,
      by: by,
      verdict: verdict,
      step: step,
      ticks: step == null
          ? null
          : switch (verdict) {
              Verdict.done => {...repair.ticks, step},
              Verdict.notDone => {...repair.ticks}..remove(step),
              Verdict.unsure => null,
            },
    );
  }
}

class TalkReply extends Reply {
  const TalkReply(this.message, {super.notes});

  final String message;

  @override
  Json toJson() => _json('talk', message);

  @override
  Repair applyTo(Repair repair, DateTime at, {PhoneBy? by}) => _say(
    repair,
    at,
    message,
    by: by,
    step: repair.messages.lastWhere((m) => m.fromUser).step,
  );
}

/// A judged reply: [reply] when it could be read, and what is wrong with it.
class Judged {
  const Judged(this.reply, this.problems);

  final Reply? reply;
  final List<String> problems;

  bool get isGood => problems.isEmpty;
}

/// Reads Claude's [text] and holds a guide against the word rules.
Judged judge(String text, PlainRules rules) {
  final Reply reply;
  try {
    reply = Reply.fromJson(_jsonIn(text));
  } on FormatException catch (e) {
    return Judged(null, [e.message]);
  }
  return Judged(reply, [
    if (reply is GuideReply) ...[
      for (final b in rules.check(reply.guide)) '$b',
      ...reply.guide.unlisted,
    ],
  ]);
}

final _fence = RegExp(r'```(?:json)?\s*(\{.*?\})\s*```', dotAll: true);

/// The last fenced JSON object of [text], else its outermost braces.
Json _jsonIn(String text) {
  final fenced = _fence.allMatches(text).lastOrNull?[1];
  final from = text.indexOf('{');
  final to = text.lastIndexOf('}');
  if (fenced == null && (from < 0 || to < from)) {
    throw const FormatException('the reply holds no JSON object');
  }
  try {
    return (jsonDecode(fenced ?? text.substring(from, to + 1)) as Map).cast();
  } on FormatException catch (e) {
    throw FormatException('the JSON cannot be read: ${e.message}');
  }
}
