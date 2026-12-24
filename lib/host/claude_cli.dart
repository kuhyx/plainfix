import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/json_read.dart';
import '../core/work.dart';
import 'work_log.dart';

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
    this.model = defaultModel,
    this.effort = defaultEffort,
    this.timeout = const Duration(minutes: 40),
    Map<String, String>? environment,
    this.start = Process.start,
  }) : environment = planEnvironment(environment ?? Platform.environment);

  static const defaultModel = 'claude-opus-5-6';
  static const defaultEffort = 'high';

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
    // Each word as it comes, and Claude's thoughts in words; without the
    // setting the thoughts come empty.
    '--include-partial-messages',
    '--settings',
    '{"showThinkingSummaries":true}',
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

  /// Claude's answer to [prompt], reading files under [folder]. What it does
  /// and thinks on the way goes to [log].
  Future<String> ask(
    String prompt, {
    required Directory folder,
    required WorkLog log,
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
    final turn = _Turn(log, effort);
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
  _Turn(this.log, this.effort);

  final WorkLog log;
  final String effort;
  String? answer;
  String? failure;

  /// The words of the block that comes in now, and how much Claude thought to
  /// get to them: they are only a short form of its thoughts.
  final _words = StringBuffer();
  int _tokens = 0;

  /// Whether the block that comes in now has a step in the log.
  bool _noted = false;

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
        log.by =
            '${modelName(e['model'] as String? ?? 'Claude')}, '
            '$effort effort';
      case 'rate_limit_event':
        final info = (e['rate_limit_info'] as Map? ?? {})
            .cast<String, Object?>();
        if (info.flag('isUsingOverage')) {
          failure =
              'Your plan is used up and Claude would bill extra. Stopped.';
        } else if (info['status'] == 'rejected') {
          failure = 'Your plan is used up${_until(info['resetsAt'])}.';
        }
      case 'stream_event':
        _live((e['event'] as Map? ?? {}).cast());
      case 'assistant':
        final message = e['message'] as Map? ?? {};
        for (final block in message['content'] as List? ?? const []) {
          if (block is Map && block['type'] == 'tool_use') {
            _tool(block.cast());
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

  void _tool(Json tool) {
    final input = (tool['input'] as Map? ?? {}).cast<String, Object?>();
    switch (tool['name']) {
      case 'Read':
        log.put(StepKind.look, 'Looks at your files');
      case 'WebSearch':
        log.put(StepKind.search, 'Searches: ${input['query']}');
      case 'WebFetch':
        final url = '${input['url'] ?? ''}';
        final site = Uri.tryParse(url)?.host ?? '';
        log.put(
          StepKind.read,
          'Reads ${site.isEmpty ? 'a web page' : site}',
          text: url,
        );
    }
  }

  /// Takes in a piece of what Claude thinks or writes.
  void _live(Json event) {
    switch (event['type']) {
      case 'content_block_start':
        _words.clear();
        _tokens = 0;
        _noted = false;
        final block = event['content_block'] as Map? ?? {};
        if (block['type'] == 'thinking') _note(StepKind.think, 'Thinks');
      case 'content_block_delta':
        final delta = (event['delta'] as Map? ?? {}).cast<String, Object?>();
        switch (delta['type']) {
          case 'thinking_delta':
            _words.write(delta['thinking'] ?? '');
            _tokens += delta['estimated_tokens'] as int? ?? 0;
            // Four tokens are about three words.
            final words = _tokens * 3 ~/ 4;
            _note(
              StepKind.think,
              words == 0 ? 'Thinks' : 'Thinks (about $words words)',
              text: _words.toString().trim(),
            );
          case 'text_delta':
            _words.write(delta['text'] ?? '');
            final text = _words.toString().trim();
            if (text.isEmpty) return;
            // The answer itself is JSON, no use to a reader.
            if (text.startsWith(RegExp('[{`]'))) {
              _note(
                StepKind.write,
                'Writes its answer (${text.length} letters)',
              );
            } else {
              _note(StepKind.say, 'Says', text: text);
            }
        }
    }
  }

  void _note(StepKind kind, String line, {String text = ''}) {
    log.put(kind, line, text: text, grows: _noted);
    _noted = true;
  }
}

String _cut(String text, int max) =>
    text.length <= max ? text : '${text.substring(0, max)}…';
