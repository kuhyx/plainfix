import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:phone_claude/testing.dart';
import 'package:plainfix/app/phone_turn.dart';
import 'package:plainfix/core/prompt.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/core/reply.dart';
import 'package:plainfix/core/small_prompt.dart';
import 'package:plainfix/core/turn.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../repairs.dart';

void main() {
  const talk = '{"kind":"talk","message":"Yes."}';
  const local = PhoneAnswer(text: talk, engine: 'local');
  final sent = userSays(
    'Dead.',
    media: const [
      Media('a.jpg', MediaKind.photo),
      Media('b.mp4', MediaKind.video),
      Media('gone.png', MediaKind.photo),
    ],
  );

  late List<String> lines;
  setUp(() => lines = []);

  PhoneTurn turn(FakePhoneClaude phone, {List<Message>? messages}) => PhoneTurn(
    aRepair(messages: messages ?? [sent]),
    phone: phone,
    rules: PlainRules(plainWords),
    readMedia: (id) async => id == 'gone.png' ? null : Uint8List(1),
    today: t0,
    onLine: lines.add,
  );

  Never fail(String code) => throw PhoneClaudeException(code);

  test(
    'Claude on the phone gets the prompt of the PC and the photos',
    () async {
      final phone = FakePhoneClaude(answer: const PhoneAnswer(text: talk));
      final done = await turn(phone).run();
      expect(done.reply, isA<TalkReply>());
      expect(done.by, PhoneBy.claude);
      final ask = phone.asks.single;
      expect(ask.id, 'repair-1-1-0');
      expect(ask.engine, PhoneEngine.auto);
      expect(ask.system, systemPrompt);
      expect(ask.model, claudeModel);
      expect(ask.timeout, turnTime);
      expect(ask.local!.system, smallSystemPrompt);
      expect(ask.files.map((f) => f.name), ['a.jpg']);
      expect(ask.prompt, contains('a photo, read a.jpg'));
      expect(ask.prompt, contains('a video that only the PC can show you'));
      expect(ask.prompt, contains('a photo that only the PC can show you'));
      expect(lines, ['Claude on the phone works on it']);
    },
  );

  test('a broken reply goes back to the one who wrote it', () async {
    for (final engine in ['claude', 'local']) {
      final phone = FakePhoneClaude();
      phone.onAsk = (_) => PhoneAnswer(
        text: phone.asks.length == 1 ? 'no JSON' : talk,
        engine: engine,
      );
      await turn(phone).run();
      expect(phone.asks.last.engine.name, engine);
      expect(phone.asks.last.id, 'repair-1-1-1');
      expect(
        lines,
        contains(
          'Sends hard words back: 1 left, try 1 of '
          '${engine == 'local' ? smallFixRounds : maxFixRounds}',
        ),
      );
    }
  });

  test('the small model answers without the photos it cannot see', () async {
    final phone = FakePhoneClaude();
    phone.onAsk = (a) => a.engine == PhoneEngine.local ? local : fail('limit');
    final done = await turn(phone).run();
    expect(done.by, PhoneBy.small);
    expect(phone.asks.last.files, isEmpty);
    expect(phone.asks.last.system, smallSystemPrompt);
  });

  test('when nobody can, it says why Claude could not', () async {
    final phone = FakePhoneClaude();
    phone.onAsk = (a) =>
        fail(a.engine == PhoneEngine.local ? 'no_local_model' : 'offline');
    await expectLater(
      turn(phone).run(),
      throwsA(isA<PhoneClaudeException>().having((e) => e.code, '', 'offline')),
    );
    expect(phone.asks, hasLength(2));
  });

  test('after a word of the small model only Claude is asked', () async {
    final phone = FakePhoneClaude(error: const PhoneClaudeException('offline'));
    final small = Message(
      id: 's',
      fromUser: false,
      at: t0,
      text: 'Wait.',
      by: PhoneBy.small,
    );
    await expectLater(
      turn(phone, messages: [sent, small]).run(),
      throwsA(isA<PhoneClaudeException>()),
    );
    expect(phone.asks.single.engine, PhoneEngine.claude);
  });

  test('a cancelled turn stops its ask and starts no other', () async {
    final phone = FakePhoneClaude();
    late PhoneTurn one;
    phone.onAsk = (a) {
      one.cancel();
      return fail(a.engine == PhoneEngine.auto ? 'offline' : 'limit');
    };
    one = turn(phone);
    await expectLater(one.run(), throwsA(isA<PhoneClaudeException>()));
    expect(phone.cancelled, ['repair-1-1-0']);
    expect(phone.asks, hasLength(1));
  });

  test('says in words where the phone stands', () async {
    final phone = _Stages();
    await turn(phone).run();
    expect(lines, [
      'Waits for its turn on the phone',
      'Starts Claude on the phone',
      'Loads the small model on the phone',
      'The small model on the phone answers',
    ]);
  });
}

class _Stages extends FakePhoneClaude {
  @override
  Future<PhoneAnswer> ask(
    PhoneAsk ask, {
    void Function(PhoneState state)? onState,
  }) async {
    for (final s in ['queued', 'starting', 'loading_model']) {
      onState!(PhoneState(s));
    }
    onState!(const PhoneState('thinking', engine: 'local'));
    return const PhoneAnswer(text: '{"kind":"talk","message":"Yes."}');
  }
}
