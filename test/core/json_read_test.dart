import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/json_read.dart';

void main() {
  Matcher says(String part) => throwsA(
    isA<FormatException>().having((e) => e.message, 'message', contains(part)),
  );

  const Json j = {
    'text': ' hi ',
    'blank': ' ',
    'whole': 3,
    'part': 1.5,
    'yes': true,
    'level': 'sure',
    'list': ['a', 'b'],
    'maps': [
      {'x': 1},
    ],
  };

  test('a required text is trimmed and must not be blank', () {
    expect(j.str('text'), 'hi');
    expect(() => j.str('blank'), says('"blank" must be a text'));
    expect(() => j.str('whole'), says('"whole" must be a text, got 3'));
  });

  test('an optional text may be absent but not of another type', () {
    expect(j.optStr('none'), '');
    expect(j.optStr('text'), 'hi');
    expect(() => j.optStr('whole'), says('"whole" must be a text or null'));
  });

  test('numbers', () {
    expect(j.optInt('whole'), 3);
    expect(j.optInt('none'), isNull);
    expect(() => j.optInt('part'), says('whole number'));
    expect(j.optNum('whole'), 3.0);
    expect(j.optNum('none'), isNull);
    expect(() => j.optNum('text'), says('a number or null'));
  });

  test('only a real true counts as set', () {
    expect(j.flag('yes'), isTrue);
    expect(j.flag('none'), isFalse);
    expect(j.flag('text'), isFalse);
  });

  test('a choice names all it could be', () {
    expect(j.oneOf('level', Sureness.values), Sureness.sure);
    expect(
      () => j.oneOf('text', Sureness.values),
      says('one of sure, likely, guess'),
    );
  });

  test('lists', () {
    expect(j.items('none'), isEmpty);
    expect(j.strings('list'), ['a', 'b']);
    expect(j.objects('maps', (m) => m['x']), [1]);
    expect(() => j.items('text'), says('"text" must be a list'));
    expect(() => j.strings('maps'), says('a list of texts'));
    expect(() => j.objects('list', (m) => m), says('a list of objects'));
  });
}
