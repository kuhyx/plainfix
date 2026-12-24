import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/rules/plain_rules.dart';

void main() {
  const rules = PlainRules({
    'you', 'turn', 'the', 'screw', 'lift', 'out', 'a', 'part', 'that',
    'holds', 'charge', "don't", 'it', 'has',
  });
  List<String> run(List<String> steps, [List<GlossaryEntry> g = const []]) =>
      rules.check(steps, g).map((b) => '$b').toList();

  test('plain steps pass; case, numbers and curly quotes are fine', () {
    expect(run(['You turn the 2 screw.', 'You don\u2019t lift it.']), isEmpty);
  });

  test('a hard word with no meaning is named with its step', () {
    expect(run(['You turn it.', 'You lift out the battery.']),
        ['undefinedInStep: "battery" in step 2']);
  });

  test('a glossary entry covers the word and its forms', () {
    const g = [
      GlossaryEntry('Battery', 'a part that holds charge', forms: ['batteries']),
    ];
    expect(run(['You lift the battery.', 'You lift the batteries.'], g), isEmpty);
  });

  test('a meaning may use a hard word only if that word has a meaning', () {
    const laptop = GlossaryEntry('laptop', 'it has a battery');
    expect(run([], [laptop]), ['undefinedInMeaning: "battery" in laptop']);
    expect(run([], [laptop, const GlossaryEntry('battery', 'it holds charge')]),
        isEmpty);
  });

  test('meanings that lead back to each other are caught', () {
    const g = [
      GlossaryEntry('ribbon', 'a cable'),
      GlossaryEntry('cable', 'a ribbon'),
      GlossaryEntry('socket', 'it holds a cable'),
    ];
    expect(run([], g), [
      'circularMeaning: "ribbon" in ribbon',
      'circularMeaning: "cable" in cable',
    ]);
  });
}
