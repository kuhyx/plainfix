import 'json_read.dart';
import 'repair.dart';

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

/// Asks Claude again after a failed turn, or after pictures that failed.
class RetryTurn extends RepairOp {
  const RetryTurn({required super.repairId, required super.at});

  @override
  Repair? apply(Repair? repair) {
    if (repair == null) return null;
    if (repair.status == Status.failed) {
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
