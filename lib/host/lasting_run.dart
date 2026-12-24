import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// One run of a program that goes on when the host stops, say for an update.
/// It talks to files, not to pipes: the next host reads on from them.
class LastingRun {
  /// [base] is the path of its files, each with an ending of its own.
  const LastingRun(this.base);

  final String base;

  /// Runs "$@" on the files at $0 and writes its exit code last. TERM ends the
  /// program and leaves no code: the run was cut off. The number is told only
  /// once TERM does that.
  static const _script = r'''
trap 'kill -9 $!; exit' TERM
echo $$ >"$0.pid"
"$@" <"$0.in" >"$0.out" 2>"$0.err" &
wait $!
echo $? >"$0.code.new" && mv "$0.code.new" "$0.code"
''';

  static const _look = Duration(milliseconds: 100);

  File _file(String ending) => File('$base.$ending');

  String _read(String ending) {
    try {
      return _file(ending).readAsStringSync().trim();
    } on FileSystemException {
      return '';
    }
  }

  /// The program's exit code; null while it runs, or when it was cut off.
  int? get code => int.tryParse(_read('code'));

  String get errors => _read('err');

  /// Whether it still runs. A PC that was started anew gives the same numbers
  /// to other programs, so this one must name our files too.
  bool get isAlive {
    final pid = int.tryParse(_read('pid'));
    if (pid == null) return false;
    try {
      return File('/proc/$pid/cmdline').readAsStringSync().contains(base);
    } on FileSystemException {
      return false;
    }
  }

  /// Starts the program, unless an earlier host did. A run that was cut off,
  /// say by a restart of the PC, starts again. When the folder of its files is
  /// gone, for the user has deleted the repair, this or [lines] throws.
  Future<void> start(
    String executable,
    List<String> arguments, {
    required String input,
    required Directory folder,
    required Map<String, String> environment,
  }) async {
    final ended = code;
    // Over 128 a signal ended it, not the program itself.
    if (isAlive || (ended != null && ended <= 128)) return;
    for (final ending in ['pid', 'code']) {
      if (_file(ending).existsSync()) _file(ending).deleteSync();
    }
    _file('in').writeAsStringSync(input);
    _file('out').writeAsStringSync('');
    await Process.start(
      '/bin/sh',
      ['-c', _script, base, executable, ...arguments],
      workingDirectory: folder.path,
      environment: environment,
      includeParentEnvironment: false,
      mode: ProcessStartMode.detached,
    );
    while (_read('pid').isEmpty && _file('in').existsSync()) {
      await Future<void>.delayed(_look);
    }
  }

  /// What it wrote so far, then what it writes; done when it has ended.
  Stream<String> get lines => _output()
      .transform(const Utf8Decoder(allowMalformed: true))
      .transform(const LineSplitter());

  Stream<List<int>> _output() async* {
    final file = await _file('out').open();
    try {
      while (true) {
        // Asked before the read, so the last words are not missed.
        final ended = !isAlive;
        while (true) {
          final piece = await file.read(1 << 16);
          if (piece.isEmpty) break;
          yield piece;
        }
        if (ended) return;
        await Future<void>.delayed(_look);
      }
    } finally {
      await file.close();
    }
  }

  /// Ends the program, if it still runs.
  void kill() {
    if (isAlive) Process.killPid(int.parse(_read('pid')));
  }
}
