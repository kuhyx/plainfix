/// A hard word and what it means, in plain words.
class GlossaryEntry {
  const GlossaryEntry(this.word, this.meaning, {this.forms = const []});

  final String word;
  final String meaning;

  /// Other forms of [word] that this entry also covers, such as plurals.
  final List<String> forms;
}

enum BreakKind { undefinedInStep, undefinedInMeaning, circularMeaning }

/// One broken rule: [word] at [where] (a step number or a glossary word).
class RuleBreak {
  const RuleBreak(this.kind, this.word, this.where);

  final BreakKind kind;
  final String word;
  final String where;

  @override
  String toString() => '${kind.name}: "$word" in $where';
}

final _word = RegExp(r"[a-z]+(?:'[a-z]+)?");

/// The words of [text], in lower case. Numbers are not words.
Iterable<String> wordsOf(String text) => _word
    .allMatches(text.toLowerCase().replaceAll('\u2019', "'"))
    .map((m) => m[0]!);

/// Checks a guide against the word rules. [plainWords] holds the words that
/// are both common (top 10k) and one syllable long.
class PlainRules {
  const PlainRules(this.plainWords);

  final Set<String> plainWords;

  List<RuleBreak> check(List<String> steps, List<GlossaryEntry> glossary) {
    final entryOf = <String, GlossaryEntry>{
      for (final e in glossary)
        for (final w in [e.word, ...e.forms]) w.toLowerCase(): e,
    };
    Set<String> hard(String text) =>
        wordsOf(text).where((w) => !plainWords.contains(w)).toSet();

    final breaks = <RuleBreak>[
      for (final (i, step) in steps.indexed)
        for (final w in hard(step))
          if (!entryOf.containsKey(w))
            RuleBreak(BreakKind.undefinedInStep, w, 'step ${i + 1}'),
      for (final e in glossary)
        for (final w in hard(e.meaning))
          if (!entryOf.containsKey(w))
            RuleBreak(BreakKind.undefinedInMeaning, w, e.word),
    ];

    bool reaches(GlossaryEntry from, GlossaryEntry goal, Set<String> seen) =>
        hard(from.meaning).map((w) => entryOf[w]).nonNulls.any(
              (next) =>
                  identical(next, goal) ||
                  (seen.add(next.word) && reaches(next, goal, seen)),
            );
    for (final e in glossary) {
      if (reaches(e, e, {})) {
        breaks.add(RuleBreak(BreakKind.circularMeaning, e.word, e.word));
      }
    }
    return breaks;
  }
}
