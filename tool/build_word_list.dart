// Builds lib/rules/plain_words.dart: words that are both common and one
// syllable long.
//
//   dart run tool/build_word_list.dart <cmudict.dict> <en_50k.txt> [folder]
//
// Sources:
//   https://github.com/cmusphinx/cmudict            how words sound
//   https://github.com/hermitdave/FrequencyWords    how common words are
import 'dart:io';

const commonCount = 10000;

final _letters = RegExp(r'^[a-z]+$');
final _vowel = RegExp(r'\d$');

/// Words the dictionary can say in one syllable. A word with several sounds
/// ("fire", "wire") counts when one of them is that short.
Set<String> oneSyllableWords(Iterable<String> cmudict) {
  final out = <String>{};
  for (final line in cmudict) {
    final parts = line.split('#').first.trim().split(RegExp(r'\s+'));
    if (parts.skip(1).where(_vowel.hasMatch).length == 1) {
      out.add(parts.first.replaceFirst(RegExp(r'\(\d+\)$'), ''));
    }
  }
  return out;
}

/// The [count] most used words of a "word uses" list, most used first.
Set<String> commonWords(
  Iterable<String> frequency, [
  int count = commonCount,
]) => frequency
    .map((line) => line.split(' ').first)
    .where(_letters.hasMatch)
    .take(count)
    .toSet();

/// Common words of one syllable, their one-syllable -s and -ed forms, and
/// short forms such as "don't" and "it's".
List<String> plainWords(Set<String> common, Set<String> oneSyllable) {
  const sCarriers = {
    'it',
    'that',
    'what',
    'who',
    'he',
    'she',
    'here',
    'there',
    'let',
    'where',
    'how',
  };
  bool isPlain(String w) {
    if (!oneSyllable.contains(w)) return false;
    final short = RegExp(r"^([a-z]+)'(t|s|ll|re|ve|d|m)$").firstMatch(w);
    if (short != null) {
      final base = short[1]!;
      return switch (short[2]) {
        's' => sCarriers.contains(base),
        't' =>
          common.contains(base) ||
              common.contains('${base}n') ||
              common.contains(base.replaceFirst(RegExp(r'n$'), '')),
        _ => common.contains(base),
      };
    }
    if (!_letters.hasMatch(w)) return false;
    if (w.length == 1) return w == 'a' || w == 'i';
    if (common.contains(w)) return true;
    bool isBase(String base) =>
        base.length > 1 && common.contains(base) && oneSyllable.contains(base);
    if (w.endsWith('s')) return isBase(w.substring(0, w.length - 1));
    if (!w.endsWith('ed')) return false;
    final stem = w.substring(0, w.length - 2);
    return isBase(stem) ||
        isBase('${stem}e') ||
        // "clipped", "plugged": the last letter doubles.
        (RegExp(r'(.)\1$').hasMatch(stem) &&
            isBase(stem.substring(0, stem.length - 1)));
  }

  return oneSyllable.where(isPlain).toList()..sort();
}

const _notice = """
// Made by tool/build_word_list.dart. Do not edit by hand.
//
// This list is NOT under the MIT license of the rest of the repo. It is
// derived from FrequencyWords (CC BY-SA 4.0) and shared under the same
// license, and from the CMU Pronouncing Dictionary (BSD style). Both notices:
// DOCS-third-party.md.
""";

/// The Dart files that hold [words], by name: parts of at most [linesPerFile]
/// lines, so that each stays small enough to read whole, and one that joins them.
Map<String, String> dartSources(List<String> words, {int linesPerFile = 150}) {
  final lines = <String>[''];
  for (final w in words) {
    if (lines.last.length + w.length + 1 > 78) lines.add('');
    lines.last = lines.last.isEmpty ? w : '${lines.last} $w';
  }
  final parts = [
    for (var i = 0; i < lines.length; i += linesPerFile)
      lines.skip(i).take(linesPerFile).join('\n'),
  ];
  return {
    for (final (i, part) in parts.indexed)
      'plain_words_${i + 1}.dart':
          '$_notice\nconst plainWords${i + 1} = """\n$part""";\n',
    'plain_words.dart': [
      _notice,
      for (var i = 1; i <= parts.length; i++) "import 'plain_words_$i.dart';",
      '',
      '/// ${words.length} words that are common (top $commonCount) and one syllable long.',
      'final Set<String> plainWords = [',
      for (var i = 1; i <= parts.length; i++) '  plainWords$i,',
      "].expand((part) => part.split(RegExp(r'\\s+'))).toSet();",
      '',
    ].join('\n'),
  };
}

void main(List<String> args) {
  final words = plainWords(
    commonWords(File(args[1]).readAsLinesSync()),
    oneSyllableWords(File(args[0]).readAsLinesSync()),
  );
  final out = args.length > 2 ? args[2] : 'lib/rules';
  for (final MapEntry(:key, :value) in dartSources(words).entries) {
    File('$out/$key').writeAsStringSync(value);
  }
  stdout.writeln('${words.length} words');
}
