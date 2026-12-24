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

  Repair? read(String id) {
    final file = _file(id);
    if (!file.existsSync()) return null;
    return Repair.fromJson((jsonDecode(file.readAsStringSync()) as Map).cast());
  }

  /// All repairs, newest first.
  List<Repair> all() => [
    if (root.existsSync())
      for (final d in root.listSync().whereType<Directory>())
        ?read(d.uri.pathSegments.lastWhere((s) => s.isNotEmpty)),
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  /// Swaps the file in one move, so a crash never leaves half of it.
  void write(Repair repair) {
    folder(repair.id).createSync(recursive: true);
    File('${_file(repair.id).path}.new')
      ..writeAsStringSync(jsonEncode(repair.toJson()), flush: true)
      ..renameSync(_file(repair.id).path);
  }

  void delete(String id) {
    final dir = folder(id);
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}
