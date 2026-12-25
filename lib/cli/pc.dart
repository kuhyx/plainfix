import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../core/host_client.dart';
import '../core/ops.dart';
import '../core/repair.dart';

/// Something typed that cannot be done, or work that failed.
class Fault implements Exception {
  const Fault(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The host as the command line needs it: guides by any part of their name, and
/// waiting for Claude.
class Pc {
  Pc(HostAddress address, http.Client client, {required this.pause})
    : client = HostClient(address, client);

  final HostClient client;

  /// How long to wait between two looks at the host.
  final Duration pause;

  final random = Random.secure();

  /// How often in a row the host may be away while Claude works: an update of
  /// the host takes a few seconds, and the work goes on.
  static const _patience = 20;

  Future<List<Repair>> all() async => (await client.state()).repairs;

  /// The one guide that [name] means: its id, the start of it, or a part of the
  /// title.
  Future<Repair> find(String name) async {
    final repairs = await all();
    final text = name.toLowerCase();
    for (final fits in <bool Function(Repair)>[
      (r) => r.id == text,
      (r) => r.id.startsWith(text) || r.title.toLowerCase().contains(text),
    ]) {
      final found = repairs.where(fits).toList();
      if (found.length == 1) return found.single;
      if (found.length > 1) {
        throw Fault('"$name" can mean:\n${_names(found)}');
      }
    }
    throw Fault('Nothing here is named "$name".\n${_names(repairs)}'.trim());
  }

  static String _names(List<Repair> repairs) =>
      [for (final r in repairs) '  ${r.id}  ${r.title}'].join('\n');

  /// The guide with this [id], or null.
  Future<Repair?> read(String id) async =>
      (await all()).where((r) => r.id == id).firstOrNull;

  /// Sends the files at [paths] ahead of the message on [repairId].
  Future<List<Media>> upload(String repairId, List<String> paths) async {
    // All are looked at first, so that a typo sends nothing.
    final files = [
      for (final path in paths)
        (
          file: File(path),
          media:
              mediaFor(path, random) ??
              (throw Fault('Claude cannot take in "$path".')),
        ),
    ];
    for (final f in files) {
      if (!f.file.existsSync()) throw Fault('There is no "${f.file.path}".');
    }
    for (final f in files) {
      await client.putMedia(repairId, f.media.id, f.file.readAsBytesSync());
    }
    return [for (final f in files) f.media];
  }

  /// Sends [ops] and returns the guide after them; null when it is deleted.
  Future<Repair?> act(List<RepairOp> ops) async {
    for (final op in ops) {
      await client.sendOp(op);
    }
    return read(ops.first.repairId);
  }

  /// Waits until Claude has answered on [id], and with [pictures] until it has
  /// drawn as well. [tell] hears what is done meanwhile.
  Future<Repair> wait(
    String id, {
    required bool pictures,
    required void Function(String line) tell,
  }) async {
    var misses = 0;
    var drawn = -1;
    final told = <String, int>{};
    while (true) {
      try {
        final repair = await read(id);
        if (repair == null) throw const Fault('It is deleted.');
        if (repair.status == Status.thinking) {
          final work = await client.work(id, null);
          if (work != null) {
            // The words of the newest one may still come in.
            final whole = max(0, work.steps.length - 1);
            work.steps.take(whole).skip(told[work.run] ?? 0).forEach((s) {
              tell('${s.at} s  ${s.line}');
            });
            told[work.run] = whole;
          }
        } else if (pictures && repair.isDrawing) {
          final now = repair.pictures!.length;
          if (now != drawn) {
            tell('$now of ${repair.guide!.steps.length} pictures');
          }
          drawn = now;
        } else {
          return repair;
        }
        misses = 0;
      } on HostTrouble {
        if (++misses > _patience) rethrow;
      }
      await Future<void>.delayed(pause);
    }
  }
}
