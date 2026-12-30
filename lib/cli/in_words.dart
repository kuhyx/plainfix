import '../core/guide.dart';
import '../core/repair.dart';

String _box({required bool on}) => on ? '[x]' : '[ ]';

String _day(DateTime at) => '${at.toLocal()}'.substring(0, 16);

/// [repair] in one line.
String inOneLine(Repair repair) {
  final steps = repair.guide?.steps.length;
  return [
    repair.id,
    repair.status.name,
    if (steps != null) ...[
      '${repair.ticks.length}/$steps steps',
      '${repair.pictures?.length ?? 0}/$steps pictures',
      '${repair.missing.length} to get',
    ],
    repair.title,
  ].join('  ');
}

/// All of [repair] but the talk.
String inWords(Repair repair) {
  final guide = repair.guide;
  return [
    inOneLine(repair),
    if (repair.error.isNotEmpty) 'Claude failed: ${repair.error}',
    if (repair.pictureError.isNotEmpty)
      'The pictures failed: ${repair.pictureError}',
    if (guide == null)
      ...?_last(repair)
    else ...[
      '',
      'WHAT IS WRONG',
      '${guide.cause} (${guide.sureness.line})',
      for (final d in guide.dangers) '! ${dangerWarnings[d]}',
      '',
      'WHAT YOU NEED',
      for (final p in guide.parts) ..._part(p, repair),
      '',
      'STEPS',
      for (final (i, s) in guide.steps.indexed) ...[
        '${_box(on: repair.ticks.contains(i))} ${i + 1}. ${s.text}',
        '      Worked when: ${s.done}',
        if (s.warning.isNotEmpty) '      Care: ${s.warning}',
      ],
      if (guide.glossary.isNotEmpty) ...['', 'HARD WORDS'],
      for (final g in guide.glossary) '- ${g.word}: ${g.meaning}',
      if (guide.sources.isNotEmpty) ...['', 'SOURCES'],
      for (final s in guide.sources) '- ${s.title}: ${s.url}',
    ],
  ].join('\n');
}

List<String> _part(Part part, Repair repair) {
  final have = repair.have.contains(part.what);
  final price = part.price;
  return [
    '${_box(on: have)} ${part.what}${part.optional ? ' (if you like)' : ''}: '
        '${part.why}',
    if (!have)
      [
        '      ${part.exactName}',
        if (price == null)
          'no price found'
        else ...[
          '${price.toStringAsFixed(2)} ${part.currency}',
          if (part.shop.isNotEmpty) part.shop,
          if (part.checkedOn.isNotEmpty) part.checkedOn,
          if (!part.seen) 'price not checked in the shop',
        ],
        if (part.link != null) part.url,
      ].join(' · '),
  ];
}

/// The talk of [repair], oldest first.
String talkInWords(Repair repair) => repair.messages.map(_message).join('\n\n');

List<String>? _last(Repair repair) =>
    repair.messages.isEmpty ? null : ['', _message(repair.messages.last)];

String _message(Message m) {
  final step = m.step;
  return [
    [
      if (m.fromUser) 'You' else 'Claude',
      _day(m.at),
      if (step != null) 'step ${step + 1}',
      ?m.verdict?.name,
      if (m.by == PhoneBy.claude) 'Claude on the phone',
      if (m.by == PhoneBy.small) 'the small model on the phone, check it',
    ].join(' · '),
    if (m.text.isNotEmpty) m.text,
    for (final f in m.media) '- ${f.kind.name} ${f.id}',
    for (final q in m.questions) '? ${q.text} (${q.want.name})',
  ].join('\n');
}
