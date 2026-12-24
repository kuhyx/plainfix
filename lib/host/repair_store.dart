import 'dart:convert';
import 'dart:io';

import '../core/repair.dart';

/// Repairs on the PC's disk: one folder each, with `repair.json` and the
/// user's files in `media/`. Callers pass only ids that [isSafeId] allows.
class RepairStore {
  const RepairStore(this.root);

  final Directory root;

  Directory folder(String id) => Directory('${root.path}/$id');

  File mediaFile(String id, String mediaId) =>
      File('${folder(id).path}/media/$mediaId');

  /// The user's files of repair [id] that are here, whole.
  List<String> mediaIds(String id) {
    final dir = Directory('${folder(id).path}/media');
    return [
      if (dir.existsSync())
        for (final f in dir.listSync().whereType<File>())
          if (isSafeMediaId(f.uri.pathSegments.last)) f.uri.pathSegments.last,
    ];
  }

  File _file(String id) => File('${folder(id).path}/repair.json');

  Repair? read(String id) => _parse(_file(id));

  Repair? _parse(File file) => file.existsSync()
      ? Repair.fromJson((jsonDecode(file.readAsStringSync()) as Map).cast())
      : null;

  /// What the next host needs to go on with a turn when this one stops.
  Directory turn(String id) => Directory('${folder(id).path}/turn');

  /// The repair as it was when the turn that has not ended yet began.
  Repair? turnStart(String id) => _parse(File('${turn(id).path}/repair.json'));

  void beginTurn(Repair repair) {
    endTurn(repair.id);
    turn(repair.id).createSync(recursive: true);
    _swap(File('${turn(repair.id).path}/repair.json'), repair);
  }

  void endTurn(String id) => _drop(turn(id));

  /// All repairs, newest first.
  List<Repair> all() => [
    if (root.existsSync())
      for (final d in root.listSync().whereType<Directory>())
        ?read(d.uri.pathSegments.lastWhere((s) => s.isNotEmpty)),
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  void write(Repair repair) {
    folder(repair.id).createSync(recursive: true);
    _swap(_file(repair.id), repair);
  }

  /// Swaps the file in one move, so a crash never leaves half of it.
  void _swap(File file, Repair repair) => File('${file.path}.new')
    ..writeAsStringSync(jsonEncode(repair.toJson()), flush: true)
    ..renameSync(file.path);

  void delete(String id) => _drop(folder(id));

  void _drop(Directory dir) {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}
