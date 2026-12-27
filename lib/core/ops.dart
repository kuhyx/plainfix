import 'json_read.dart';
import 'repair.dart';
import 'reply.dart';

/// One thing the user did. The app applies it at once and keeps it in an
/// outbox; the PC applies the same code when it arrives. Applying one twice
/// changes nothing.
sealed class RepairOp {
  const RepairOp({required this.repairId, required this.at});

  factory RepairOp.fromJson(Json j) {
    final repairId = j.str('repairId');
    if (!isSafeId(repairId)) throw FormatException('bad id "$repairId"');
    final at = DateTime.parse(j.str('at'));
    return switch (j['op']) {
      'create' => CreateRepair(
        repairId: repairId,
        at: at,
        device: Device.fromJson((j['device']! as Map).cast()),
        text: j.optStr('text'),
        media: j.objects('media', Media.fromJson),
      ),
      'send' => SendMessage(
        repairId: repairId,
        at: at,
        messageId: j.str('messageId'),
        text: j.optStr('text'),
        media: j.objects('media', Media.fromJson),
        step: j.optInt('step'),
      ),
      'tick' => SetTick(
        repairId: repairId,
        at: at,
        step: j.optInt('step')!,
        stepText: j.str('stepText'),
        done: j.flag('done'),
      ),
      'have' => SetHave(
        repairId: repairId,
        at: at,
        what: j.str('what'),
        have: j.flag('have'),
      ),
      'retry' => RetryTurn(repairId: repairId, at: at),
      'redraw' => RedrawSteps(
        repairId: repairId,
        at: at,
        pictures: j.strings('pictures'),
      ),
      'delete' => DeleteRepair(repairId: repairId, at: at),
      'phoneAnswer' => PhoneAnswered(
        repairId: repairId,
        at: at,
        messageId: j.str('messageId'),
        seen: j.strings('seen').toSet(),
        reply: Reply.fromJson((j['reply']! as Map).cast()),
        by: j.oneOf('by', PhoneBy.values),
      ),
      'batch' => Batch(j.objects('ops', RepairOp.fromJson)),
      final other => throw FormatException('unknown op "$other"'),
    };
  }

  final String repairId;
  final DateTime at;

  /// Files that must be on the PC before this op is.
  List<Media> get media => const [];

  /// The repair after this op; null when there is none.
  Repair? apply(Repair? repair);

  Json toJson();

  Json _json(String op, [Json more = const {}]) => {
    'op': op,
    'repairId': repairId,
    'at': at.toIso8601String(),
    ...more,
  };
}

class CreateRepair extends RepairOp {
  const CreateRepair({
    required super.repairId,
    required super.at,
    required this.device,
    required this.text,
    this.media = const [],
  });

  final Device device;
  final String text;
  @override
  final List<Media> media;

  @override
  Repair apply(Repair? repair) =>
      repair ??
      Repair(
        id: repairId,
        createdAt: at,
        updatedAt: at,
        device: device,
        messages: [
          Message(
            id: 'first',
            fromUser: true,
            at: at,
            text: text,
            media: media,
          ),
        ],
      );

  @override
  Json toJson() => _json('create', {
    'device': device.toJson(),
    'text': text,
    'media': [for (final m in media) m.toJson()],
  });
}

class SendMessage extends RepairOp {
  const SendMessage({
    required super.repairId,
    required super.at,
    required this.messageId,
    required this.text,
    this.media = const [],
    this.step,
  });

  final String messageId;
  final String text;
  @override
  final List<Media> media;
  final int? step;

  @override
  Repair? apply(Repair? repair) {
    if (repair == null || repair.messages.any((m) => m.id == messageId)) {
      return repair;
    }
    return repair.copyWith(
      updatedAt: at,
      status: Status.thinking,
      error: '',
      messages: [
        ...repair.messages,
        Message(
          id: messageId,
          fromUser: true,
          at: at,
          text: text,
          media: media,
          step: step,
        ),
      ],
    );
  }

  @override
  Json toJson() => _json('send', {
    'messageId': messageId,
    'text': text,
    'media': [for (final m in media) m.toJson()],
    'step': step,
  });
}

class SetTick extends RepairOp {
  const SetTick({
    required super.repairId,
    required super.at,
    required this.step,
    required this.stepText,
    required this.done,
  });

  final int step;

  /// The step's words: a tick made offline must not land on another step when
  /// the guide has changed since.
  final String stepText;
  final bool done;

  @override
  Repair? apply(Repair? repair) {
    final steps = repair?.guide?.steps ?? const [];
    if (step < 0 || step >= steps.length || steps[step].text != stepText) {
      return repair;
    }
    final ticks = {...repair!.ticks};
    return repair.copyWith(
      updatedAt: at,
      ticks: done ? (ticks..add(step)) : (ticks..remove(step)),
    );
  }

  @override
  Json toJson() =>
      _json('tick', {'step': step, 'stepText': stepText, 'done': done});
}

/// Notes whether the user has a thing the guide needs.
class SetHave extends RepairOp {
  const SetHave({
    required super.repairId,
    required super.at,
    required this.what,
    required this.have,
  });

  /// The thing's [Part.what].
  final String what;
  final bool have;

  @override
  Repair? apply(Repair? repair) {
    if (repair == null || repair.have.contains(what) == have) return repair;
    final all = {...repair.have};
    return repair.copyWith(
      updatedAt: at,
      have: have ? (all..add(what)) : (all..remove(what)),
    );
  }

  @override
  Json toJson() => _json('have', {'what': what, 'have': have});
}

/// Asks Claude again after a failed turn or pictures that failed, or has it
/// look at what the small model on the phone said.
class RetryTurn extends RepairOp {
  const RetryTurn({required super.repairId, required super.at});

  @override
  Repair? apply(Repair? repair) {
    if (repair == null) return null;
    final small = repair.endsSmall && repair.status != Status.thinking;
    if (repair.status == Status.failed || small) {
      return repair.copyWith(updatedAt: at, status: Status.thinking, error: '');
    }
    return repair.pictureError.isEmpty
        ? repair
        : repair.copyWith(updatedAt: at, pictureError: '');
  }

  @override
  Json toJson() => _json('retry');
}

/// Has Claude draw steps anew. It drops [pictures] by their file names, so the
/// ones that take their place stay when this op comes twice.
class RedrawSteps extends RepairOp {
  const RedrawSteps({
    required super.repairId,
    required super.at,
    required this.pictures,
  });

  final List<String> pictures;

  @override
  Repair? apply(Repair? repair) {
    final had = repair?.pictures ?? const {};
    final left = {
      for (final MapEntry(key: step, value: picture) in had.entries)
        if (!pictures.contains(picture)) step: picture,
    };
    // Nobody draws for a guide that is done.
    return left.length == had.length || repair!.isDone
        ? repair
        : repair.copyWith(updatedAt: at, pictures: left, pictureError: '');
  }

  @override
  Json toJson() => _json('redraw', {'pictures': pictures});
}

class DeleteRepair extends RepairOp {
  const DeleteRepair({required super.repairId, required super.at});

  @override
  Repair? apply(Repair? repair) => null;

  @override
  Json toJson() => _json('delete');
}

/// What the phone answered while the PC could not. The PC takes it in like an
/// answer of its own and starts no turn for it.
class PhoneAnswered extends RepairOp {
  const PhoneAnswered({
    required super.repairId,
    required super.at,
    required this.messageId,
    required this.seen,
    required this.reply,
    required this.by,
  });

  final String messageId;

  /// The ids of all messages the phone knew when it was asked.
  final Set<String> seen;
  final Reply reply;
  final PhoneBy by;

  @override
  Repair? apply(Repair? repair) {
    if (repair == null || repair.messages.any((m) => m.id == messageId)) {
      return repair;
    }
    final missed = repair.messages.where((m) => !seen.contains(m.id));
    // Judged on what the phone knew, as the answer is about that.
    final then = repair.copyWith(
      updatedAt: at,
      messages: [
        for (final m in repair.messages)
          if (seen.contains(m.id)) m,
      ],
    );
    final after = reply.applyTo(then, at, by: by);
    final said = after.messages.last;
    // The PC wrote a guide of its own meanwhile: that one stays.
    final kept = missed.any((m) => !m.fromUser) && repair.guide != null;
    final answer = Message(
      id: messageId,
      fromUser: false,
      at: at,
      text: kept && reply is GuideReply
          ? 'The phone made a guide too. The guide you see is from your PC.'
          : said.text,
      questions: said.questions,
      step: said.step,
      verdict: said.verdict,
      by: by,
    );
    final messages = [...repair.messages, answer];
    return (kept ? repair : after).copyWith(
      updatedAt: at,
      messages: messages,
      status: missed.any((m) => m.fromUser) ? Status.thinking : null,
    );
  }

  @override
  Json toJson() => _json('phoneAnswer', {
    'messageId': messageId,
    'seen': seen.toList(),
    'reply': reply.toJson(),
    'by': by.name,
  });
}

/// Several ops on one repair that count as one. The PC never sees the state in
/// the middle, where it would start a turn the phone has already done.
class Batch extends RepairOp {
  Batch(this.ops) : super(repairId: _oneRepair(ops), at: ops.last.at);

  static String _oneRepair(List<RepairOp> ops) {
    final ids = {for (final o in ops) o.repairId};
    if (ids.length != 1) {
      throw const FormatException('a batch is about exactly one repair');
    }
    return ids.single;
  }

  final List<RepairOp> ops;

  @override
  List<Media> get media => [for (final o in ops) ...o.media];

  @override
  Repair? apply(Repair? repair) =>
      ops.fold(repair, (after, op) => op.apply(after));

  @override
  Json toJson() => _json('batch', {
    'ops': [for (final o in ops) o.toJson()],
  });
}
