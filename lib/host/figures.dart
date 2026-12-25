/// The people in the pictures are signs like those on a safety sign, not
/// drawings of someone. Claude draws hands badly and places them well, so the
/// hands and heads are here, and it only says where they go.
const figuresPrompt = '''
PEOPLE
People are signs, as on a safety sign: flat, one tone, no face, no skin, no hair, no clothes. Never draw a hand or a head yourself: place these ready ones with <use>. They are there already; do not define them.
- Most steps need nobody. Lifting, pulling, sliding, turning, putting down, plugging in: the part and the arrow say it. Show a hand only when where or how the fingers hold or press is the point of the step; a head only when the step is done to or with the face, the eyes or the ears.
- One hand at most, two only if the step cannot be done with one. Never a hand without the thing it touches.
- Each sign has its working point at 0,0. The hands come from the right; the size is right for a picture 400 wide at scale .8 to 1.2.
  #hand-point: one finger touches 0,0 with its tip and points left. For: touch, push with one finger, press a key.
  #hand-thumb: the thumb presses to the left at 0,0. For: push hard, snap in.
  #hand-pinch: thumb and one finger to the left, a gap of 10 between the tips at 0,0. For: hold or pull a small part. Draw the part after the hand, in the gap.
  #hand-grip: a fist round a bar or handle that runs up and down through 0,0. Draw the bar before the hand.
  #hand-flat: a flat hand, palm down at 0,0, fingers to the left, reaching from -43 to 100. For: press or wipe a face. The thing or the cloth is under it.
  #head-side: a head from the side that looks left. Eye 0,0; top of the nose -13,-2; tip of the nose -24,20; top of the ear 66,-16; chin 0,72; crown 56,-76; it ends at 110 below.
  #head-front: a head from the front. Eyes -20,-12 and 20,-12; the nose runs from -2,-14 to 0,21; chin 0,66; ears at -52 and 52; it ends at 110 below.
- Place one like this: <use href="#hand-point" transform="translate(210 140) rotate(-35) scale(.9)"/>. scale(-.9 .9) mirrors it, so that it comes from the left or looks right. Reckon where 0,0 has to be, and turn it so that the arm comes from where the user is and hides nothing that counts.
- A look is a thin dashed line from the eye to the thing. A whole body, only when the place of the body is the point: a circle as the head, and body, arms and legs as thick round-capped strokes in the tone $_head.''';

const _paper = '#F6F1EA';

/// Darker than [_head], for a hand is often in front of one.
const _hand = '#5F7387';
const _head = '#B0BCC7';

/// Shapes with a clean gap round them, so that one lies on top of the other.
String _limbs(List<(String, int)> limbs) => [
  for (final (path, width) in limbs)
    for (final (tone, more) in [(_paper, 3), (_hand, 0)])
      '<path d="$path" fill="none" stroke="$tone" stroke-width="${width + more}" '
          'stroke-linecap="round" stroke-linejoin="round"/>',
].join();

String _arm(String path, int width) =>
    '<path d="$path" stroke="$_hand" stroke-width="$width"/>';

String _palm(String path) => '<path d="$path" fill="$_hand"/>';

String _gap(String path) =>
    '<path d="$path" fill="none" stroke="$_paper" stroke-width="3" '
    'stroke-linecap="round" stroke-linejoin="round"/>';

final _figures = {
  'hand-point': [
    _arm('M86,16 L168,26', 34),
    _palm('M56,-6 Q92,-14 100,2 L100,34 Q92,52 66,50 Q52,48 54,30Z'),
    _limbs([
      ('M54,46 L70,46', 13),
      ('M46,32 L70,32', 14),
      ('M42,17 L70,17', 14),
      ('M7,0 L76,1', 14),
    ]),
    _palm('M62,-6 L96,-4 L98,40 L70,48Z'),
  ],
  'hand-thumb': [
    _arm('M80,30 L168,40', 36),
    _palm('M66,4 L88,4 Q104,6 104,22 L104,46 Q102,64 86,64 L56,64 L56,20Z'),
    _limbs([
      ('M44,57 L66,57', 14),
      ('M44,42 L66,42', 14),
      ('M44,27 L66,27', 14),
      ('M8,0 Q40,-4 66,12', 16),
    ]),
    _palm('M56,-4 Q80,0 96,14 L96,60 L64,62Z'),
  ],
  'hand-pinch': [
    _arm('M92,10 L170,22', 34),
    _limbs([
      ('M92,-2 C82,-46 52,-54 30,-44', 13),
      ('M92,2 C80,-38 48,-46 20,-32', 13),
      ('M90,6 C74,-30 38,-38 4,-12', 14),
      ('M92,20 C70,34 34,32 4,12', 15),
    ]),
    _palm('M78,-10 Q104,-12 108,8 L108,24 Q100,34 80,28 Q64,10 78,-10Z'),
  ],
  'hand-grip': [
    _arm('M48,2 L150,10', 38),
    _palm('M32,-34 L50,-34 Q68,-32 68,-16 L68,18 Q68,34 50,36 L20,36 L20,-30Z'),
    _limbs([
      for (final y in [-24, -7, 10, 27]) ('M-8,$y L26,$y', 15),
    ]),
    _palm('M24,-30 L50,-30 L50,34 L24,34Z'),
    _limbs([('M46,-28 Q30,-44 8,-42', 14)]),
    _palm('M34,-28 L60,-28 L60,0 L34,0Z'),
  ],
  'hand-flat': [
    _arm('M84,-14 L172,-36', 30),
    _palm('M36,-14 Q72,-32 98,-32 L100,1 Q76,2 58,0 L36,0Z'),
    _limbs([('M80,-4 Q58,10 40,8', 13)]),
    _limbs([('M-36,-7 L50,-8', 14)]),
    _palm('M50,-15 L92,-28 L96,2 Q80,-2 50,-1Z'),
  ],
  'head-side': [
    '<path d="M-12,-10 C-16,-52 14,-78 56,-76 C100,-74 122,-42 116,-4 '
        'C113,18 104,30 104,50 Q104,72 126,84 L126,110 L30,110 '
        'Q36,88 32,72 Q14,78 0,72 Q-10,66 -7,50 L-9,36 Q-10,30 -14,27 '
        'Q-26,25 -24,18 Q-15,4 -12,-10Z" fill="$_head"/>',
    _gap('M58,2 Q56,-14 68,-14 Q80,-13 77,2 Q74,20 64,20 Q60,18 60,10'),
  ],
  'head-front': [
    '<path d="M-22,40 L-22,82 Q-60,88 -84,110 L84,110 Q60,88 22,82 L22,40Z" '
        'fill="$_head"/>',
    _gap('M-46,30 Q-28,67 0,67 Q28,67 46,30'),
    '<ellipse rx="50" ry="66" fill="$_head"/>',
    for (final x in [-60, 42])
      '<rect x="$x" y="-16" width="18" height="32" rx="9" fill="$_head"/>',
    _gap('M-2,-14 L-9,18 Q0,24 9,18'),
  ],
};

final _defs = [
  '<defs>',
  for (final MapEntry(key: id, value: shapes) in _figures.entries)
    '<g id="$id">${shapes.join()}</g>',
  '</defs>',
].join();

/// [svg] with the signs it places in it.
String withFigures(String svg) {
  final open = svg.indexOf('>') + 1;
  return svg.replaceRange(open, open, _defs);
}

final _place = RegExp(r'''<use\b[^>]*?\bhref\s*=\s*["']#([^"']+)''');
final _id = RegExp(r'''\bid\s*=\s*["']([^"']+)''');

/// The signs that [svg] places and that are not there.
Set<String> lostFigures(String svg) => {
  for (final m in _place.allMatches(svg)) m[1]!,
}.difference({..._figures.keys, for (final m in _id.allMatches(svg)) m[1]!});
