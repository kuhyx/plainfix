import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/host/drawing.dart';

import '../guides.dart';
import '../repairs.dart';

void main() {
  String svg(String inside, {int step = 1, String box = '0 0 400 300'}) =>
      '<svg xmlns="http://www.w3.org/2000/svg" data-step="$step" '
      'viewBox="$box">$inside</svg>';

  test('Claude gets the thing, all steps, and which ones to draw', () {
    final text = drawPrompt(
      aRepair(),
      [1],
      photos: ['a photo, read view/abcd.jpg'],
      earlier: {0: svg('<g/>')},
    );
    expect(text, contains('Laptop'));
    expect(text, contains('What is wrong: The port is bent.'));
    expect(text, contains('- a photo, read view/abcd.jpg'));
    expect(text, contains('- battery: It holds charge.'));
    expect(text, contains('- new port: HP 837846-001'));
    expect(
      text,
      contains(
        '1. You turn the screw. Worked when: You see the screw move.\n'
        '2. You lift the battery. Worked when: You hold it. '
        'Care: You do not bend it. With: new port',
      ),
    );
    expect(text, contains('EARLIER PICTURES OF THIS GUIDE\n${svg('<g/>')}'));
    expect(text, endsWith('Draw the pictures of these steps: 2.'));
  });

  test('the first pictures have no earlier ones', () {
    const steps = [GuideStep('You wash it.', done: 'It is dry.')];
    final text = drawPrompt(
      aRepair(guide: goodGuide(steps: steps)),
      [0],
      photos: [],
      earlier: {},
    );
    expect(text, contains('1. You wash it. Worked when: It is dry.\n'));
    expect(text, isNot(contains('EARLIER')));
  });

  test('Claude looks at what it drew, and hears what is wrong', () {
    final drawn = {1: (file: 'draw/step-2-0.png', svg: svg('<g/>', step: 2))};
    final text = lookPrompt('ASK', drawn, ['Step 1: no picture']);
    expect(text, startsWith('ASK\n'));
    expect(text, contains('Step 2, read draw/step-2-0.png to see it:\n<svg'));
    expect(text, contains('FAULTS\n- Step 1: no picture'));
    expect(lookPrompt('ASK', drawn, []), isNot(contains('FAULTS')));
  });

  test('finds each picture by the number of its step', () {
    final one = svg('<g>\n</g>');
    final two = svg('<path d="M0 0"/>', step: 12);
    expect(picturesIn('Here:\n$one\nand $two.'), {0: one, 11: two});
    expect(picturesIn('good.'), isEmpty);
    expect(picturesIn('<svg viewBox="0 0 1 1"></svg>'), isEmpty);
  });

  test('takes plain shapes only', () {
    for (final fine in [
      '<g id="a"><circle r="4"/></g><use href="#a"/>',
      '<use href="#hand-point" transform="scale(-1 1)"/>',
      '<!-- the <b>lens</b> --><rect fill="url(#g)"/><path fill=\'url("#g")\'/>',
      '<defs><linearGradient id="g"><stop offset="0"/></linearGradient></defs>',
    ]) {
      expect(faultOf(svg(fine)), isNull, reason: fine);
    }
    for (final (bad, why) in [
      ('<text>1</text><text>2</text>', 'it uses <text>'),
      ('<script/><image/>', 'it uses <script>, <image>'),
      ('<![CDATA[x]]>', 'it uses'),
      ('<use href="other.svg#a"/>', 'links to something outside'),
      ('<use xlink:href=\'file:///etc/passwd\'/>', 'links to something'),
      ('<use href="#hand-wave"/>', 'it places hand-wave, which is not there'),
      ('<rect fill="url(http://a.b/c)"/>', 'links to something outside'),
      ('<rect fill=\'url("a.svg#b")\'/>', 'links to something outside'),
    ]) {
      expect(faultOf(svg(bad)), contains(why), reason: bad);
    }
    expect(faultOf(svg('<g/>', box: '0 0 40 30')), contains('viewBox'));
  });

  test('the rules name the canvas that the check wants', () {
    expect(drawSystemPrompt, contains('viewBox="0 0 400 300"'));
    expect(drawSystemPrompt, contains('data-step="4"'));
  });
}
