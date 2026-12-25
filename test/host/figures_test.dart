import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/host/drawing.dart';
import 'package:plainfix/host/figures.dart';

void main() {
  const open = '<svg viewBox="0 0 400 300">';

  test('every sign Claude is told of is there', () {
    final told = {
      for (final m in RegExp(
        '#((?:hand|head)-[a-z]+)',
      ).allMatches(figuresPrompt))
        m[1]!,
    };
    expect(told, hasLength(7));
    final all = withFigures('$open</svg>');
    expect(all, startsWith('$open<defs>'));
    for (final id in told) {
      expect(all, contains('<g id="$id">'));
      expect(lostFigures('<use href="#$id"/>'), isEmpty);
    }
    expect('<g id='.allMatches(all), hasLength(told.length));
    expect(drawSystemPrompt, contains(figuresPrompt));
  });

  test('a sign may also be one that Claude made in the picture', () {
    expect(lostFigures('<g id="cup"/><use x="1" href="#cup"/>'), isEmpty);
    expect(lostFigures('<use href="#cup"/><use href="#ear"/>'), {'cup', 'ear'});
  });
}
