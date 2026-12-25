import 'dart:io';

import '../core/repair.dart';
import 'claude_cli.dart';
import 'drawing.dart';
import 'figures.dart';
import 'lasting_run.dart';
import 'media_prep.dart';
import 'repair_host.dart';
import 'repair_store.dart';
import 'work_log.dart';

/// A picture of a step that could be drawn, not shown to the user yet.
typedef _Drawn = ({String svg, File png});

/// Has Claude draw the steps of the guides, a few at a time, next to its turns
/// in the talk.
class StepDrawer {
  StepDrawer({
    required this.store,
    required this.ask,
    required this.prep,
    required this.now,
  });

  final RepairStore store;
  final AskClaude ask;
  final MediaPrep prep;
  final DateTime Function() now;

  /// Few, so that the first ones are there soon.
  static const _atOnce = 4;

  /// It draws, looks at what came out, and mends once more.
  static const _rounds = 3;

  /// Sharp on a phone held upright.
  static const _width = 1200;

  final _running = <String, Future<void>>{};

  /// Draws what [repair] still lacks, unless that goes on already.
  void start(Repair repair) {
    if (!repair.wantsPictures) return;
    _running[repair.id] ??= _draw(repair.id).whenComplete(() {
      _running.remove(repair.id);
    });
  }

  /// Done when nothing is drawn.
  Future<void> idle() async {
    while (_running.isNotEmpty) {
      await Future.wait(_running.values.toList());
    }
  }

  /// Ends the runs of repair [id].
  void kill(String id) {
    for (var round = 0; round < _rounds; round++) {
      _run(id, round).kill();
    }
  }

  LastingRun _run(String id, int round) =>
      LastingRun('${store.job(id, Job.draw).path}/$round');

  Future<void> _draw(String id) async {
    while (true) {
      var repair = store.jobStart(id, Job.draw);
      if (repair == null) {
        repair = store.read(id);
        if (repair == null || !repair.wantsPictures) return;
        if (repair.pictures == null) {
          // From now on the app waits for them.
          repair = repair.copyWith(updatedAt: repair.updatedAt, pictures: {});
          store.write(repair);
        }
        store.beginJob(repair, Job.draw);
      }
      var error = '';
      try {
        await _drawSome(repair);
      } on Exception catch (e) {
        error = '$e';
      }
      final latest = store.read(id);
      if (latest == null) return;
      store.endJob(id, Job.draw);
      if (error.isNotEmpty) {
        store.write(
          latest.copyWith(updatedAt: latest.updatedAt, pictureError: error),
        );
      }
    }
  }

  /// Draws the next few steps of [repair]. A host that goes on with it comes
  /// by the same rounds, as with a turn.
  Future<void> _drawSome(Repair repair) async {
    final id = repair.id;
    final folder = store.folder(id);
    final steps = repair.undrawn.take(_atOnce).toList();
    final first = drawPrompt(
      repair,
      steps,
      photos: [
        for (final m in repair.messages.expand((m) => m.media))
          await prep.describe(m, folder),
      ],
      earlier: _earlier(repair, steps.first),
    );
    final drawn = <int, _Drawn>{};
    var prompt = first;
    var faults = <String>[];
    for (var round = 0; round < _rounds; round++) {
      final text = await ask(
        prompt,
        folder: folder,
        log: WorkLog(now),
        run: _run(id, round),
      );
      final latest = store.read(id);
      steps.removeWhere((i) => !_isSame(repair, latest, i));
      // Deleted, or there is another guide by now.
      if (steps.isEmpty) return;
      faults = [];
      final sent = picturesIn(text);
      for (final i in steps) {
        final svg = sent[i];
        if (svg == null) {
          if (!drawn.containsKey(i)) faults.add('Step ${i + 1}: no picture');
          continue;
        }
        final png = File(
          '${store.job(id, Job.draw).path}/step-${i + 1}-$round.png',
        );
        final fault = faultOf(svg) ?? await _render(svg, png);
        if (fault == null) {
          drawn[i] = (svg: svg, png: png);
        } else {
          faults.add('Step ${i + 1}: $fault');
        }
      }
      if (round > 0 && faults.isEmpty) break;
      prompt = lookPrompt(first, {
        for (final MapEntry(key: i, value: d) in drawn.entries)
          i: (
            file: '${Job.draw.name}/${d.png.uri.pathSegments.last}',
            svg: d.svg,
          ),
      }, faults);
    }
    if (drawn.isEmpty) {
      throw ClaudeFailure('Claude could not draw it. ${faults.first}');
    }
    _show(repair, drawn);
  }

  /// Whether step [i] of [latest] is still the one that [repair] had.
  bool _isSame(Repair repair, Repair? latest, int i) {
    final steps = latest?.guide?.steps ?? const [];
    return i < steps.length && steps[i].text == repair.guide!.steps[i].text;
  }

  /// The two drawings next to step [i], so that the new ones look the same.
  Map<int, String> _earlier(Repair repair, int i) {
    final near = repair.pictures!.entries.toList()
      ..sort((a, b) => (a.key - i).abs().compareTo((b.key - i).abs()));
    return {
      for (final MapEntry(key: step, value: picture) in near.take(2))
        step: store.drawingFile(repair.id, picture).readAsStringSync(),
    };
  }

  /// Makes [png] from [svg]; gives back why that failed, or null.
  Future<String?> _render(String svg, File png) async {
    final file = File('${png.path}.svg')..writeAsStringSync(withFigures(svg));
    final ProcessResult result;
    try {
      result = await prep.run('rsvg-convert', [
        '--width', '$_width', '--output', png.path, file.path, //
      ]);
    } on ProcessException {
      throw const ClaudeFailure(
        'Your PC lacks the program "rsvg-convert", which makes the pictures. '
        'Install it: it comes with librsvg.',
      );
    }
    return result.exitCode == 0
        ? null
        : 'it cannot be drawn: ${'${result.stderr}'.trim()}';
  }

  /// Hands the pictures to the user.
  void _show(Repair repair, Map<int, _Drawn> drawn) {
    final id = repair.id;
    final latest = store.read(id);
    if (latest == null) return;
    final pictures = {...?latest.pictures};
    final stamp = now().millisecondsSinceEpoch;
    for (final MapEntry(key: i, value: d) in drawn.entries) {
      if (!_isSame(repair, latest, i)) continue;
      final name = 'step-${i + 1}-$stamp.png';
      final file = store.mediaFile(id, name)..parent.createSync();
      d.png.copySync(file.path);
      store.drawingFile(id, name)
        ..parent.createSync()
        ..writeAsStringSync(d.svg);
      pictures[i] = name;
    }
    store.write(
      latest.copyWith(updatedAt: latest.updatedAt, pictures: pictures),
    );
    // Those of an older guide.
    for (final name in store.mediaIds(id)) {
      if (name.startsWith('step-') && !pictures.containsValue(name)) {
        store.mediaFile(id, name).deleteSync();
        store.drawingFile(id, name).deleteSync();
      }
    }
  }
}
