import 'dart:math';

import 'guide.dart';
import 'json_read.dart';

enum MediaKind { photo, video, sound }

/// A file the user sent. Its [id] is also its file name.
class Media {
  const Media(this.id, this.kind);

  factory Media.fromJson(Json j) {
    final id = j.str('id');
    if (!isSafeMediaId(id)) throw FormatException('bad media id "$id"');
    return Media(id, j.oneOf('kind', MediaKind.values));
  }

  final String id;
  final MediaKind kind;

  Json toJson() => {'id': id, 'kind': kind.name};
}

/// File endings the app takes, and what each one is.
const mediaKinds = {
  'jpg': MediaKind.photo,
  'jpeg': MediaKind.photo,
  'png': MediaKind.photo,
  'webp': MediaKind.photo,
  'gif': MediaKind.photo,
  'heic': MediaKind.photo,
  'mp4': MediaKind.video,
  'mov': MediaKind.video,
  'webm': MediaKind.video,
  'mkv': MediaKind.video,
  '3gp': MediaKind.video,
  'm4a': MediaKind.sound,
  'mp3': MediaKind.sound,
  'wav': MediaKind.sound,
  'ogg': MediaKind.sound,
};

final _safeId = RegExp(r'^[a-z0-9-]{4,64}$');

/// Ids name folders on the PC, so nothing but these characters may pass.
bool isSafeId(String id) => _safeId.hasMatch(id);

bool isSafeMediaId(String id) {
  final dot = id.lastIndexOf('.');
  return dot > 0 &&
      isSafeId(id.substring(0, dot)) &&
      mediaKinds.containsKey(id.substring(dot + 1));
}

/// A new name for a repair, a message or a file.
String newId(Random random) {
  const letters = 'abcdefghijklmnopqrstuvwxyz0123456789';
  return [for (var i = 0; i < 16; i++) letters[random.nextInt(letters.length)]]
      .join();
}

/// A new file of the talk, made from one called [name]; null for a kind that
/// Claude cannot take in.
Media? mediaFor(String name, Random random) {
  final ending = name.split('.').last.toLowerCase();
  final kind = mediaKinds[ending];
  return kind == null ? null : Media('${newId(random)}.$ending', kind);
}

/// What the user knows about the broken thing.
class Device {
  const Device({this.name = '', this.serial = '', this.more = ''});

  factory Device.fromJson(Json j) => Device(
    name: j.optStr('name'),
    serial: j.optStr('serial'),
    more: j.optStr('more'),
  );

  final String name;
  final String serial;
  final String more;

  Json toJson() => {'name': name, 'serial': serial, 'more': more};
}

enum Want { text, photo, video }

class Question {
  const Question(this.text, this.want);

  factory Question.fromJson(Json j) =>
      Question(j.str('text'), j.oneOf('want', Want.values));

  final String text;

  /// The kind of answer that helps most.
  final Want want;

  Json toJson() => {'text': text, 'want': want.name};
}

/// Who on the phone gave an answer while the PC could not. Nobody named means
/// Claude on the PC, or in a chat of the user's own.
enum PhoneBy {
  claude,

  /// The small model: less sure, and Claude checks it later.
  small,
}

PhoneBy? _phoneBy(Json j, String key) =>
    j[key] == null ? null : j.oneOf(key, PhoneBy.values);

/// Claude's view on whether a step was really done.
enum Verdict { done, notDone, unsure }

class Message {
  const Message({
    required this.id,
    required this.fromUser,
    required this.at,
    this.text = '',
    this.media = const [],
    this.questions = const [],
    this.step,
    this.verdict,
    this.by,
  });

  factory Message.fromJson(Json j) => Message(
    id: j.str('id'),
    fromUser: j.flag('fromUser'),
    at: DateTime.parse(j.str('at')),
    text: j.optStr('text'),
    media: j.objects('media', Media.fromJson),
    questions: j.objects('questions', Question.fromJson),
    step: j.optInt('step'),
    verdict: j['verdict'] == null ? null : j.oneOf('verdict', Verdict.values),
    by: _phoneBy(j, 'by'),
  );

  final String id;
  final bool fromUser;
  final DateTime at;
  final String text;
  final List<Media> media;
  final List<Question> questions;

  /// The step (from 0) this message is about.
  final int? step;
  final Verdict? verdict;

  /// Who on the phone wrote it, if one of them did.
  final PhoneBy? by;

  Json toJson() => {
    'id': id,
    'fromUser': fromUser,
    'at': at.toIso8601String(),
    'text': text,
    'media': [for (final m in media) m.toJson()],
    'questions': [for (final q in questions) q.toJson()],
    'step': step,
    'verdict': verdict?.name,
    'by': ?by?.name,
  };
}

/// thinking: it is Claude's turn. asking: Claude needs more. ready: there is
/// a guide. stopped: too risky to do at home. failed: the turn broke.
enum Status { thinking, asking, ready, stopped, failed }

class Repair {
  const Repair({
    required this.id,
    required this.createdAt,
    required this.updatedAt,
    required this.device,
    this.status = Status.thinking,
    this.messages = const [],
    this.guide,
    this.guideBy,
    this.ticks = const {},
    this.have = const {},
    this.pictures,
    this.pictureError = '',
    this.notes = '',
    this.error = '',
  });

  factory Repair.fromJson(Json j) => Repair(
    id: j.str('id'),
    createdAt: DateTime.parse(j.str('createdAt')),
    updatedAt: DateTime.parse(j.str('updatedAt')),
    device: Device.fromJson((j['device']! as Map).cast()),
    status: j.oneOf('status', Status.values),
    messages: j.objects('messages', Message.fromJson),
    guide: j['guide'] == null
        ? null
        : Guide.fromJson((j['guide']! as Map).cast()),
    guideBy: _phoneBy(j, 'guideBy'),
    ticks: j.items('ticks').cast<int>().toSet(),
    have: j.strings('have').toSet(),
    pictures: j['pictures'] == null
        ? null
        : {
            for (final MapEntry(:key, :value)
                in (j['pictures']! as Map).cast<String, String>().entries)
              int.parse(key): value,
          },
    pictureError: j.optStr('pictureError'),
    notes: j.optStr('notes'),
    error: j.optStr('error'),
  );

  final String id;
  final DateTime createdAt;
  final DateTime updatedAt;
  final Device device;
  final Status status;
  final List<Message> messages;
  final Guide? guide;

  /// Who on the phone wrote [guide], if one of them did.
  final PhoneBy? guideBy;

  /// Steps (from 0) that are done.
  final Set<int> ticks;

  /// The things of the guide the user has, each by its [Part.what].
  final Set<String> have;

  /// The picture file of each step (from 0) that is drawn. Null when nobody
  /// draws this repair: it has no PC, or one too old to.
  final Map<int, String>? pictures;

  /// Why the steps that still lack a picture get none for now.
  final String pictureError;

  /// Claude's own research notes, handed back to it on every turn.
  final String notes;

  /// Why the last turn failed.
  final String error;

  String get title {
    final said = messages.isEmpty ? '' : messages.first.text;
    return [
      guide?.title ?? '',
      device.name,
      said,
      'New repair',
    ].firstWhere((t) => t.isNotEmpty);
  }

  bool get isDone => guide != null && ticks.length == guide!.steps.length;

  /// Whether the newest word is the small model's, so Claude should look too.
  bool get endsSmall => messages.lastOrNull?.by == PhoneBy.small;

  /// What the user still has to get before the work can start.
  List<Part> get missing => [
    for (final p in guide?.parts ?? const <Part>[])
      if (!p.optional && !have.contains(p.what)) p,
  ];

  /// Steps (from 0) with no picture yet, the ones the user needs next first.
  List<int> get undrawn {
    final now = currentStep;
    final left = [
      for (var i = 0; i < (guide?.steps.length ?? 0); i++)
        if (!(pictures?.containsKey(i) ?? false)) i,
    ];
    return [...left.where((i) => i >= now), ...left.where((i) => i < now)];
  }

  /// Whether there is still a use for pictures that are not there.
  bool get wantsPictures =>
      guide != null &&
      !isDone &&
      status != Status.stopped &&
      pictureError.isEmpty &&
      undrawn.isNotEmpty;

  /// Whether Claude draws the steps of this repair now.
  bool get isDrawing => pictures != null && wantsPictures;

  /// The first step that is not done yet, or the last one.
  int get currentStep {
    final count = guide?.steps.length ?? 0;
    for (var i = 0; i < count; i++) {
      if (!ticks.contains(i)) return i;
    }
    return count == 0 ? 0 : count - 1;
  }

  /// How often the user wrote: a turn that began earlier missed the newest.
  int get userMessages => messages.where((m) => m.fromUser).length;

  Repair copyWith({
    required DateTime updatedAt,
    Status? status,
    List<Message>? messages,
    Guide? guide,
    PhoneBy? guideBy,
    Set<int>? ticks,
    Set<String>? have,
    Map<int, String>? pictures,
    String? pictureError,
    String? notes,
    String? error,
  }) => Repair(
    id: id,
    createdAt: createdAt,
    updatedAt: updatedAt,
    device: device,
    status: status ?? this.status,
    messages: messages ?? this.messages,
    guide: guide ?? this.guide,
    // Goes with the guide: a new one from the PC names nobody.
    guideBy: guide == null ? this.guideBy : guideBy,
    ticks: ticks ?? this.ticks,
    have: have ?? this.have,
    pictures: pictures ?? this.pictures,
    pictureError: pictureError ?? this.pictureError,
    notes: notes ?? this.notes,
    error: error ?? this.error,
  );

  Json toJson() => {
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'device': device.toJson(),
    'status': status.name,
    'messages': [for (final m in messages) m.toJson()],
    'guide': guide?.toJson(),
    'guideBy': ?guideBy?.name,
    'ticks': ticks.toList()..sort(),
    'have': have.toList(),
    'pictures': pictures?.map((step, id) => MapEntry('$step', id)),
    'pictureError': pictureError,
    'notes': notes,
    'error': error,
  };
}
