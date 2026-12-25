import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/cli/cli.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/host/host_server.dart';
import 'package:plainfix/host/media_prep.dart';
import 'package:plainfix/host/repair_host.dart';
import 'package:plainfix/host/repair_store.dart';
import 'package:plainfix/rules/plain_rules.dart';

import '../guides.dart';
import '../real_http.dart';
import '../repairs.dart';

/// The command line against the real host; only Claude is made up.
void main() {
  late Directory data;
  late RepairStore store;
  late RepairHost host;
  late HttpServer server;
  late List<String> said;
  late List<String> told;

  /// What Claude answers, after some time that the test may use.
  late Future<String> Function() answer;

  const talk = '{"kind":"talk","message":"All is well."}';

  useRealHttp();
  setUp(() async {
    data = Directory.systemTemp.createTempSync('plainfix-cli');
    Directory('${data.path}/plainfix').createSync();
    File('${data.path}/plainfix/code').writeAsStringSync('abcd\n');
    store = RepairStore(Directory('${data.path}/plainfix/repairs'));
    answer = () async => talk;
    host = RepairHost(
      store: store,
      ask: (_, {required folder, required log, required run}) => answer(),
      prep: MediaPrep(speechModel: File('${data.path}/none')),
      rules: PlainRules({'you'}),
    );
    server = await HostServer(
      host,
      code: 'abcd',
    ).listen(InternetAddress.loopbackIPv4, 0);
    said = [];
    told = [];
  });
  tearDown(() async {
    await host.idle();
    await server.close(force: true);
    data.deleteSync(recursive: true);
  });

  Future<int> cli(List<String> arguments, {Map<String, String>? environment}) {
    said.clear();
    told.clear();
    return runCli(
      ['--url', 'http://127.0.0.1:${server.port}', ...arguments],
      say: said.add,
      tell: told.add,
      environment: environment ?? {'XDG_DATA_HOME': data.path},
      pause: const Duration(milliseconds: 5),
    );
  }

  /// Expects that [arguments] fail and say [why].
  Future<void> fails(List<String> arguments, String why, {int code = 1}) async {
    expect(await cli(arguments), code, reason: '$arguments');
    expect(told.join('\n'), contains(why));
  }

  test('a guide is found by its id, the start of it, or its title', () async {
    store
      ..write(aRepair(id: 'aaaa-1', updatedAt: t0.add(const Duration(days: 1))))
      ..write(
        aRepair(
          id: 'aaaa-2',
          guide: goodGuide(title: 'Fix the lamp'),
        ),
      );
    expect(await cli(['list']), 0);
    expect(said, [
      'aaaa-1  ready  0/2 steps  0/2 pictures  1 to get  Fix the port',
      'aaaa-2  ready  0/2 steps  0/2 pictures  1 to get  Fix the lamp',
    ]);
    for (final name in ['aaaa-2', 'LAMP']) {
      expect(await cli(['--json', 'show', name]), 0);
      final repair = Repair.fromJson((jsonDecode(said.single) as Map).cast());
      expect(repair.id, 'aaaa-2');
    }
    expect(await cli(['--json', 'list']), 0);
    expect(jsonDecode(said.single), hasLength(2));
    await fails(['show', 'aaaa'], '"aaaa" can mean:\n  aaaa-1  Fix the port');
    await fails(['show', 'fan'], 'Nothing here is named "fan".\n  aaaa-1');
  });

  test('ticks and things are set and unset', () async {
    store.write(aRepair());
    expect(await cli(['tick', 'port', '2', '1']), 0);
    expect(store.read('repair-1')!.ticks, {0, 1});
    expect(await cli(['untick', 'port', '1']), 0);
    expect(store.read('repair-1')!.ticks, {1});
    expect(said.single, contains('1/2 steps'));
    expect(await cli(['have', 'port', 'New Port']), 0);
    expect(store.read('repair-1')!.have, {'new port'});
    expect(await cli(['lack', 'port', 'new port']), 0);
    expect(store.read('repair-1')!.have, isEmpty);
    await fails(['tick', 'port', '3'], 'There is no step "3"');
    await fails(['tick', 'port', '0'], 'There is no step "0"');
    await fails(['have', 'port', 'soap'], 'It needs: new port.');
    await fails(['tick', 'port'], 'It takes: plainfix tick', code: 64);
    await fails(['list', 'port'], 'It takes: plainfix list', code: 64);
  });

  test(
    'a message goes out with its files, and the answer comes back',
    () async {
      store.write(aRepair());
      final photo = File('${data.path}/port.JPG')..writeAsStringSync('photo');
      expect(
        await cli([
          'send', 'port', 'Is it good?', //
          '--step', '2', '--file', photo.path, '--wait',
        ]),
        0,
      );
      expect(said.single, endsWith('Fix the port\nAll is well.'));
      final sent = store.read('repair-1')!.messages[1];
      expect((sent.text, sent.step), ('Is it good?', 1));
      expect(
        store.mediaFile('repair-1', sent.media.single.id).readAsStringSync(),
        'photo',
      );
      await fails(['send', 'port'], 'Write something');
      await fails([
        'send',
        'port',
        '--file',
        'a.txt',
      ], 'cannot take in "a.txt"');
      await fails(['send', 'port', '--file', 'no.jpg'], 'There is no "no.jpg"');
      expect(store.read('repair-1')!.messages, hasLength(3));
    },
  );

  test('an old message is not taken for the answer', () async {
    store.write(
      aRepair(
        messages: [
          userSays('Good?'),
          Message(id: 'm', fromUser: false, at: t0, text: 'I cannot tell.'),
        ],
      ),
    );
    answer = () async =>
        jsonEncode({'kind': 'guide', 'guide': goodGuide().toJson()});
    expect(await cli(['send', 'port', 'List all I need', '--wait']), 0);
    expect(
      said.single,
      endsWith('port\nThe guide is new. To see it: plainfix show repair-1'),
    );
  });

  test('a new thing is told to Claude, then deleted', () async {
    final thinks = Completer<String>();
    answer = () => thinks.future;
    expect(await cli(['new', 'It hums', '--name', 'Fan', '--serial', '7']), 0);
    final repair = store.all().single;
    expect(repair.device.toJson(), {'name': 'Fan', 'serial': '7', 'more': ''});
    expect(repair.messages.first.text, 'It hums');
    expect(said.single, contains('thinking  Fan'));
    thinks.complete(talk);
    await host.idle();
    expect(await cli(['talk', 'fan']), 0);
    expect(said.single, startsWith('You · '));
    expect(said.single, endsWith('\nAll is well.'));
    await fails(['new'], 'Say what is broken');
    await fails(['delete', 'fan'], 'Add --yes');
    expect(await cli(['delete', 'fan', '--yes']), 0);
    expect(told.single, 'Deleted: Fan');
    expect(store.all(), isEmpty);
    await fails(['show', 'fan'], 'Nothing here is named "fan".');
  });

  test('a fault of Claude is the answer, and it is asked again', () async {
    answer = () async => throw const FormatException('no plan left');
    store.write(aRepair());
    await fails(['send', 'port', 'Hi', '--wait'], 'no plan left');
    answer = () async => talk;
    expect(await cli(['retry', 'port']), 0);
    expect(await cli(['wait', 'port']), 0);
    expect(said.single, endsWith('All is well.'));
  });

  test('waits for the pictures, and tells why they are not there', () async {
    store.write(aRepair(pictures: {0: 'a.png', 1: 'b.png'}));
    expect(await cli(['wait', 'port', '--pictures']), 0);
    expect(said.single, contains('2/2 pictures'));
    store.write(aRepair(pictures: {}, pictureError: 'no plan left'));
    await fails(['wait', 'port', '--pictures'], 'no plan left');
  });

  test('steps are drawn anew, some or all', () async {
    final repair = aRepair(pictures: {0: 'step-1-5.png', 1: 'step-2-5.png'});
    store.write(repair);
    expect(await cli(['redraw', 'port', '2']), 0);
    expect(store.read('repair-1')!.pictures, {0: 'step-1-5.png'});
    expect(await cli(['redraw', 'port']), 0);
    expect(store.read('repair-1')!.pictures, isEmpty);
    store.write(aRepair(ticks: {0, 1}));
    await fails(['redraw', 'port'], 'All steps are done');
  });

  test('pictures and files are saved to a folder', () async {
    final message = userSays(
      'Look',
      media: [const Media('abcd.jpg', MediaKind.photo)],
    );
    store.write(aRepair(pictures: {1: 'step-2-5.png'}, messages: [message]));
    for (final id in ['step-2-5.png', 'abcd.jpg']) {
      store.mediaFile('repair-1', id)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(id);
    }
    final out = '${data.path}/out/here';
    expect(await cli(['save', 'port', out]), 0);
    expect(said.single, '2 files are in $out');
    expect(File('$out/step-002.png').readAsStringSync(), 'step-2-5.png');
    expect(File('$out/abcd.jpg').existsSync(), isTrue);
    store.mediaFile('repair-1', 'abcd.jpg').deleteSync();
    await fails(['save', 'port', out], 'The host has lost abcd.jpg');
  });

  test('it needs the code, and a wrong one is told', () async {
    final elsewhere = {'HOME': '${data.path}/other'};
    expect(await cli(['list'], environment: elsewhere), 1);
    expect(told.single, contains('PLAINFIX_CODE'));
    expect(
      await cli(['list'], environment: {...elsewhere, 'PLAINFIX_CODE': 'x'}),
      1,
    );
    expect(told.single, 'The code is wrong.');
    expect(await cli(['--help']), 0);
    expect(said.single, contains('Plainfix without a screen'));
    await fails(['dance'], 'Could not find a command', code: 64);
  });
}
