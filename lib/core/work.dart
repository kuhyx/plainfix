import 'json_read.dart';

/// What sort of thing a step of Claude's work is.
enum StepKind { stage, think, look, search, read, say, write }

/// One thing done in a turn. The last one still goes on, so it can grow.
class WorkStep {
  const WorkStep(this.kind, this.line, {this.text = '', this.at = 0});

  /// A kind this app does not know yet counts as a plain stage.
  factory WorkStep.fromJson(Json j) => WorkStep(
    StepKind.values.asNameMap()[j['kind']] ?? StepKind.stage,
    j.str('line'),
    text: j.optStr('text'),
    at: j.optInt('at') ?? 0,
  );

  final StepKind kind;

  /// What is done, in one line.
  final String line;

  /// More about it: Claude's own words, or the address of a web page.
  final String text;

  /// Seconds from the start of the work.
  final int at;

  Json toJson() => {'kind': kind.name, 'line': line, 'text': text, 'at': at};
}

/// All that was done on a repair since its turn began.
class Work {
  const Work({
    required this.run,
    this.by = '',
    this.seconds = 0,
    this.steps = const [],
  });

  /// Reads what the PC sent: the steps from number `from` on. The ones before
  /// it are in [before], which this app has already.
  factory Work.fromJson(Json j, [Work? before]) => Work(
    run: j.str('run'),
    by: j.optStr('by'),
    seconds: j.optInt('seconds') ?? 0,
    steps: [
      ...?before?.steps.take(j.optInt('from') ?? 0),
      ...j.objects('steps', WorkStep.fromJson),
    ],
  );

  /// Names this piece of work; another turn has another name.
  final String run;

  /// Which Claude does it, and how hard it thinks.
  final String by;

  /// How long it has gone on.
  final int seconds;
  final List<WorkStep> steps;
}

/// The model [id] as people say it: "claude-opus-5-6" is "Claude Opus 5.6".
String modelName(String id) {
  final m = RegExp(r'^claude-([a-z]+)-(\d+)(?:-(\d{1,2})(?!\d))?')
      .firstMatch(id);
  if (m == null) return id;
  final family = '${m[1]![0].toUpperCase()}${m[1]!.substring(1)}';
  return 'Claude $family ${[m[2], ?m[3]].join('.')}';
}
