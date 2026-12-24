import 'dart:convert';
import 'dart:io';

import '../core/repair.dart';

/// What Claude does on a repair, each in a folder of that name: its turn in
/// the talk, and the pictures of the steps.
enum Job { turn, draw }

/// Repairs on the PC's disk: one folder each, with `repair.json` and the
/// files of the talk and the steps in `media/`. Callers pass only ids that [isSafeId] allows.
class RepairStore {
  const RepairStore(this.root);

  final Directory root;

  Directory folder(String id) => Directory('${root.path}/$id');

  File mediaFile(String id, String mediaId) =>
      File('${folder(id).path}/media/$mediaId');

  /// The drawing that the picture [mediaId] of a step was made from.
  File drawingFile(String id, String mediaId) =>
      File('${folder(id).path}/drawings/$mediaId.svg');

  /// The files of repair [id] that are here, whole.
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

  /// What the next host needs to go on with [job] when this one stops.
  Directory job(String id, Job job) =>
      Directory('${folder(id).path}/${job.name}');

  File _start(String id, Job job) =>
      File('${this.job(id, job).path}/repair.json');

  /// The repair as it was when the [job] that has not ended yet began.
  Repair? jobStart(String id, Job job) => _parse(_start(id, job));

  void beginJob(Repair repair, Job job) {
    endJob(repair.id, job);
    this.job(repair.id, job).createSync(recursive: true);
    _swap(_start(repair.id, job), repair);
  }

  void endJob(String id, Job job) => _drop(this.job(id, job));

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
