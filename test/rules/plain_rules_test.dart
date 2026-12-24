import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../guides.dart';

void main() {
  List<String> run(Guide guide) =>
      PlainRules(plainWords).check(guide).map((b) => '$b').toList();
  List<String> meanings(List<GlossaryEntry> more) => run(
    goodGuide(
      glossary: [const GlossaryEntry('battery', 'It holds charge.'), ...more],
    ),
  );

  test('the word list holds short common words only', () {
    expect(
      plainWords,
      containsAll(['you', 'screw', 'plugged', 'wire', "don't"]),
    );
    for (final hard in ['battery', 'hinge', "isn't", 'remove', 'b', '']) {
      expect(plainWords, isNot(contains(hard)));
    }
  });

  test('words: codes and lone letters are names, curly quotes are fine', () {
    expect(wordsOf('Don\u2019t turn 2 T5 in port C, \u015bruba 837846-001'), [
      "don't",
      'turn',
      'in',
      'port',
      '\u015bruba',
    ]);
  });

  test('a guide that keeps the rules passes', () {
    expect(run(goodGuide()), isEmpty);
  });

  test('a hard word is named with its place, wherever it is', () {
    expect(run(goodGuide(title: 'Fix the laptop', glossary: const [])), [
      'title: "laptop" is hard and not in the glossary',
      'step 2 text: "battery" is hard and not in the glossary',
    ]);
  });

  test('a sentence that is not one plain act is named', () {
    final cases = {
      'You turn the screw': 'must end with a full stop',
      'You turn it. You stop.': 'must be one sentence',
      'You stop.': 'needs a subject, a verb and an object',
      'You put the lid on the top of the case with care now please.':
          'has 14 words, at most 12 are allowed: split it',
      'You turn it, you stop.': 'must do one thing: no comma',
      'You lift the lid and stop.': 'must do one thing: "and" joins two',
      'Turn the screw.': 'must start with "You"',
      'You can turn it.': 'needs its verb right after the subject, not "can"',
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      expect(shapeProblem(key, subjects: {'you'}), value, reason: key);
    }
    expect(shapeProblem('The port is bent.'), isNull);
    expect(run(goodGuide(cause: 'The port, bent.')), [
      'cause: "The port, bent." must do one thing: no comma',
    ]);
  });

  test('a meaning may use a hard word only if that word has a meaning', () {
    const laptop = GlossaryEntry('laptop', 'It has a socket.');
    expect(meanings([laptop]), [
      'glossary "laptop": "socket" is hard and not in the glossary',
    ]);
    expect(
      meanings([laptop, const GlossaryEntry('socket', 'It holds a plug.')]),
      isEmpty,
    );
  });

  test('meanings that lead back to each other are caught', () {
    expect(
      meanings(const [
        GlossaryEntry('ribbon', 'It is a cable.'),
        GlossaryEntry('cable', 'It is a ribbon.'),
        GlossaryEntry('socket', 'It holds a cable.'),
      ]),
      [
        'glossary "ribbon": its meaning leads back to itself',
        'glossary "cable": its meaning leads back to itself',
      ],
    );
  });

  test('an entry is one word, and its forms are forms of it', () {
    expect(
      meanings(const [GlossaryEntry('hard drive', 'It holds your files.')]),
      ['glossary "hard drive": must be one single word'],
    );
    expect(
      meanings(const [
        GlossaryEntry(
          'cable',
          'It is a cord.',
          forms: ['Cables', 'ribbon', 'c'],
        ),
      ]),
      [
        'glossary "cable": "ribbon" is no form of it: give it its own entry',
        'glossary "cable": "c" is no form of it: give it its own entry',
      ],
    );
  });
}
