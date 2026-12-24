import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/json_read.dart';

typedef StartProcess = Future<Process> Function(
  String executable,
  List<String> arguments, {
  String? workingDirectory,
  Map<String, String>? environment,
  bool includeParentEnvironment,
});

/// A turn that gave no reply, in words the user can act on.
class ClaudeFailure implements Exception {
  const ClaudeFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Runs one turn with the `claude` program that is signed in on this PC, so
/// it counts against the subscription and never against an API key.
class ClaudeCli {
  ClaudeCli({
    required this.systemPrompt,
    this.executable = 'claude',
    this.model = 'opus',
    this.effort = 'high',
    this.timeout = const Duration(minutes: 40),
    Map<String, String>? environment,
    this.start = Process.start,
  }) : environment = planEnvironment(environment ?? Platform.environment);

  final String systemPrompt;
  final String executable;
  final String model;
  final String effort;
  final Duration timeout;
  final Map<String, String> environment;
  final StartProcess start;

  /// [all] without what would bill an API key, send the turn elsewhere, or tie
  /// it to a Claude session this program was started from.
  static Map<String, String> planEnvironment(Map<String, String> all) => {
    for (final MapEntry(:key, :value) in all.entries)
      if (_keep.contains(key) ||
          !(key.startsWith('ANTHROPIC_') || key.startsWith('CLAUDE')))
        key: value,
  };
  static const _keep = {'CLAUDE_CONFIG_DIR', 'CLAUDE_CODE_OAUTH_TOKEN'};

  /// It may look at the files in its own folder and at the web; nothing else.
  List<String> get arguments => [
    '-p',
    '--output-format',
    'stream-json',
    '--verbose',
    '--model',
    model,
    '--effort',
    effort,
    '--permission-mode',
    'dontAsk',
    '--tools',
    'Read,WebSearch,WebFetch',
    '--allowedTools',
    'Read(./**)',
    'WebSearch',
    'WebFetch',
    '--setting-sources',
    '',
    '--strict-mcp-config',
    '--disable-slash-commands',
    '--no-session-persistence',
    '--system-prompt',
    systemPrompt,
  ];

  /// Claude's answer to [prompt], reading files under [folder]. [onProgress]
  /// hears what it is doing.
  Future<String> ask(
    String prompt, {
    required Directory folder,
    void Function(String doing)? onProgress,
  }) async {
    final Process process;
    try {
      process = await start(
        executable,
        arguments,
        workingDirectory: folder.path,
        environment: environment,
        includeParentEnvironment: false,
      );
    } on ProcessException catch (e) {
      throw ClaudeFailure(
        'The "$executable" program did not start (${e.message}). Install '
        'Claude Code on this PC and sign in with your plan.',
      );
    }
    final turn = _Turn(onProgress ?? (_) {});
    final timer = Timer(timeout, () {
      turn.failure ??= 'Claude took more than ${timeout.inMinutes} minutes.';
      process.kill(ProcessSignal.sigkill);
    });
    try {
      final errors = process.stderr.transform(utf8.decoder).join();
      process.stdin.write(prompt);
      // A program that ends before it reads its input breaks the pipe; its
      // exit code tells the story.
      await process.stdin.close().catchError((Object _) {});
      await for (final line
          in process.stdout
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        turn.read(line);
        if (turn.failure != null) process.kill(ProcessSignal.sigkill);
      }
      final code = await process.exitCode;
      final said = (await errors).trim();
      if (turn.failure != null) throw ClaudeFailure(turn.failure!);
      final answer = turn.answer;
      if (answer != null) return answer;
      throw ClaudeFailure(
        'Claude ended with code $code and no answer. '
                '${said.isEmpty ? '' : _cut(said, 300)}'
            .trim(),
      );
    } finally {
      timer.cancel();
    }
  }
}

/// Reads the stream of one turn.
class _Turn {
  _Turn(this.onProgress);

  final void Function(String) onProgress;
  String? answer;
  String? failure;

  void read(String line) {
    final Object? event;
    try {
      event = jsonDecode(line);
    } on FormatException {
      return; // A stray line of plain text is not part of the stream.
    }
    if (event is! Map) return;
    final e = event.cast<String, Object?>();
    switch (e['type']) {
      case 'system' when e['subtype'] == 'init':
        final key = e['apiKeySource'] ?? 'none';
        if (key != 'none') {
          failure =
              'Claude would bill an API key ($key), not your plan. '
              'Run "claude" and sign in with your plan.';
        }
      case 'rate_limit_event':
        final info = (e['rate_limit_info'] as Map? ?? {})
            .cast<String, Object?>();
        if (info.flag('isUsingOverage')) {
          failure =
              'Your plan is used up and Claude would bill extra. Stopped.';
        } else if (info['status'] == 'rejected') {
          failure = 'Your plan is used up${_until(info['resetsAt'])}.';
        }
      case 'assistant':
        final message = e['message'] as Map? ?? {};
        for (final block in message['content'] as List? ?? const []) {
          if (block is Map && block['type'] == 'tool_use') {
            final doing = _doing(block.cast());
            if (doing != null) onProgress(doing);
          }
        }
      case 'result':
        final text = e['result'];
        if (e['is_error'] == true || text is! String) {
          failure ??=
              'Claude could not finish: ${_cut('${text ?? e['subtype']}', 300)}';
        } else {
          answer = text;
        }
    }
  }

  static String _until(Object? epoch) => epoch is int
      ? ' until ${DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toString().substring(0, 16)}'
      : '';

  static String? _doing(Json tool) {
    final input = (tool['input'] as Map? ?? {}).cast<String, Object?>();
    return switch (tool['name']) {
      'Read' => 'Looks at your files',
      'WebSearch' => 'Searches: ${input['query']}',
      'WebFetch' =>
        'Reads ${Uri.tryParse('${input['url']}')?.host ?? 'a web page'}',
      _ => null,
    };
  }
}

String _cut(String text, int max) =>
    text.length <= max ? text : '${text.substring(0, max)}…';
