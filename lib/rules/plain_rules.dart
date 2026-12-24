import '../core/guide.dart';

/// One broken rule: what is wrong and [where] in the guide it is.
class RuleBreak {
  const RuleBreak(this.where, this.problem);

  final String where;
  final String problem;

  @override
  String toString() => '$where: $problem';
}

final _word = RegExp(r"[\p{L}\p{N}]+(?:'\p{L}+)?", unicode: true);
final _digit = RegExp(r'\p{N}', unicode: true);

/// The words of [text] in lower case. Codes with a digit ("T5", "837846-001")
/// and lone letters ("port C") are names, not words.
Iterable<String> wordsOf(String text) => _word
    .allMatches(text.toLowerCase().replaceAll('\u2019', "'"))
    .map((m) => m[0]!)
    .where(
      (w) => !_digit.hasMatch(w) && (w.length > 1 || w == 'a' || w == 'i'),
    );

/// Longest step, in words.
const maxStepWords = 12;

/// Words that glue two thoughts into one sentence.
const _joiners = {
  'and',
  'or',
  'but',
  'then',
  'while',
  'when',
  'if',
  'so',
  'since',
  'once',
  'as',
  'though',
  'till',
};

/// Words that cannot be the verb straight after "You".
const _notVerbs = {
  'the',
  'a',
  'an',
  'now',
  'first',
  'next',
  'just',
  'to',
  'with',
  'in',
  'on',
  'your',
  'must',
  'should',
  'can',
  'will',
  'may',
  'might',
  'could',
  'would',
  'need',
  'want',
  'try',
  'start',
  'not',
};

/// What keeps [text] from being one short subject-verb-object sentence, or
/// null. With [subjects] it must open with one of them.
String? shapeProblem(String text, {Set<String> subjects = const {}}) {
  final words = wordsOf(text).toList();
  final tokens = _word.allMatches(text).length;
  if (!text.endsWith('.')) return 'must end with a full stop';
  if (RegExp(r'[.!?;:]\s').hasMatch(text) || text.contains(';')) {
    return 'must be one sentence';
  }
  if (tokens < 3) return 'needs a subject, a verb and an object';
  if (tokens > maxStepWords) {
    return 'has $tokens words, at most $maxStepWords are allowed: split it';
  }
  if (text.contains(',')) return 'must do one thing: no comma';
  final joiner = words.where(_joiners.contains).firstOrNull;
  if (joiner != null) return 'must do one thing: "$joiner" joins two';
  if (subjects.isEmpty) return null;
  if (!subjects.contains(words.firstOrNull)) {
    return 'must start with ${subjects.map((s) => '"${s[0].toUpperCase()}${s.substring(1)}"').join(' or ')}';
  }
  if (words.length > 1 && _notVerbs.contains(words[1])) {
    return 'needs its verb right after the subject, not "${words[1]}"';
  }
  return null;
}

const _you = {'you'};
const _it = {'it', 'they', 'you'};

/// Checks a guide against the word and sentence rules. [plainWords] holds the
/// words that are both common (top 10k) and one syllable long.
class PlainRules {
  const PlainRules(this.plainWords);

  final Set<String> plainWords;

  List<RuleBreak> check(Guide guide) {
    final glossary = guide.glossary;
    final entryOf = <String, GlossaryEntry>{
      for (final e in glossary)
        for (final w in [e.word, ...e.forms]) w.toLowerCase(): e,
    };
    Set<String> hard(String text) =>
        wordsOf(text).where((w) => !plainWords.contains(w)).toSet();

    final breaks = <RuleBreak>[];
    void words(String where, String text) {
      for (final w in hard(text)) {
        if (!entryOf.containsKey(w)) {
          breaks.add(RuleBreak(where, '"$w" is hard and not in the glossary'));
        }
      }
    }

    void sentence(String where, String text, Set<String> subjects) {
      final problem = shapeProblem(text, subjects: subjects);
      if (problem != null) breaks.add(RuleBreak(where, '"$text" $problem'));
      words(where, text);
    }

    words('title', guide.title);
    sentence('cause', guide.cause, const {});
    for (final (i, s) in guide.steps.indexed) {
      sentence('step ${i + 1} text', s.text, _you);
      sentence('step ${i + 1} done', s.done, _you);
      if (s.warning.isNotEmpty) {
        sentence('step ${i + 1} warning', s.warning, _you);
      }
    }
    for (final p in guide.parts) {
      words('part "${p.what}" what', p.what);
      sentence('part "${p.what}" why', p.why, const {});
    }

    bool reaches(GlossaryEntry from, GlossaryEntry goal, Set<String> seen) =>
        hard(from.meaning)
            .map((w) => entryOf[w])
            .nonNulls
            .any(
              (next) =>
                  identical(next, goal) ||
                  (seen.add(next.word) && reaches(next, goal, seen)),
            );
    for (final e in glossary) {
      final where = 'glossary "${e.word}"';
      sentence(where, e.meaning, _it);
      if (wordsOf(e.word).length != 1) {
        breaks.add(RuleBreak(where, 'must be one single word'));
      }
      for (final f in e.forms) {
        if (!_sameStart(f, e.word)) {
          breaks.add(
            RuleBreak(where, '"$f" is no form of it: give it its own entry'),
          );
        }
      }
      if (reaches(e, e, {})) {
        breaks.add(RuleBreak(where, 'its meaning leads back to itself'));
      }
    }
    return breaks;
  }
}

bool _sameStart(String a, String b) =>
    a.length > 1 &&
    b.length > 1 &&
    a.substring(0, 2).toLowerCase() == b.substring(0, 2).toLowerCase();
