import 'dart:async';

import 'package:phone_claude/phone_claude.dart';

import '../core/ops.dart';
import '../core/repair.dart';
import 'phone_turn.dart';

/// The phone's side of the work: which repair it works on, and why one waits.
/// One repair at a time.
class PhoneDesk {
  PhoneDesk({
    required this.phone,
    required this.next,
    required this.turn,
    required this.answer,
    required this.save,
    required this.changed,
    required this.now,
    required this.newId,
  });

  /// Null where there is no phone to ask.
  final PhoneClaude? phone;

  /// The oldest repair the phone may take now.
  final Repair? Function() next;
  final PhoneTurn Function(Repair repair, void Function(String line) onLine)
  turn;

  /// Takes in what the phone answered; must apply it before its first await.
  final Future<void> Function(RepairOp op) answer;
  final Future<void> Function() save;
  final void Function() changed;
  final DateTime Function() now;
  final String Function() newId;

  /// Repairs the phone works on: nothing about them goes to the PC meanwhile.
  /// Kept over a new start of the app, which then joins the run.
  final onPhone = <String>{};

  /// Ids asked of the phone for the repairs in [onPhone]. Kept too: the phone
  /// may run one that this start of the app has not asked again.
  final asked = <String>{};

  /// Repairs whose turn just failed on the PC: the phone tries them.
  final pcFailed = <String>{};

  /// Whether this device can ask a phone at all, as far as known.
  bool isHere = false;

  /// Why the phone gave no answer, and what asks it again.
  final _said = <String, ({String text, Timer? retry})>{};
  ({String id, PhoneTurn turn})? _running;
  String _line = '';
  bool _pumping = false;
  bool _closed = false;

  /// Whether the phone gave up on repair [id] for now.
  bool gaveUp(String id) => _said.containsKey(id);

  /// Why, or an empty string.
  String trouble(String id) => _said[id]?.text ?? '';

  /// Where the phone's turn on repair [id] stands, in one line.
  String line(String id) => _running?.id == id ? _line : 'Asks the phone';

  /// Finds out whether there is a phone.
  Future<bool> look() async {
    final phone = this.phone;
    if (phone == null) return false;
    var there = true;
    try {
      await phone.status();
    } on PhoneClaudeException catch (e) {
      // All else is told by the ask itself.
      there = e.code != PhoneClaudeException.notInstalled;
    }
    if (_closed) return false;
    if (there != isHere) {
      isHere = there;
      changed();
    }
    if (!there && onPhone.isNotEmpty) {
      onPhone.clear();
      asked.clear();
      changed();
      await save();
    }
    return there;
  }

  /// Takes on what waits for the phone, until nothing does.
  Future<void> pump() async {
    if (phone == null || _pumping || _closed) return;
    _pumping = true;
    try {
      // Asked first: without a phone nothing is marked or said.
      while (_waiting() != null && await look()) {
        final repair = _waiting();
        if (repair == null || !await _work(repair)) break;
      }
    } finally {
      _pumping = false;
    }
  }

  Repair? _waiting() => _closed ? null : next();

  /// False when there is no phone after all.
  Future<bool> _work(Repair repair) async {
    final id = repair.id;
    // Before the first await, so that the PC is not sent this repair too.
    onPhone.add(id);
    changed();
    await save();
    if (_closed || !onPhone.contains(id)) return true;
    final run = turn(repair, (line) {
      _line = line;
      changed();
    });
    _line = 'Asks the phone';
    _running = (id: id, turn: run);
    try {
      final done = await run.run();
      if (_closed || !identical(_running?.turn, run)) return true;
      _running = null;
      onPhone.remove(id);
      asked.removeWhere((a) => a.startsWith('$id-'));
      pcFailed.remove(id);
      await answer(
        PhoneAnswered(
          repairId: id,
          at: now().toUtc(),
          messageId: newId(),
          seen: {for (final m in repair.messages) m.id},
          guideMark: PhoneAnswered.markOf(repair.guide),
          reply: done.reply,
          by: done.by,
        ),
      );
    } on Exception catch (e) {
      if (_closed || !identical(_running?.turn, run)) return true;
      // Nothing may go on running for a turn given up on.
      drop(id);
      final code = e is PhoneClaudeException ? e.code : '';
      final there = code != PhoneClaudeException.notInstalled;
      if (there) {
        _give(id, e);
      } else {
        isHere = false;
      }
      changed();
      await save();
      return there;
    }
    return true;
  }

  void _give(String id, Exception e) {
    final failed = e is PhoneClaudeException ? e : null;
    final (text, wait) = switch (failed?.code) {
      null => ('The answer of the phone could not be read.', null),
      'limit' => (
        'Claude on the phone is at its limit. Wait for it, or turn your PC on.',
        _until(failed!.resetsAt),
      ),
      'offline' => (
        'The phone has no internet for Claude. Turn on Wi-Fi or mobile data.',
        const Duration(minutes: 2),
      ),
      'busy_update' || 'disconnected' => (
        'Claude on the phone is away for a moment. It is asked again soon.',
        const Duration(minutes: 1),
      ),
      'not_logged_in' => (
        'Claude on the phone is not signed in. Open the claude-phone app and '
            'sign in.',
        const Duration(minutes: 5),
      ),
      'not_set_up' => (
        'Claude on the phone is not set up yet. Open the claude-phone app and '
            'set it up.',
        const Duration(minutes: 5),
      ),
      'no_local_model' => (
        'The small model is not on the phone yet. Open the claude-phone app '
            'and download it.',
        const Duration(minutes: 10),
      ),
      'not_allowed' => (
        'Claude on the phone does not let this app ask. Install the newest '
            'claude-phone and Plainfix.',
        null,
      ),
      _ => (
        'Claude on the phone could not answer. Turn your PC on to get the '
            'answer.',
        null,
      ),
    };
    _said.remove(id)?.retry?.cancel();
    _said[id] = (
      text: text,
      // A turn that failed on the PC is tried on the phone once.
      retry: wait == null || pcFailed.contains(id)
          ? null
          : Timer(wait, () => again(id)),
    );
  }

  Duration _until(DateTime? resetsAt) {
    if (resetsAt == null) return const Duration(minutes: 30);
    final wait = resetsAt.difference(now());
    const least = Duration(minutes: 1);
    return wait < least ? least : wait;
  }

  /// Lets the phone try repair [id] again.
  void again(String id) {
    forget(id);
    changed();
    unawaited(pump());
  }

  /// Drops why the phone gave up on repair [id].
  void forget(String id) => _said.remove(id)?.retry?.cancel();

  /// Stops the phone's turn on repair [id]: its answer is not wanted.
  void drop(String id) {
    onPhone.remove(id);
    final ids = asked.where((a) => a.startsWith('$id-')).toSet();
    asked.removeAll(ids);
    if (_running case (id: final running, :final turn) when running == id) {
      _running = null;
      ids.remove(turn.asking);
      turn.cancel();
    }
    // Also with no turn here: one from before a new start may still run.
    for (final a in ids) {
      phone?.cancel(a).ignore();
    }
  }

  /// The app closes. A turn goes on: the next start joins it.
  void close() {
    _closed = true;
    for (final said in _said.values) {
      said.retry?.cancel();
    }
  }
}
