import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/work.dart';
import 'package:plainfix/host/work_log.dart';

import '../repairs.dart';

void main() {
  test('gives an app only what it does not know yet', () {
    var now = t0;
    final log = WorkLog(() => now)..by = 'Claude';
    expect(log.line, '');
    log
      ..put(StepKind.look, 'Looks')
      ..put(StepKind.look, 'Looks');
    now = t0.add(const Duration(seconds: 5));
    log.put(StepKind.think, 'Thinks');
    var seen = Work.fromJson(log.since('', 0));
    expect(seen.steps.map((s) => s.line), ['Looks', 'Thinks']);

    now = t0.add(const Duration(seconds: 70));
    log
      ..put(StepKind.think, 'Thinks', text: 'Hm.', grows: true)
      ..put(StepKind.search, 'Searches');
    final news = log.since(seen.run, seen.steps.length);
    expect(news['steps'], hasLength(2));
    seen = Work.fromJson(news, seen);
    expect(seen.steps.map((s) => s.line), ['Looks', 'Thinks', 'Searches']);
    expect(seen.steps.map((s) => s.at), [0, 5, 70]);
    expect(seen.steps[1].text, 'Hm.');
    expect((seen.by, seen.seconds), ('Claude', 70));

    expect(log.since('another run', 3)['steps'], hasLength(3));
    expect(log.since(seen.run, -4)['steps'], hasLength(3));
  });
}
