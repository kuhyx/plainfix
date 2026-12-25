import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plainfix/cli/pc.dart';
import 'package:plainfix/core/host_client.dart';
import 'package:plainfix/core/repair.dart';

import '../repairs.dart';

void main() {
  /// Waits on a host that shows [states] one by one, and [works] meanwhile;
  /// null is a host that is away.
  Future<(Object?, List<String>)> wait(
    List<Repair?> states, {
    List<String> works = const [],
  }) async {
    final lines = <String>[];
    var turn = 0;
    var work = 0;
    final pc = Pc(
      HostAddress(Uri.parse('http://pc:8790'), 'c'),
      MockClient((request) async {
        if (request.url.path.startsWith('/api/work')) {
          return http.Response(works[work++], 200);
        }
        final now = states[turn < states.length ? turn++ : turn - 1];
        if (now == null) throw http.ClientException('away');
        return http.Response(jsonEncode([now.toJson()]), 200);
      }),
      pause: Duration.zero,
    );
    final end = await pc
        .wait('repair-1', pictures: true, tell: lines.add)
        .then<Object?>((r) => r, onError: (Object e) => e);
    return (end, lines);
  }

  String work(String run, List<String> lines) => jsonEncode({
    'run': run,
    'steps': [
      for (final (i, l) in lines.indexed)
        {'kind': 'stage', 'line': l, 'text': '', 'at': i},
    ],
  });

  test('tells each thing once, then each new picture', () async {
    final thinking = aRepair(status: Status.thinking);
    final (end, lines) = await wait(
      [
        thinking, thinking, null, thinking, thinking, //
        aRepair(pictures: {}),
        aRepair(pictures: {}),
        aRepair(pictures: {0: 'a'}),
        aRepair(pictures: {0: 'a', 1: 'b'}),
      ],
      works: [
        'null',
        work('one', ['Reads', 'Thi']),
        work('one', ['Reads', 'Thinks', 'Writes']),
        work('two', ['Reads', 'Writes']),
      ],
    );
    expect((end! as Repair).pictures, hasLength(2));
    expect(lines, [
      '0 s  Reads', '1 s  Thinks', '0 s  Reads', //
      '0 of 2 pictures', '1 of 2 pictures',
    ]);
  });

  test('a host that stays away, or a guide that is gone, ends it', () async {
    expect((await wait([null])).$1, isA<HostTrouble>());
    expect('${(await wait([aRepair(id: 'repair-2')])).$1}', 'It is deleted.');
  });
}
