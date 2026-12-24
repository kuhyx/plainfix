import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/repair.dart';

import '../guides.dart';
import '../repairs.dart';

void main() {
  Map<String, Object?> json(Object? value) =>
      (jsonDecode(jsonEncode(value)) as Map).cast();

  test('a repair comes back whole from JSON', () {
    final repair = aRepair(
      ticks: {1, 0},
      have: {'new port'},
      pictures: {1: 'step-2-7.png'},
      pictureError: 'no program',
      notes: 'model known',
      error: 'none',
      messages: [
        userSays('Look', media: const [Media('abcd.jpg', MediaKind.photo)]),
        Message(
          id: 'claude-1',
          fromUser: false,
          at: t0,
          questions: const [Question('What light do you see?', Want.photo)],
          step: 1,
          verdict: Verdict.unsure,
        ),
      ],
    );
    final back = Repair.fromJson(json(repair.toJson()));
    expect(back.toJson(), repair.toJson());
    expect(back.toJson()['ticks'], [0, 1]);
    expect(back.have, {'new port'});
    expect(back.pictures, {1: 'step-2-7.png'});
    expect(back.guide!.steps[1].uses, ['new port']);
  });

  test('a repair with no guide comes back too', () {
    final repair = aRepair(noGuide: true, status: Status.thinking);
    final back = Repair.fromJson(json(repair.toJson()));
    expect(back.toJson(), repair.toJson());
    expect(back.isDone, isFalse);
    expect(back.currentStep, 0);
  });

  test('the title is the best thing known', () {
    expect(aRepair().title, 'Fix the port');
    expect(aRepair(noGuide: true).title, 'Laptop');
    expect(
      aRepair(noGuide: true, device: const Device()).title,
      'The port is dead.',
    );
    expect(
      aRepair(noGuide: true, device: const Device(), messages: []).title,
      'New repair',
    );
  });

  test('the current step is the first one not done', () {
    expect(aRepair().currentStep, 0);
    expect(aRepair(ticks: {0}).currentStep, 1);
    expect(aRepair(ticks: {1}).currentStep, 0);
    expect(aRepair(ticks: {0, 1}).currentStep, 1);
    expect(aRepair(ticks: {0, 1}).isDone, isTrue);
  });

  test('the pictures the user needs next come first', () {
    expect(aRepair().undrawn, [0, 1]);
    expect(aRepair(ticks: {0}).undrawn, [1, 0]);
    expect(aRepair(pictures: {0: 'step-1-7.png'}).undrawn, [1]);
    expect(aRepair(noGuide: true).undrawn, isEmpty);
  });

  test('pictures are drawn only while they are of use', () {
    expect(aRepair().wantsPictures, isTrue);
    expect(aRepair().isDrawing, isFalse, reason: 'nobody draws it');
    expect(aRepair(pictures: {}).isDrawing, isTrue);
    for (final none in [
      aRepair(noGuide: true, pictures: {}),
      aRepair(ticks: {0, 1}, pictures: {}),
      aRepair(status: Status.stopped, pictures: {}),
      aRepair(pictures: {}, pictureError: 'x'),
      aRepair(pictures: {0: 'step-1-7.png', 1: 'step-2-7.png'}),
    ]) {
      expect(none.isDrawing, isFalse);
    }
  });

  test('a part one can do without is not missing', () {
    const parts = [
      Part(what: 'Mat', why: 'x', exactName: 'x', optional: true),
      Part(what: 'Soap', why: 'x', exactName: 'x'),
    ];
    final repair = aRepair(guide: goodGuide(parts: parts));
    expect(repair.missing.map((p) => p.what), ['Soap']);
    expect(aRepair(noGuide: true).missing, isEmpty);
  });

  test('ids that could leave their folder are refused', () {
    expect(isSafeId('abcd-1234'), isTrue);
    expect(isSafeId('../up'), isFalse);
    expect(isSafeId('abc'), isFalse);
    expect(isSafeMediaId('abcd.jpg'), isTrue);
    expect(isSafeMediaId('abcd.exe'), isFalse);
    expect(isSafeMediaId('../../x.jpg'), isFalse);
    expect(isSafeMediaId('abcd'), isFalse);
    expect(
      () => Media.fromJson({'id': '../a.jpg', 'kind': 'photo'}),
      throwsFormatException,
    );
  });

  group('guide', () {
    test('needs at least one step', () {
      final j = json(goodGuide().toJson())..['steps'] = <Object?>[];
      expect(() => Guide.fromJson(j), throwsFormatException);
    });

    test('refuses an unknown danger', () {
      final j = json(goodGuide().toJson())..['dangers'] = ['bees'];
      expect(() => Guide.fromJson(j), throwsFormatException);
    });

    test('keeps the rules it broke', () {
      final guide = goodGuide().withBrokenRules(['cause: hard']);
      expect(guide.brokenRules, ['cause: hard']);
      expect(guide.steps, hasLength(2));
    });

    test('names what a step uses but no part lists', () {
      expect(goodGuide().unlisted, isEmpty);
      const soap = GuideStep('You wash it.', done: 'x', uses: ['Soap']);
      expect(
        goodGuide(steps: const [soap], parts: const []).unlisted.single,
        contains('step 1 uses "Soap"'),
      );
      const parts = [Part(what: 'soap', why: 'x', exactName: 'x')];
      expect(goodGuide(steps: const [soap], parts: parts).unlisted, isEmpty);
    });

    test('only web addresses become links', () {
      final part = goodGuide().parts.single;
      expect(part.link, Uri.parse('https://example.com/port'));
      expect(goodGuide().sources.single.link!.host, 'example.com');
      expect(webLink('javascript:alert(1)'), isNull);
      expect(webLink('file:///etc/passwd'), isNull);
      expect(webLink('https://'), isNull);
      expect(webLink('http://[bad'), isNull);
      expect(webLink(''), isNull);
    });
  });
}
