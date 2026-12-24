import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/host/claude_cli.dart';
import 'package:plainfix/host/lasting_run.dart';
import 'package:plainfix/host/media_prep.dart';
import 'package:plainfix/host/repair_host.dart';
import 'package:plainfix/host/repair_store.dart';
import 'package:plainfix/rules/plain_rules.dart';

import '../guides.dart';
import '../repairs.dart';

/// The host with a made-up Claude that draws, and a made-up `rsvg-convert`.
void main() {
  const id = 'repair-1';
  late Directory root;
  late RepairStore store;
  late List<String> prompts;
  late List<LastingRun> runs;
  late ProcessResult Function(String svg) render;

  setUp(() {
    root = Directory.systemTemp.createTempSync('plainfix-draw');
    store = RepairStore(Directory('${root.path}/repairs'));
    prompts = [];
    runs = [];
    render = (_) => ProcessResult(1, 0, '', '');
  });
  tearDown(() => root.deleteSync(recursive: true));

  String svg(int step, [String inside = '<g/>']) =>
      '<svg data-step="$step" viewBox="0 0 400 300">$inside</svg>';
  Guide guide(String steps) => goodGuide(
    steps: [for (final s in steps.split('')) GuideStep(s, done: 'x')],
  );
  Repair kept() => store.read(id)!;

  /// Answers each prompt with the next of [answers].
  RepairHost host(List<FutureOr<String> Function()> answers) => RepairHost(
    store: store,
    rules: const PlainRules({}),
    now: () => t0,
    ask: (_, {required folder, required log, required run}) async =>
        '{"kind":"talk","message":"Yes."}',
    draw: (prompt, {required folder, required log, required run}) async {
      runs.add(run);
      prompts.add(prompt);
      return answers[prompts.length - 1]();
    },
    prep: MediaPrep(
      run: (tool, arguments) async {
        if (tool != 'rsvg-convert') return ProcessResult(1, 1, '', '');
        final result = render(File(arguments.last).readAsStringSync());
        if (result.exitCode == 0) {
          File(arguments[arguments.indexOf('--output') + 1])
              .writeAsStringSync('png');
        }
        return result;
      },
    ),
  );
  Future<void> draw(List<FutureOr<String> Function()> answers) =>
      (host(answers)..resume()).idle();

  test('draws a guide a few steps at a time, and looks at each', () async {
    const photo = Media('abcd.jpg', MediaKind.photo);
    store.write(
      aRepair(
        guide: guide('abcdef'),
        messages: [
          userSays('Look', media: const [photo]),
        ],
      ),
    );
    await draw([
      () {
        expect(kept().isDrawing, isTrue, reason: 'the app waits for them');
        return [1, 2, 3, 4].map(svg).join('\n');
      },
      () => 'good.',
      () {
        expect(kept().pictures!.keys, [0, 1, 2, 3]);
        return [5, 6].map(svg).join('\n');
      },
      () => 'good.',
    ]);
    expect(prompts[0], contains('read media/abcd.jpg'));
    expect(prompts[0], endsWith('these steps: 1, 2, 3, 4.'));
    expect(prompts[1], contains('read draw/step-4-0.png to see it'));
    expect(prompts[2], endsWith('these steps: 5, 6.'));
    expect(prompts[2], contains(svg(4)), reason: 'the same look goes on');
    expect(runs.map((r) => r.base.split('/').last), ['0', '1', '0', '1']);

    final repair = kept();
    expect(repair.pictures, hasLength(6));
    expect(repair.isDrawing, isFalse);
    expect(repair.updatedAt, t0, reason: 'the user has nothing new to read');
    for (final name in repair.pictures!.values) {
      expect(isSafeMediaId(name), isTrue);
      expect(store.mediaFile(id, name).readAsStringSync(), 'png');
      expect(store.drawingFile(id, name).existsSync(), isTrue);
    }
    expect(store.job(id, Job.draw).existsSync(), isFalse);
  });

  test('sends a picture back that is missing or cannot be used', () async {
    render = (svg) => svg.contains('bad')
        ? ProcessResult(1, 1, '', 'broken path\n')
        : ProcessResult(1, 0, '', '');
    store.write(aRepair(guide: guide('abc')));
    await draw([
      () => svg(1, '<text>1</text>') + svg(2, '<path d="bad"/>'),
      () => svg(1) + svg(2),
      () => svg(3),
    ]);
    expect(prompts[1], contains('- Step 1: it uses <text>'));
    expect(prompts[1], contains('- Step 2: it cannot be drawn: broken path\n'));
    expect(prompts[1], contains('- Step 3: no picture'));
    expect(prompts[2], contains('- Step 3: no picture'));
    expect(prompts[2], isNot(contains('- Step 1')));
    expect(kept().pictures, hasLength(3));
  });

  test('gives up on a step that never works, and tells why', () async {
    store.write(aRepair());
    String nothing() => 'I cannot.';
    await draw([nothing, nothing, nothing]);
    expect(kept().pictureError, 'Claude could not draw it. Step 1: no picture');
    expect(kept().status, Status.ready, reason: 'the guide is still good');
  });

  test('tells which program is missing, and draws when asked again', () async {
    store.write(aRepair());
    render = (_) => throw const ProcessException('rsvg-convert', []);
    final h = host([
      () => svg(1) + svg(2),
      () => svg(1) + svg(2),
      () => 'good.',
    ])..resume();
    await h.idle();
    expect(kept().pictureError, contains('comes with librsvg'));
    render = (_) => ProcessResult(1, 0, '', '');
    h.handle(RetryTurn(repairId: id, at: t0));
    await h.idle();
    expect(kept().pictureError, isEmpty);
    expect(kept().pictures, hasLength(2));
  });

  test('stops when the plan is used up', () async {
    store.write(aRepair());
    await draw([() => throw const ClaudeFailure('Your plan is used up.')]);
    expect(kept().pictureError, 'Your plan is used up.');
    expect(prompts, hasLength(1));
  });

  test('draws the new guide when the old one is replaced', () async {
    store.write(aRepair(guide: guide('ab')));
    await draw([
      () {
        store.write(kept().copyWith(updatedAt: t0, guide: guide('x')));
        return svg(1) + svg(2);
      },
      () => svg(1, '<circle/>'),
      () => 'good.',
    ]);
    expect(prompts[1], endsWith('these steps: 1.'));
    final picture = kept().pictures![0]!;
    expect(store.drawingFile(id, picture).readAsStringSync(), contains('circ'));
  });

  test('a step that changes at the last moment gets no old picture', () async {
    store.write(aRepair(guide: guide('ab')));
    var renders = 0;
    render = (_) {
      // While the mended picture of step 1 is made, step 2 changes.
      if (++renders == 3) {
        store.write(kept().copyWith(updatedAt: t0, guide: guide('ay')));
      }
      return ProcessResult(1, 0, '', '');
    };
    await draw([
      () => svg(1) + svg(2),
      () {
        expect(kept().pictures, isEmpty);
        return svg(1);
      },
      () {
        expect(kept().pictures!.keys, [0]);
        return svg(2);
      },
      () => 'good.',
    ]);
    expect(prompts[2], endsWith('these steps: 2.'));
    expect(kept().pictures, hasLength(2));
  });

  test('throws away pictures that no step has any more', () async {
    const old = 'step-9-1.png';
    store.write(aRepair(guide: guide('a'), pictures: {}));
    for (final file in [store.mediaFile(id, old), store.drawingFile(id, old)]) {
      file
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('old');
    }
    store.mediaFile(id, 'abcd.jpg').writeAsStringSync('of the user');
    await draw([() => svg(1), () => 'good.']);
    expect(store.mediaIds(id), hasLength(2));
    expect(store.mediaIds(id), contains('abcd.jpg'));
    expect(store.drawingFile(id, old).existsSync(), isFalse);
  });

  test('a new host goes on where the one before it stopped', () async {
    store.write(aRepair());
    host([() => Completer<String>().future]).resume();
    await pumpEventQueue();
    final began = runs.single.base;
    prompts.clear();
    await draw([() => svg(1) + svg(2), () => 'good.']);
    expect(runs[1].base, began);
    expect(kept().pictures, hasLength(2));
  });

  test('a repair deleted while Claude draws stays gone', () async {
    store.write(aRepair());
    late RepairHost h;
    void delete() => h.handle(DeleteRepair(repairId: id, at: t0));
    h = host([
      () {
        delete();
        return svg(1);
      },
    ]);
    h.resume();
    await h.idle();
    expect(store.all(), isEmpty);

    // And as the last picture is made.
    store.write(aRepair(guide: guide('a')));
    prompts.clear();
    var renders = 0;
    render = (_) {
      if (++renders == 2) delete();
      return ProcessResult(1, 1, '', '');
    };
    h = host([() => svg(1), () => svg(1), () => svg(1)]);
    h.resume();
    await h.idle();
    expect(store.all(), isEmpty);
    expect(store.folder(id).existsSync(), isFalse);
  });

  test('draws the guide that a turn has made', () async {
    store.write(aRepair(status: Status.thinking, ticks: {0}));
    await draw([() => svg(1) + svg(2), () => 'good.']);
    expect(prompts.first, endsWith('these steps: 2, 1.'));
    expect(kept().messages.last.text, 'Yes.');
    expect(kept().pictures, hasLength(2));
  });

  test('a repair with no use for pictures gets none', () async {
    store
      ..write(aRepair(ticks: {0, 1}))
      ..write(aRepair(id: 'repair-2', status: Status.stopped));
    await draw([]);
    expect(prompts, isEmpty);
    expect(kept().pictures, isNull);
  });
}
