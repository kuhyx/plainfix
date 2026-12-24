import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../core/json_read.dart';
import '../core/ops.dart';
import '../core/prompt.dart';
import '../core/repair.dart';
import '../core/reply.dart';
import '../core/work.dart';
import '../rules/plain_rules.dart';
import 'host_client.dart';
import 'local_store.dart';

/// A file the user picked, not stored yet.
typedef Picked = ({String name, Uint8List bytes});

/// Asks the phone to keep the app going behind other apps, or no longer.
typedef StayAwake = Future<void> Function({required bool on});

Future<void> _alwaysAwake({required bool on}) async {}

/// All the app knows. What the user does counts at once on this device and
/// waits in an outbox for the PC.
class AppController extends ChangeNotifier {
  AppController({
    required this.store,
    required this.rules,
    http.Client? client,
    this.stayAwake = _alwaysAwake,
    this.now = DateTime.now,
    Random? random,
  }) : _http = client ?? http.Client(),
       _random = random ?? Random.secure();

  final LocalStore store;
  final PlainRules rules;
  final DateTime Function() now;
  final StayAwake stayAwake;
  final http.Client _http;
  final Random _random;

  final _repairs = <String, Repair>{};
  final _outbox = <RepairOp>[];

  /// Repairs that live on this device only and never go to the PC.
  final _localOnly = <String>{};
  final _readDangers = <String>{};
  var _progress = <String, String>{};
  final _work = <String, Work>{};

  /// The file on its way to the PC now, for which repair.
  ({String repairId, String line})? _sending;
  HostAddress? _host;
  String _trouble = '';
  Timer? _timer;

  /// How many syncs in a row did not reach the PC.
  int _misses = 0;
  bool _syncing = false;
  bool _closed = false;

  HostAddress? get host => _host;

  /// Why the PC could not be reached, or what it refused; empty when all is well.
  String get trouble => _trouble;

  /// Newest first.
  List<Repair> get repairs =>
      _repairs.values.toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  Repair? repair(String id) => _repairs[id];

  /// All that was done in the turn that runs on repair [id], as far as known.
  Work? work(String id) => _work[id];

  bool _waits(String id) => _outbox.any((o) => o.repairId == id);

  /// Whether a file is on its way to the PC.
  bool get isSending => _sending != null;

  /// Where the turn on repair [id] stands, in one line.
  String stage(String id) {
    if (_sending?.repairId == id) return _sending!.line;
    if (_waits(id)) return 'Waits to go to your PC';
    final now = _progress[id] ?? '';
    return now.isEmpty ? 'Claude has it. Asks your PC how far it is' : now;
  }

  /// Asks the PC what was done on repair [id] since the last time.
  Future<void> watch(String id) async {
    final address = _host;
    if (address == null || _waits(id)) return;
    final before = _work[id];
    final Work? work;
    try {
      work = await HostClient(address, _http).work(id, before);
    } on Exception {
      return; // The next sync tells the user why.
    }
    if (_closed) return;
    if (work != null) {
      _work[id] = work;
      _progress[id] = work.steps.lastOrNull?.line ?? '';
    } else if (before != null) {
      // The turn has just ended: its reply is there.
      _work.remove(id);
      unawaited(sync());
    }
    notifyListeners();
  }

  /// Whether the user carries this repair to Claude and back by hand.
  bool byHand(String id) => _host == null || _localOnly.contains(id);

  Future<void> load() async {
    final text = await store.readState();
    if (text != null) {
      final j = (jsonDecode(text) as Map).cast<String, Object?>();
      for (final r in j.objects('repairs', Repair.fromJson)) {
        _repairs[r.id] = r;
      }
      _outbox.addAll(j.objects('outbox', RepairOp.fromJson));
      _localOnly.addAll(j.strings('localOnly'));
      _readDangers.addAll(j.strings('readDangers'));
      _host = j.objects('host', HostAddress.fromJson).firstOrNull;
    }
    notifyListeners();
    _keepAwake(); // After an update the phone is awake before it is asked to.
    unawaited(sync());
  }

  Future<void> _save() => store.writeState(
    jsonEncode({
      'repairs': [for (final r in _repairs.values) r.toJson()],
      'outbox': [for (final o in _outbox) o.toJson()],
      'localOnly': _localOnly.toList(),
      'readDangers': _readDangers.toList(),
      'host': [?_host?.toJson()],
    }),
  );

  String newId() {
    const letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return [
      for (var i = 0; i < 16; i++) letters[_random.nextInt(letters.length)],
    ].join();
  }

  /// Stores [picked]; files of a kind Claude cannot take in are left out.
  Future<List<Media>> keep(List<Picked> picked) async {
    final kept = <Media>[];
    for (final p in picked) {
      final ending = p.name.split('.').last.toLowerCase();
      final kind = mediaKinds[ending];
      if (kind == null) continue;
      final media = Media('${newId()}.$ending', kind);
      await store.saveMedia(media.id, p.bytes);
      kept.add(media);
    }
    return kept;
  }

  /// Applies what the user did here, and queues it for the PC.
  Future<void> act(RepairOp op) async {
    final before = _repairs[op.repairId];
    final after = op.apply(before);
    if (identical(before, after)) return;
    _put(op.repairId, after);
    if (!_localOnly.contains(op.repairId)) _outbox.add(op);
    if (after == null) {
      _localOnly.remove(op.repairId);
      for (final id in [
        for (final m in before!.messages) ...m.media.map((m) => m.id),
        ...?before.pictures?.values,
      ]) {
        await store.deleteMedia(id);
      }
    }
    notifyListeners();
    await _save();
    unawaited(sync());
  }

  void _put(String id, Repair? repair) =>
      repair == null ? _repairs.remove(id) : _repairs[id] = repair;

  /// Adds [repair] to this device only.
  Future<void> addLocal(Repair repair) async {
    _repairs[repair.id] = repair;
    _localOnly.add(repair.id);
    notifyListeners();
    await _save();
  }

  /// All the user must paste into a Claude chat of their own.
  String handPrompt(Repair repair) {
    final files = [
      for (final m in repair.messages) ...m.media.map((f) => f.id),
    ];
    final ask = buildPrompt(
      repair,
      describe: (m) =>
          '${m.kind.name} ${files.indexOf(m.id) + 1}, added to this chat by '
          'the user; if you cannot see it, ask for it',
      today: now(),
    );
    return '$systemPrompt\n$ask';
  }

  /// Takes in Claude's answer the user pasted. Gives back what is wrong with
  /// it; empty when it was used. [anyway] uses a guide with hard words too.
  Future<List<String>> takeAnswer(
    String id,
    String text, {
    bool anyway = false,
  }) async {
    final judged = judge(text, rules);
    var reply = judged.reply;
    if (reply == null || (!judged.isGood && !anyway)) return judged.problems;
    if (reply is GuideReply) reply = reply.withBrokenRules(judged.problems);
    _outbox.removeWhere((o) => o.repairId == id);
    await addLocal(reply.applyTo(_repairs[id]!, now().toUtc()));
    return const [];
  }

  String _dangerKey(Repair r) =>
      '${r.id}:${r.guide!.dangers.map((d) => d.name).join(',')}';

  /// Whether the user still has to read the dangers of this guide.
  bool mustReadDangers(Repair r) =>
      r.guide!.dangers.isNotEmpty && !_readDangers.contains(_dangerKey(r));

  Future<void> dangersRead(Repair r) async {
    _readDangers.add(_dangerKey(r));
    notifyListeners();
    await _save();
  }

  /// The bytes of a user's file, from this device or else from the PC.
  Future<Uint8List?> media(String repairId, String id) async {
    final here = await store.readMedia(id);
    if (here != null || byHand(repairId)) return here;
    try {
      final bytes = await HostClient(_host!, _http).media(repairId, id);
      if (bytes != null) await store.saveMedia(id, bytes);
      return bytes;
    } on Exception {
      return null;
    }
  }

  /// Links this app to a PC; throws when the PC does not let it in.
  Future<void> connect(HostAddress address) async {
    await HostClient(address, _http).state();
    _host = address;
    await _save();
    await sync();
  }

  Future<void> disconnect() async {
    _host = null;
    _trouble = '';
    _timer?.cancel();
    _keepAwake();
    notifyListeners();
    await _save();
  }

  /// While something waits for the PC the app must not sleep, or it would wait
  /// until the user comes back. A PC that is off gets some minutes.
  void _keepAwake() => unawaited(
    stayAwake(on: _host != null && _outbox.isNotEmpty && _misses < 30),
  );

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
      while (_outbox.isNotEmpty) {
        final op = _outbox.first;
        try {
          await _sendMedia(client, op);
          await client.sendOp(op);
        } on Refused catch (e) {
          refused = 'Your PC refused something you did: $e';
        }
        _outbox.remove(op);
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
      _syncing = false;
    }
    if (_closed) return;
    _keepAwake();
    if (_host == null) return;
    notifyListeners();
    final busy = _repairs.values.any(
      (r) =>
          (r.status == Status.thinking || r.isDrawing) &&
          !_localOnly.contains(r.id),
    );
    final wait = switch (null) {
      _ when _trouble.isNotEmpty => 10,
      _ when _outbox.isNotEmpty => 0, // Done while the sync ran.
      _ when busy => 3,
      _ => 20,
    };
    _timer = Timer(Duration(seconds: wait), sync);
  }

  /// Sends the files the PC lacks. It is asked each time: a file can be there
  /// though its "done" got lost, or though this app was started anew since.
  Future<void> _sendMedia(HostClient client, RepairOp op) async {
    if (op.media.isEmpty) return;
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
      notifyListeners();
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
    for (final r in state.repairs) {
      if (_localOnly.contains(r.id)) continue;
      _put(
        r.id,
        _outbox
            .where((o) => o.repairId == r.id)
            .fold<Repair?>(r, (repair, op) => op.apply(repair)),
      );
    }
    // The next turn must not start with the steps of the last one.
    _work.removeWhere((id, _) => _repairs[id]?.status != Status.thinking);
    // Those of steps that a new guide no longer has.
    for (final id in pictures.difference(_pictures)) {
      await store.deleteMedia(id);
    }
  }

  /// The picture files of all steps.
  Set<String> get _pictures => {
    for (final r in _repairs.values) ...?r.pictures?.values,
  };

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    _http.close();
    super.dispose();
  }
}
