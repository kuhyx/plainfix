import 'package:flutter/foundation.dart';
import 'package:phone_claude/phone_claude.dart';

import '../core/prompt.dart';
import '../core/repair.dart';
import '../core/reply.dart';
import '../core/small_prompt.dart';
import '../core/turn.dart';
import '../rules/plain_rules.dart';

/// One turn on [repair] that the phone does in place of the PC: the same
/// prompt, the same rules and the same tries.
class PhoneTurn {
  PhoneTurn(
    this.repair, {
    required this.phone,
    required this.rules,
    required this.readMedia,
    required this.today,
    required this.onLine,
    this.onAsk,
  });

  final Repair repair;
  final PhoneClaude phone;
  final PlainRules rules;
  final Future<Uint8List?> Function(String id) readMedia;
  final DateTime today;

  /// Gets one line on where the turn stands.
  final void Function(String line) onLine;

  /// Gets each id before it is asked; what keeps it can cancel it after a new
  /// start of the app.
  final Future<void> Function(String id)? onAsk;

  bool _cancelled = false;
  String? _asking;

  /// The id last asked, which [cancel] withdraws.
  String? get asking => _asking;
  var _by = PhoneBy.claude;

  /// Pictures Claude on the phone can look at.
  static const _readable = {'jpg', 'jpeg', 'png', 'webp', 'gif'};

  /// The small model answers a word of the user's: with questions once, or
  /// from a guide. All else waits for Claude.
  bool get _smallMay =>
      repair.messages.last.fromUser &&
      (repair.guide != null ||
          repair.messages.every((m) => m.by != PhoneBy.small));

  void cancel() {
    _cancelled = true;
    if (_asking case final id?) phone.cancel(id).ignore();
  }

  Future<({Reply reply, PhoneBy by})> run() async {
    final files = <String, PhoneFile>{};
    final told = <String, String>{};
    for (final m in repair.messages.expand((m) => m.media)) {
      final readable = _readable.contains(m.id.split('.').last);
      final bytes = readable ? await readMedia(m.id) : null;
      if (bytes != null) files[m.id] = PhoneFile.bytes(m.id, bytes);
      told[m.id] = bytes != null
          ? 'a photo, read ${m.id}'
          : 'a ${m.kind.name} that only the PC can show you later; ask for a '
                'photo or for words if you need it now';
    }
    final reply = await askUntilGood(
      buildPrompt(repair, describe: (m) => told[m.id]!, today: today),
      rules: rules,
      small: () => _by == PhoneBy.small,
      onFix: (problems, round, rounds) => onLine(
        'Sends hard words back: $problems left, try $round of $rounds',
      ),
      ask: (prompt, round) => round == 0
          ? _first(prompt, [...files.values])
          : _ask(
              prompt,
              '$round',
              _by == PhoneBy.small ? PhoneEngine.local : PhoneEngine.claude,
            ),
    );
    return (reply: reply, by: _by);
  }

  Future<String> _first(String prompt, List<PhoneFile> files) async {
    final small = buildSmallPrompt(repair);
    try {
      return await _ask(
        prompt,
        '0',
        _smallMay ? PhoneEngine.auto : PhoneEngine.claude,
        files: files,
        local: PhoneLocal(system: smallSystemPrompt, prompt: small),
      );
    } on PhoneClaudeException catch (e) {
      const noClaude = {'offline', 'limit', 'not_logged_in', 'no_vision'};
      if (!_smallMay || files.isEmpty || !noClaude.contains(e.code)) rethrow;
      // The small model says no to pictures. Its prompt does without them.
      try {
        return await _ask(small, '0s', PhoneEngine.local);
      } on PhoneClaudeException catch (second) {
        if (second.code == PhoneClaudeException.cancelled) rethrow;
      }
      rethrow; // Why Claude could not is what the user can act on.
    }
  }

  /// [round] makes an id that a new start of the app comes by again, so it
  /// joins a run still going.
  Future<String> _ask(
    String prompt,
    String round,
    PhoneEngine engine, {
    List<PhoneFile> files = const [],
    PhoneLocal? local,
  }) async {
    if (_cancelled) {
      throw const PhoneClaudeException(PhoneClaudeException.cancelled);
    }
    final id = _asking = '${repair.id}-${repair.messages.length}-$round';
    final bySmall = engine == PhoneEngine.local;
    if (onAsk case final keep?) {
      await keep(id);
      if (_cancelled) {
        throw const PhoneClaudeException(PhoneClaudeException.cancelled);
      }
    }
    final answer = await phone.ask(
      PhoneAsk(
        id: id,
        engine: engine,
        model: claudeModel,
        effort: claudeEffort,
        system: bySmall ? smallSystemPrompt : systemPrompt,
        prompt: prompt,
        tools: bySmall ? const [] : const ['WebSearch', 'WebFetch'],
        timeout: turnTime,
        local: local,
        files: files,
      ),
      onState: (s) => onLine(_line(s)),
    );
    _by = answer.by == AnsweredBy.phoneModel ? PhoneBy.small : PhoneBy.claude;
    return answer.text;
  }

  static String _line(PhoneState s) => switch (s.state) {
    'queued' => 'Waits for its turn on the phone',
    'starting' => 'Starts Claude on the phone',
    'loading_model' => 'Loads the small model on the phone',
    _ when s.engine == 'local' => 'The small model on the phone answers',
    _ => 'Claude on the phone works on it',
  };
}
