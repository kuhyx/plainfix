import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/work.dart';
import 'package:plainfix/host/host_main.dart';
import 'package:plainfix/host/host_server.dart';
import 'package:plainfix/host/media_prep.dart';
import 'package:plainfix/host/repair_host.dart';
import 'package:plainfix/host/repair_store.dart';
import 'package:plainfix/rules/plain_rules.dart';

import '../real_http.dart';
import '../repairs.dart';

/// The whole host over real HTTP; only Claude is made up.
void main() {
  late Directory data;
  late List<String> said;

  useRealHttp();
  setUp(() {
    data = Directory.systemTemp.createTempSync('plainfix-main');
    said = [];
  });
  tearDown(() {
    data.deleteSync(recursive: true);
  });

  Future<HttpServer?> start(List<String> arguments, {AskClaude? ask}) =>
      runHost(
        arguments,
        say: said.add,
        environment: {'HOME': data.path, 'PATH': '/bin'},
        ask: ask,
      );

  Future<(int, String)> send(
    HttpServer server,
    String method,
    String path, {
    Object? body,
    String? code,
  }) async {
    final request = await HttpClient().open(
      method,
      '127.0.0.1',
      server.port,
      path,
    );
    request.headers.set('authorization', 'Bearer ${code ?? pairCode(data)}');
    if (body is String) request.write(body);
    if (body is List<int>) request.add(body);
    final response = await request.close();
    return (response.statusCode, await utf8.decodeStream(response));
  }

  CreateRepair create({List<Media> media = const []}) => CreateRepair(
    repairId: 'repair-1',
    at: t0,
    device: const Device(name: 'Fan'),
    text: 'Loud',
    media: media,
  );

  test('files go in and out, and an op starts a turn', () async {
    final gate = Completer<void>();
    final server = (await start(
      ['--port', '0', '--data', data.path],
      ask: (prompt, {required folder, required log, required run}) async {
        log.put(StepKind.think, 'Thinks', text: 'It is gas.');
        await gate.future;
        return '{"kind":"stop","message":"Call a pro."}';
      },
    ))!;
    addTearDown(() => server.close(force: true));
    expect(said.join('\n'), contains('http://127.0.0.1:${server.port}'));
    expect(said.last, '  code: ${pairCode(data)}');

    const media = [Media('abcd.jpg', MediaKind.photo)];
    final op = jsonEncode(create(media: media).toJson());
    final (early, why) = await send(server, 'POST', '/api/ops', body: op);
    expect(early, 400);
    expect(why, 'send these files first: [abcd.jpg]');

    const file = '/api/media/repair-1/abcd.jpg';
    expect((await send(server, 'GET', file)).$1, 404);
    expect(await send(server, 'GET', '/api/media/repair-1'), (200, '[]'));
    expect((await send(server, 'PUT', file, body: [104, 105])).$1, 200);
    // One that is still on its way does not count.
    File('${data.path}/repairs/repair-1/media/abce.jpg.part')
        .writeAsStringSync('h');
    expect(await send(server, 'GET', '/api/media/repair-1'), (
      200,
      '["abcd.jpg"]',
    ));
    expect(await send(server, 'GET', file), (200, 'hi'));

    final (status, body) = await send(server, 'POST', '/api/ops', body: op);
    expect(status, 200);
    expect((jsonDecode(body) as Map)['status'], 'thinking');

    const work = '/api/work/repair-1';
    Work? seen;
    await Future.doWhile(() async {
      final (_, body) = await send(server, 'GET', work);
      seen = Work.fromJson((jsonDecode(body) as Map).cast());
      return seen!.steps.last.kind != StepKind.think;
    });
    expect(seen!.steps.last.text, 'It is gas.');
    final (_, news) = await send(
      server,
      'GET',
      '$work?run=${seen!.run}&from=${seen!.steps.length}',
    );
    expect((jsonDecode(news) as Map)['steps'], hasLength(1));
    gate.complete();

    await Future.doWhile(() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return (await send(
        server,
        'GET',
        '/api/repairs',
      )).$2.contains('thinking');
    });
    expect(
      (await send(server, 'GET', '/api/repairs')).$2,
      allOf(contains('"stopped"'), contains('"progress":""')),
    );
    expect(await send(server, 'GET', work), (200, 'null'));
    final gone = jsonEncode(
      DeleteRepair(repairId: 'repair-1', at: t0).toJson(),
    );
    expect(await send(server, 'POST', '/api/ops', body: gone), (200, 'null'));
  });

  test('strangers and odd requests are turned away', () async {
    final server = (await start(['--port', '0', '--data', data.path]))!;
    addTearDown(() => server.close(force: true));
    expect((await send(server, 'GET', '/api/repairs', code: 'x')).$1, 401);
    expect((await send(server, 'GET', '/other')).$1, 404);
    expect(
      (await send(server, 'PUT', '/api/media/..%2Fx/abcd.jpg', body: 'x')).$1,
      404,
    );
    expect((await send(server, 'POST', '/api/ops', body: '[]')).$1, 400);
    expect((await send(server, 'POST', '/api/ops', body: 'no')).$1, 400);
  });

  test('a file over the limit leaves nothing behind', () async {
    final store = RepairStore(Directory('${data.path}/repairs'));
    final server = await HostServer(
      RepairHost(
        store: store,
        ask: (_, {required folder, required log, required run}) async => '',
        prep: const MediaPrep(),
        rules: const PlainRules({}),
      ),
      code: pairCode(data),
      maxUpload: 3,
    ).listen(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    const path = '/api/media/repair-1/abcd.jpg';
    expect(await send(server, 'PUT', path, body: 'four'), (
      400,
      'file too large',
    ));
    expect(store.mediaFile('repair-1', 'abcd.jpg').parent.listSync(), isEmpty);

    // A folder in the file's place breaks the disk write.
    Directory(store.mediaFile('repair-1', 'abcd.jpg').path).createSync();
    expect((await send(server, 'PUT', path, body: 'x')).$1, 500);
  });

  test('a host that stops lets a file on its way arrive', () async {
    final server = (await start(['--port', '0', '--data', data.path]))!;
    final request = await HttpClient().open(
      'PUT',
      '127.0.0.1',
      server.port,
      '/api/media/repair-1/abcd.jpg',
    );
    request.headers.set('authorization', 'Bearer ${pairCode(data)}');
    request.write('h');
    await request.flush();
    while (server.connectionsInfo().active == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    final port = server.port;
    // One that takes too long does not hold the stop up.
    await closeHost(server, patience: Duration.zero);
    expect(server.connectionsInfo().active, 1);

    final closed = closeHost(server);
    await expectLater(
      Socket.connect('127.0.0.1', port),
      throwsA(isA<SocketException>()),
    );
    request.write('i');
    expect((await request.close()).statusCode, 200);
    await closed;
    expect(
      File('${data.path}/repairs/repair-1/media/abcd.jpg').readAsStringSync(),
      'hi',
    );
  });

  test('--lan lists the addresses a phone can use', () async {
    final server = (await start([
      '--lan',
      '--port',
      '0',
      '--data',
      data.path,
    ]))!;
    addTearDown(() => server.close(force: true));
    expect(server.address.address, '0.0.0.0');
    expect(said.length, greaterThanOrEqualTo(3));
  });

  test('nets that end at this PC are not offered to the phone', () {
    const nets = ['wlan0', 'enp3s0', 'wg0', 'docker0', 'br-53aa', 'veth1'];
    expect(nets.where(phoneCanReach), ['wlan0', 'enp3s0', 'wg0']);
  });

  test('help and wrong options start nothing', () async {
    expect(await start(['--help']), isNull);
    expect(await runHost(['--help'], say: said.add), isNull);
    expect(said.last, contains('--lan'));
    expect(await start(['--port', 'x']), isNull);
    expect(await start(['--nope']), isNull);
    expect(said.last, contains('nope'));
  });

  test('the code is made once and only the user can read it', () {
    final code = pairCode(data);
    expect(code, matches(RegExp(r'^([a-z2-9]{4}-){3}[a-z2-9]{4}$')));
    expect(pairCode(data), code);
    final mode = File('${data.path}/code').statSync().modeString();
    expect(mode, 'rw-------');
  });

  test('the data folder follows the desktop rules', () {
    expect(dataFolder({'HOME': '/h'}).path, '/h/.local/share/plainfix');
    expect(
      dataFolder({'HOME': '/h', 'XDG_DATA_HOME': '/d'}).path,
      '/d/plainfix',
    );
  });
}
