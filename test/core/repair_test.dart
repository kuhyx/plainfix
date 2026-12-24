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
