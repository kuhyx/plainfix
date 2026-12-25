import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/host/lasting_run.dart';

void main() {
  late Directory folder;
  late LastingRun run;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('plainfix-run');
    run = LastingRun('${folder.path}/0');
  });
  tearDown(() {
    run.kill();
    folder.deleteSync(recursive: true);
  });

  /// As a host does it: [script] notes each start in the file `starts`.
  Future<void> start(String script) => LastingRun(run.base).start(
    'sh',
    ['-c', 'echo x >>starts; $script'],
    input: 'Hello',
    folder: folder,
    environment: {'PATH': Platform.environment['PATH']!},
  );
  int starts() => File('${folder.path}/starts').readAsLinesSync().length;

  test('the next host goes on with a run, and finds one that ended', () async {
    const script =
        r'read -r a; echo "$a"; while [ ! -e go ]; do sleep 0.02; done; echo two';
    await start(script);
    expect(await run.lines.first, 'Hello');
    expect(run.isAlive, isTrue);
    expect(run.code, isNull);

    await start(script);
    File('${folder.path}/go').createSync();
    expect(await run.lines.toList(), ['Hello', 'two']);
    expect((run.isAlive, run.code), (false, 0));

    await start(script);
    expect(await run.lines.toList(), ['Hello', 'two']);
    expect(starts(), 1);
  });

  test('a run that was cut off starts again', () async {
    final noted = File('${folder.path}/starts');
    await start('exec sleep 20');
    // On a busy PC the kill came before the script had noted its start.
    while (!noted.existsSync() || noted.lengthSync() == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    run.kill();
    expect(await run.lines.toList(), isEmpty);
    expect((run.isAlive, run.code), (false, null));

    await start(r'kill -9 $$');
    await run.lines.drain<void>();
    expect(run.code, 137);

    await start('echo sad >&2; exit 3');
    await run.lines.drain<void>();
    expect((run.code, run.errors), (3, 'sad'));
    expect(starts(), 3);
  });

  test('a run whose folder was deleted does not start', () async {
    run = LastingRun('${folder.path}/gone/0');
    await expectLater(start('true'), throwsA(isA<FileSystemException>()));
    expect(File('${folder.path}/starts').existsSync(), isFalse);
  });

  test('a run whose folder is deleted while it starts ends', () async {
    final turn = Directory('${folder.path}/turn')..createSync();
    run = LastingRun('${turn.path}/0');
    final started = start('sleep 20');
    turn.deleteSync(recursive: true);
    await started;
    await expectLater(run.lines.toList(), throwsA(isA<FileSystemException>()));
    expect(File('${folder.path}/starts').existsSync(), isFalse);
  });

  test("another program with the run's number is not the run", () async {
    File('${run.base}.pid').writeAsStringSync('$pid');
    expect(run.isAlive, isFalse);
    run.kill();
  });
}
