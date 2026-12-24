import 'package:plainfix/core/guide.dart';
import 'package:plainfix/core/repair.dart';

import 'guides.dart';

final t0 = DateTime.utc(2026, 12, 24, 10);

Message userSays(
  String text, {
  String id = 'first',
  int? step,
  List<Media> media = const [],
}) => Message(
  id: id,
  fromUser: true,
  at: t0,
  text: text,
  step: step,
  media: media,
);

/// A repair with a finished guide; tests bend one part of it.
Repair aRepair({
  String id = 'repair-1',
  Status status = Status.ready,
  Guide? guide,
  bool noGuide = false,
  Set<int> ticks = const {},
  Set<String> have = const {},
  Map<int, String>? pictures,
  String pictureError = '',
  List<Message>? messages,
  Device device = const Device(name: 'Laptop', serial: 'S1', more: 'Poland'),
  String notes = '',
  String error = '',
  DateTime? updatedAt,
}) => Repair(
  id: id,
  createdAt: t0,
  updatedAt: updatedAt ?? t0,
  device: device,
  status: status,
  messages: messages ?? [userSays('The port is dead.')],
  guide: noGuide ? null : guide ?? goodGuide(),
  ticks: ticks,
  have: have,
  pictures: pictures,
  pictureError: pictureError,
  notes: notes,
  error: error,
);
