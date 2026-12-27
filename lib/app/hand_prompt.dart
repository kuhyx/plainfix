import '../core/prompt.dart';
import '../core/repair.dart';

/// The prompt for a Claude chat of the user's own, to which they add the files.
String buildHandPrompt(Repair repair, {required DateTime today}) {
  final files = [for (final m in repair.messages) ...m.media.map((f) => f.id)];
  final ask = buildPrompt(
    repair,
    describe: (m) =>
        '${m.kind.name} ${files.indexOf(m.id) + 1}, added to this chat by '
        'the user; if you cannot see it, ask for it',
    today: today,
  );
  return '$systemPrompt\n$ask';
}
