import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/host/claude_cli.dart';

/// Runs a small shell script in place of `claude`.
void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('plainfix-cli'));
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
    final heard = <String>[];
    Map<String, Object?> uses(String tool, Map<String, Object?> input) => {
      'type': 'assistant',
      'message': {
        'content': [
          {'type': 'text', 'text': 'x'},
          {'type': 'tool_use', 'name': tool, 'input': input},
        ],
      },
    };
    final answer = await cli(
      [
        'read -r asked',
        'echo a stray line',
        'echo 5',
        line({'type': 'system', 'subtype': 'init', 'apiKeySource': 'none'}),
        line({
          'type': 'rate_limit_event',
          'rate_limit_info': {'status': 'allowed'},
        }),
        line(uses('Read', {'file_path': 'a'})),
        line(uses('WebSearch', {'query': 'fan noise'})),
        line(uses('WebFetch', {'url': 'https://ifixit.com/x'})),
        line(uses('Other', {})),
        r'''printf '{"type":"result","result":"%s in %s"}\n' "$asked" "$(basename "$PWD")"''',
      ].join('\n'),
    ).ask('Hello', folder: folder, onProgress: heard.add);
    expect(answer, 'Hello in ${folder.uri.pathSegments.reversed.elementAt(1)}');
    expect(heard, [
      'Looks at your files',
      'Searches: fan noise',
      'Reads ifixit.com',
    ]);
  });

  test('stops at once when an API key would pay', () {
    final fake = cli(
      '${line({'type': 'system', 'subtype': 'init', 'apiKeySource': 'env'})}\n'
      'exec sleep 20',
    );
    expect(fake.ask('x', folder: folder), fails('would bill an API key (env)'));
  });

  test('stops when the plan is used up', () async {
    Future<String> limit(Map<String, Object?> info) =>
        cli(line({'type': 'rate_limit_event', 'rate_limit_info': info}))
            .ask('x', folder: folder);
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
      cli(line({'type': 'result', 'is_error': true, 'result': 'z' * 400}))
          .ask('x', folder: folder),
      fails('Claude could not finish: ${'z' * 300}…'),
    );
    await expectLater(
      cli(line({'type': 'result', 'subtype': 'error_max_turns'}))
          .ask('x', folder: folder),
      fails('error_max_turns'),
    );
    await expectLater(
      cli('echo sad >&2; exit 3').ask('x', folder: folder),
      fails('Claude ended with code 3 and no answer. sad'),
    );
  });

  test('a turn that hangs is cut off', () {
    final fake = cli('exec sleep 20', timeout: const Duration(seconds: 1));
    expect(fake.ask('x', folder: folder), fails('took more than 0 minutes'));
  });

  test('a missing program is told in plain words', () {
    final none = ClaudeCli(systemPrompt: '', executable: '/no/such/claude');
    expect(none.ask('x', folder: folder), fails('did not start'));
  });

  test('Claude may read its own folder and the web, nothing else', () {
    final a = ClaudeCli(systemPrompt: 'P', model: 'm', effort: 'low').arguments;
    expect(a[a.indexOf('--tools') + 1], 'Read,WebSearch,WebFetch');
    expect(a, contains('Read(./**)'));
    expect(a[a.indexOf('--model') + 1], 'm');
    expect(a[a.indexOf('--effort') + 1], 'low');
    expect(a.last, 'P');
  });
}
