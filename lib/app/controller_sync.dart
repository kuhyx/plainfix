part of 'controller.dart';

/// Keeps in step with the PC, and says which repair the phone may take while
/// the PC cannot.
extension ControllerSync on AppController {
  /// What goes to the PC next. All about a repair the phone answered goes as
  /// one, or the PC would start a turn that is done already.
  RepairOp? _next(Set<String> kept) {
    final id = _outbox
        .map((o) => o.repairId)
        .where((id) => !isOnPhone(id) && !kept.contains(id))
        .firstOrNull;
    if (id == null) return null;
    final all = [..._outbox.where((o) => o.repairId == id)];
    return all.any((o) => o is PhoneAnswered) ? Batch(all) : all.first;
  }

  /// Sends what waits in the outbox, then takes in what the PC has.
  Future<void> sync() async {
    final address = _host;
    if (address == null || _syncing || _closed) return;
    _syncing = true;
    _timer?.cancel();
    _keepAwake();
    final client = HostClient(address, _http);
    var refused = '';
    try {
      final kept = <String>{};
      for (var op = _next(kept); op != null; op = _next(kept)) {
        final id = _inHand = op.repairId;
        var fresh = false;
        try {
          await _sendMedia(client, op);
          if (_thinks(id)) {
            fresh = _mayRun.add(id);
            await _save();
          }
          await client.sendOp(op);
          _oldHost.remove(id);
        } on Refused catch (e) {
          // A refused op started no turn.
          if (fresh) _mayRun.remove(id);
          if (op is Batch) {
            // The phone's answer must not get lost, so it all stays here.
            kept.add(id);
            _oldHost.add(id);
            refused =
                'Your PC does not take in what the phone answered ($e). On '
                'the PC, run scripts/install_host.sh.';
            continue;
          }
          refused = 'Your PC refused something you did: $e';
        }
        _outbox.removeWhere(op is Batch ? op.ops.contains : (o) => o == op);
        await _save();
      }
      final state = await client.state();
      if (_host == address) await _merge(state);
      _trouble = refused;
      _misses = 0;
      await _save();
    } on HostTrouble catch (e) {
      _trouble = e.message;
      _misses++;
    } finally {
      _sending = null;
      _inHand = null;
      _syncing = false;
    }
    if (_closed) return;
    _keepAwake();
    unawaited(_desk.pump());
    if (_host == null) return;
    _tell();
    final busy = _repairs.values.any(
      (r) =>
          (r.status == Status.thinking || r.isDrawing) &&
          !_localOnly.contains(r.id),
    );
    final wait = switch (null) {
      _ when _trouble.isNotEmpty => 10,
      _ when _next(const {}) != null => 0, // Done while the sync ran.
      _ when busy => 3,
      _ => 20,
    };
    _timer = Timer(Duration(seconds: wait), sync);
  }

  /// Sends the files the PC lacks. It is asked each time: a file can be there
  /// though its "done" got lost, or though this app was started anew since.
  Future<void> _sendMedia(HostClient client, RepairOp op) async {
    // Without a file too: a PC that is off is found before it gets a turn.
    if (op.media.isEmpty && !_thinks(op.repairId)) return;
    final there = await client.mediaThere(op.repairId);
    _misses = 0; // It answers, so the rest is worth staying awake for.
    _keepAwake();
    for (final (i, m) in op.media.indexed) {
      final bytes = there.contains(m.id) ? null : await store.readMedia(m.id);
      if (bytes == null) continue;
      _sending = (
        repairId: op.repairId,
        line:
            'Sends file ${i + 1} of ${op.media.length} to your PC '
            '(${(bytes.length / 1e6).toStringAsFixed(1)} MB)',
      );
      _tell();
      await client.putMedia(op.repairId, m.id, bytes);
    }
    _sending = null;
  }

  /// The PC's view, with what the user did since on top. A repair the PC does
  /// not know stays here, so another PC or an emptied one loses nothing.
  Future<void> _merge(HostState state) async {
    final pictures = _pictures;
    _progress = state.progress;
    final known = {for (final r in state.repairs) r.id};
    final waiting = {for (final o in _outbox) o.repairId};
    _localOnly.addAll(
      _repairs.keys.where((id) => !known.contains(id) && !waiting.contains(id)),
    );
    _mayRun
      ..removeAll(known)
      ..addAll([
        for (final r in state.repairs)
          if (r.status == Status.thinking) r.id,
      ]);
    for (final r in state.repairs) {
      if (_localOnly.contains(r.id)) continue;
      final ran = _thinks(r.id);
      _put(
        r.id,
        _outbox
            .where((o) => o.repairId == r.id)
            .fold<Repair?>(r, (repair, op) => op.apply(repair)),
      );
      _afterMerge(r, ran: ran);
    }
    // The next turn must not start with the steps of the last one.
    _work.removeWhere((id, _) => _repairs[id]?.status != Status.thinking);
    // Those of steps that a new guide no longer has.
    for (final id in pictures.difference(_pictures)) {
      await store.deleteMedia(id);
    }
  }

  /// What the PC's view of [theirs] means for the phone; [ran] says that a
  /// turn was awaited before it.
  void _afterMerge(Repair theirs, {required bool ran}) {
    final id = theirs.id;
    final status = _repairs[id]?.status;
    final waits = _waits(id);
    if (status != Status.failed) {
      _desk.pcFailed.remove(id);
      if (!waits) _desk.forget(id);
    } else if (ran && !waits) {
      _desk.pcFailed.add(id);
    }
    // Asked from another device, or answered in the meantime.
    if (theirs.status == Status.thinking ||
        status != Status.thinking && status != Status.failed) {
      _desk.drop(id);
    }
  }

  /// The oldest repair the phone may take now: never one the PC may work on.
  Repair? _forPhone() {
    final held = repairs.reversed.where((r) => isOnPhone(r.id)).firstOrNull;
    return held ?? repairs.reversed.where(_phoneMay).firstOrNull;
  }

  bool _phoneMay(Repair r) {
    final id = r.id;
    if (_mayRun.contains(id) || _inHand == id || _desk.gaveUp(id)) {
      return false;
    }
    return switch (r.status) {
      Status.thinking =>
        _localOnly.contains(id) ||
            _waits(id) &&
                (_host == null || _misses >= 2 || _oldHost.contains(id)),
      Status.failed => _desk.pcFailed.contains(id) && !_waits(id),
      _ => false,
    };
  }
}
