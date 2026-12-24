import 'dart:io';

import '../core/json_read.dart';
import '../core/work.dart';

/// Notes what is done in a turn while it is done, for the app to show.
class WorkLog {
  /// A host that goes on with the turn of one before it puts the same steps
  /// again; [times] is the file that tells both when each step began.
  WorkLog([this._now = DateTime.now, File? times]) : _file = times {
    if (times != null && times.existsSync()) {
      _times.addAll(times.readAsLinesSync().map(int.tryParse).nonNulls);
    }
    _start = DateTime.fromMicrosecondsSinceEpoch(
      _time(0, () => _now().microsecondsSinceEpoch),
    );
  }

  final DateTime Function() _now;
  final File? _file;
  late final DateTime _start;
  final _steps = <WorkStep>[];

  /// The start of the work, in microseconds, then the second of each step.
  final _times = <int>[];

  int _time(int index, int Function() now) {
    if (index == _times.length) {
      _times.add(now());
      _file?.writeAsStringSync('${_times.last}\n', mode: FileMode.append);
    }
    return _times[index];
  }

  /// Which Claude does the work, and how hard it thinks.
  String by = '';

  List<WorkStep> get steps => List.unmodifiable(_steps);

  /// What is done right now, in one line.
  String get line => _steps.isEmpty ? '' : _steps.last.line;

  int get _seconds => _now().difference(_start).inSeconds;

  /// Notes a step. With [grows] it is the newest step, which got further.
  void put(StepKind kind, String line, {String text = '', bool grows = false}) {
    // Ten photos read one by one are one step to the user.
    if (!grows && text.isEmpty && line == this.line) return;
    final at = grows
        ? _steps.removeLast().at
        : _time(_steps.length + 1, () => _seconds);
    _steps.add(WorkStep(kind, line, text: text, at: at));
  }

  /// What an app that has [from] steps of the work [run] does not know yet.
  Json since(String run, int from) {
    final mine = '${_start.microsecondsSinceEpoch}';
    // The last step the app has may have grown.
    final first = run == mine ? (from - 1).clamp(0, _steps.length) : 0;
    return {
      'run': mine,
      'by': by,
      'seconds': _seconds,
      'from': first,
      'steps': [for (final s in _steps.skip(first)) s.toJson()],
    };
  }
}
