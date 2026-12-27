import 'repair.dart';

/// What the small model on the phone is told. It reads some 20 to 40 tokens a
/// second and can be wrong about things that hurt people, so it gets the
/// smallest useful job: good questions before there is a guide, short answers
/// from the guide after. The guides stay Claude's work.
const smallSystemPrompt = '''
You help a person with a broken thing at home until Claude, a far better helper, can be reached. You are a small model with no web. You can be wrong.
- Never guess what is wrong, and never say that a thing is safe.
- Never tell the user to open, cut, bridge, lift or take apart a thing.
- Mains power, gas, a swollen battery, a strong spring, a heavy load: tell the user to stop, stay away and call a trained person.
- Never make up a part, a price, a link or a number. If you do not know, say that Claude must answer it.
- Write short sentences with very plain words.
End with one JSON object in a ```json block and nothing after it.''';

String _clip(String text, int most) {
  final line = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  return line.length <= most ? line : '${line.substring(0, most)}...';
}

/// All the small model gets for its turn on [repair]: the newest words, and of
/// a guide only the steps around the one the user is at.
String buildSmallPrompt(Repair repair) {
  final device = repair.device;
  final messages = repair.messages;
  final from = messages.length > 4 ? messages.length - 4 : 0;
  final files = messages.expand((m) => m.media).length;
  final out = StringBuffer()
    ..writeln('THE THING: ${_clip(device.name, 120)}')
    ..writeln('More facts: ${_clip(device.more, 200)}');
  if (files > 0) {
    out.writeln('The user sent $files files. You cannot see them.');
  }
  out.writeln('THE TALK');
  for (final (i, m) in messages.indexed) {
    if (i > 0 && i < from) continue;
    out.writeln('${m.fromUser ? 'User' : 'Helper'}: ${_clip(m.text, 300)}');
    for (final q in m.questions.take(5)) {
      out.writeln('  asked: ${_clip(q.text, 100)}');
    }
  }
  final guide = repair.guide;
  if (guide == null) {
    out
      ..writeln('YOUR JOB')
      ..writeln(
        'Ask at most 3 things that Claude must know to find the fault: the '
        'exact model on the label, what the user sees, hears and smells, when '
        'it began. Do not ask for what is told above.',
      )
      ..write(
        '{"kind":"ask","message":"one short sentence","questions":'
        '[{"text":"...","want":"text|photo|video"}]}',
      );
    return out.toString();
  }
  final at = messages.lastWhere((m) => m.fromUser).step ?? repair.currentStep;
  out
    ..writeln('THE GUIDE: ${_clip(guide.title, 100)}')
    ..writeln('What is wrong: ${_clip(guide.cause, 150)}')
    ..writeln('Dangers: ${guide.dangers.map((d) => d.name).join(', ')}');
  for (final (i, s) in guide.steps.indexed) {
    if (i < at - 1 || i > at + 1) continue;
    out.writeln(
      'Step ${i + 1}${i == at ? ' (the user is here)' : ''}: '
      '${_clip(s.text, 120)} Worked when: ${_clip(s.done, 120)} '
      '${s.warning.isEmpty ? '' : 'Care: ${_clip(s.warning, 120)}'}',
    );
  }
  out
    ..writeln('YOUR JOB')
    ..writeln(
      'Answer the last message in at most 4 short sentences, only from the '
      'guide above. If the guide does not say it, tell the user to wait for '
      'Claude and not to go on.',
    )
    ..write('{"kind":"talk","message":"..."}');
  return out.toString();
}
