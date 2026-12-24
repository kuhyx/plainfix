import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/app/sample.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

void main() {
  test('the sample guide keeps every word rule', () {
    expect(PlainRules(plainWords).check(sampleGuide), isEmpty);
  });

  test('the sample guide lists all that its steps use', () {
    expect(sampleGuide.unlisted, isEmpty);
    expect(sampleGuide.steps.expand((s) => s.uses), isNotEmpty);
  });
}
