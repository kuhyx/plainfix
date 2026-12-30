import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/turn.dart';
import '../core/json_read.dart';
import '../core/work.dart';
import 'lasting_run.dart';
import 'work_log.dart';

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
    this.model = claudeModel,
    this.effort = claudeEffort,
    this.web = true,
    this.timeout = turnTime,
    Map<String, String>? environment,
  }) : environment = planEnvironment(environment ?? Platform.environment);

  final String systemPrompt;
  final String executable;
  final String model;
  final String effort;

  /// Whether it may search and read the web.
  final bool web;
  final Duration timeout;
  final Map<String, String> environment;

  /// [all] without what would bill an API key, send the turn elsewhere, or tie
  /// it to a Claude session this program was started from.
  static Map<String, String> planEnvironment(Map<String, String> all) => {
    for (final MapEntry(:key, :value) in all.entries)
      if (_keep.contains(key) ||
          !(key.startsWith('ANTHROPIC_') || key.startsWith('CLAUDE')))
        key: value,
  };
  static const _webTools = ['WebSearch', 'WebFetch'];
  static const _keep = {'CLAUDE_CONFIG_DIR', 'CLAUDE_CODE_OAUTH_TOKEN'};

  /// It may look at the files in its own folder and, with [web], at the web;
  /// nothing else.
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
    ['Read', if (web) ..._webTools].join(','),
    '--allowedTools',
    'Read(./**)',
    if (web) ..._webTools,
    '--setting-sources',
    '',
    '--strict-mcp-config',
    '--disable-slash-commands',
    '--no-session-persistence',
    '--system-prompt',
    systemPrompt,
  ];

  /// Claude's answer to [prompt], reading files under [folder]. What it does
  /// and thinks on the way goes to [log]. When a host that has stopped since
  /// has started [run], this goes on with it.
  Future<String> ask(
    String prompt, {
    required Directory folder,
    required WorkLog log,
    required LastingRun run,
  }) async {
    await run.start(
      executable,
      arguments,
      input: prompt,
      folder: folder,
      environment: environment,
    );
    final turn = _Turn(log, effort);
    final timer = Timer(timeout, () {
      turn.failure ??= 'Timeout: ${timeout.inMinutes} min';
      run.kill();
    });
    try {
      await for (final line in run.lines) {
        turn.read(line);
        if (turn.failure != null) run.kill();
      }
    } finally {
      timer.cancel();
    }
    if (turn.failure != null) throw ClaudeFailure(turn.failure!);
    final answer = turn.answer;
    if (answer != null) return answer;
    final code = run.code;
    final said = _cut(run.errors, 300);
    // What the shell answers when it cannot start a program.
    if (code == 126 || code == 127) {
      throw ClaudeFailure('Install: $executable (${said.split(': ').last})');
    }
    throw ClaudeFailure(code == null ? 'Cutoff' : 'Exit: $code $said'.trim());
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
          failure = 'Login: claude ($key)';
        }
        log.by =
            '${modelName(e['model'] as String? ?? 'Claude')}, '
            '$effort effort';
      case 'rate_limit_event':
        final info = (e['rate_limit_info'] as Map? ?? {})
            .cast<String, Object?>();
        if (info.flag('isUsingOverage')) {
          failure = 'Quota: extra';
        } else if (info['status'] == 'rejected') {
          failure = 'Quota${_until(info['resetsAt'])}';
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
          failure ??= 'Unfinished: ${_cut('${text ?? e['subtype']}', 300)}';
        } else {
          answer = text;
        }
    }
  }

  static String _until(Object? epoch) => epoch is int
      ? ': ${DateTime.fromMillisecondsSinceEpoch(epoch * 1000).toString().substring(0, 16)}'
      : '';

  void _tool(Json tool) {
    final input = (tool['input'] as Map? ?? {}).cast<String, Object?>();
    switch (tool['name']) {
      case 'Read':
        log.put(StepKind.look, 'Looks');
      case 'WebSearch':
        log.put(StepKind.search, 'Searches: ${input['query']}');
      case 'WebFetch':
        final url = '${input['url'] ?? ''}';
        final site = Uri.tryParse(url)?.host ?? '';
        log.put(
          StepKind.read,
          'Reads ${site.isEmpty ? 'web' : site}',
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
              _note(StepKind.write, 'Writes (${text.length})');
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
