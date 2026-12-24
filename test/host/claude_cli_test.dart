import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/work.dart';
import 'package:plainfix/host/claude_cli.dart';
import 'package:plainfix/host/lasting_run.dart';
import 'package:plainfix/host/work_log.dart';

/// Runs a small shell script in place of `claude`.
void main() {
  late Directory folder;
  late int asked;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('plainfix-cli');
    asked = 0;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  ClaudeCli cli(String script, {Duration? timeout}) {
    final file = File('${folder.path}/fake-claude')
      ..writeAsStringSync('#!/bin/sh\n$script\n');
    Process.runSync('chmod', ['+x', file.path]);
    return ClaudeCli(
      systemPrompt: 'Be plain.',
      executable: file.path,
      timeout: timeout ?? const Duration(seconds: 30),
      environment: {'PATH': Platform.environment['PATH']!},
    );
  }

  Future<String> ask(ClaudeCli cli, {String prompt = 'x', WorkLog? log}) =>
      cli.ask(
        prompt,
        folder: folder,
        log: log ?? WorkLog(),
        run: LastingRun('${folder.path}/${asked++}'),
      );

  String line(Map<String, Object?> event) => "echo '${jsonEncode(event)}'";
  Matcher fails(String why) => throwsA(
    isA<ClaudeFailure>().having((e) => '$e', 'message', contains(why)),
  );

  test('the plan pays: no key and no outer session gets through', () {
    expect(
      ClaudeCli.planEnvironment({
        'HOME': '/h',
        'ANTHROPIC_API_KEY': 'k',
        'ANTHROPIC_BASE_URL': 'u',
        'CLAUDECODE': '1',
        'CLAUDE_CONFIG_DIR': '/c',
        'CLAUDE_CODE_OAUTH_TOKEN': 't',
      }),
      {'HOME': '/h', 'CLAUDE_CONFIG_DIR': '/c', 'CLAUDE_CODE_OAUTH_TOKEN': 't'},
    );
  });

  test('gives the answer back and tells what Claude does', () async {
    final log = WorkLog();
    Map<String, Object?> live(String type, Map<String, Object?> more) => {
      'type': 'stream_event',
      'event': {'type': type, ...more},
    };
    String starts(String block) => line(
      live('content_block_start', {
        'content_block': {'type': block},
      }),
    );
    String delta(Map<String, Object?> d) =>
        line(live('content_block_delta', {'delta': d}));
    Map<String, Object?> uses(String tool, Map<String, Object?> input) => {
      'type': 'assistant',
      'message': {
        'content': [
          {'type': 'text', 'text': 'x'},
          {'type': 'tool_use', 'name': tool, 'input': input},
        ],
      },
    };
    final answer = await ask(
      cli(
        [
          'read -r asked',
          'echo a stray line',
          'echo 5',
          line({
            'type': 'system',
            'subtype': 'init',
            'apiKeySource': 'none',
            'model': 'claude-opus-5-6',
          }),
          line({
            'type': 'rate_limit_event',
            'rate_limit_info': {'status': 'allowed'},
          }),
          starts('thinking'),
          delta({
            'type': 'thinking_delta',
            'thinking': '',
            'estimated_tokens': 400,
          }),
          delta({'type': 'thinking_delta', 'thinking': 'The fan '}),
          delta({'type': 'thinking_delta', 'thinking': 'rubs.'}),
          delta({'type': 'signature_delta', 'signature': 's'}),
          starts('text'),
          delta({'type': 'text_delta', 'text': ' '}),
          delta({'type': 'text_delta', 'text': 'I look '}),
          delta({'type': 'text_delta', 'text': 'it up.'}),
          line(uses('Read', {'file_path': 'a'})),
          line(uses('Read', {'file_path': 'b'})),
          line(uses('WebSearch', {'query': 'fan noise'})),
          line(uses('WebFetch', {'url': 'https://ifixit.com/x'})),
          line(uses('WebFetch', {})),
          line(uses('Other', {})),
          starts('thinking'),
          delta({'type': 'thinking_delta', 'thinking': 'Done.'}),
          starts('text'),
          delta({'type': 'text_delta', 'text': '{"kind":'}),
          delta({'type': 'text_delta', 'text': '"talk"'}),
          r'''printf '{"type":"result","result":"%s in %s"}\n' "$asked" "$(basename "$PWD")"''',
        ].join('\n'),
      ),
      prompt: 'Hello',
      log: log,
    );
    expect(answer, 'Hello in ${folder.uri.pathSegments.reversed.elementAt(1)}');
    expect(log.by, 'Claude Opus 5.6, high effort');
    expect(log.steps.map((s) => (s.kind, s.line, s.text)), [
      (StepKind.think, 'Thinks (about 300 words)', 'The fan rubs.'),
      (StepKind.say, 'Says', 'I look it up.'),
      (StepKind.look, 'Looks at your files', ''),
      (StepKind.search, 'Searches: fan noise', ''),
      (StepKind.read, 'Reads ifixit.com', 'https://ifixit.com/x'),
      (StepKind.read, 'Reads a web page', ''),
      (StepKind.think, 'Thinks', 'Done.'),
      (StepKind.write, 'Writes its answer (14 letters)', ''),
    ]);
  });

  test('stops at once when an API key would pay', () {
    final fake = cli(
      '${line({'type': 'system', 'subtype': 'init', 'apiKeySource': 'env'})}\n'
      'exec sleep 20',
    );
    expect(ask(fake), fails('would bill an API key (env)'));
  });

  test('stops when the plan is used up', () async {
    Future<String> limit(Map<String, Object?> info) =>
        ask(cli(line({'type': 'rate_limit_event', 'rate_limit_info': info})));
    await expectLater(
      limit({'isUsingOverage': true}),
      fails('would bill extra'),
    );
    await expectLater(
      limit({'status': 'rejected', 'resetsAt': 1766600000}),
      fails('Your plan is used up until 2025-12-2'),
    );
    await expectLater(
      limit({'status': 'rejected'}),
      fails('Your plan is used up.'),
    );
  });

  test('says how a turn broke', () async {
    await expectLater(
      ask(cli(line({'type': 'result', 'is_error': true, 'result': 'z' * 400}))),
      fails('Claude could not finish: ${'z' * 300}…'),
    );
    await expectLater(
      ask(cli(line({'type': 'result', 'subtype': 'error_max_turns'}))),
      fails('error_max_turns'),
    );
    await expectLater(
      ask(cli('echo sad >&2; exit 3')),
      fails('Claude ended with code 3 and no answer. sad'),
    );
  });

  test('a turn that hangs is cut off', () {
    final fake = cli('exec sleep 20', timeout: const Duration(seconds: 1));
    expect(ask(fake), fails('took more than 0 minutes'));
  });

  test('a run that something else ends is told in plain words', () async {
    final done = expectLater(
      ask(cli('exec sleep 20')),
      fails('cut off before it had an answer'),
    );
    final run = LastingRun('${folder.path}/0');
    while (!run.isAlive) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    run.kill();
    await done;
  });

  test('a missing program is told in plain words', () {
    final none = ClaudeCli(systemPrompt: '', executable: '/no/such/claude');
    expect(
      ask(none),
      fails('did not start (No such file or directory). Install'),
    );
  });

  test('Opus 5.6 thinks hard, and lets us read along', () {
    final a = ClaudeCli(systemPrompt: 'P').arguments;
    expect(a[a.indexOf('--model') + 1], 'claude-opus-5-6');
    expect(a[a.indexOf('--effort') + 1], 'high');
    expect(a, contains('--include-partial-messages'));
    expect(a[a.indexOf('--settings') + 1], '{"showThinkingSummaries":true}');
  });

  test('Claude may read its own folder and the web, nothing else', () {
    final a = ClaudeCli(systemPrompt: 'P', model: 'm', effort: 'low').arguments;
    expect(a[a.indexOf('--tools') + 1], 'Read,WebSearch,WebFetch');
    expect(a, contains('Read(./**)'));
    expect(a[a.indexOf('--model') + 1], 'm');
    expect(a[a.indexOf('--effort') + 1], 'low');
    expect(a.last, 'P');
  });

  test('without the web it may read its own folder only', () {
    final a = ClaudeCli(systemPrompt: 'P', web: false).arguments;
    expect(a[a.indexOf('--tools') + 1], 'Read');
    expect(a.where((x) => x.contains('Web')), isEmpty);
    expect(a, contains('Read(./**)'));
  });
}
