import 'dart:io';
import 'dart:typed_data';

import 'local_store.dart';

/// Keeps everything in a folder: `state.json` and `media/`.
class FileStore implements LocalStore {
  const FileStore(this.root);

  final Directory root;

  File get _state => File('${root.path}/state.json');

  File _media(String id) => File('${root.path}/media/$id');

  @override
  Future<String?> readState() async =>
      await _state.exists() ? _state.readAsString() : null;

  /// Swaps the file in one move, so a crash never leaves half of it.
  @override
  Future<void> writeState(String state) async {
    await root.create(recursive: true);
    final next = File('${_state.path}.new');
    await next.writeAsString(state, flush: true);
    await next.rename(_state.path);
  }

  @override
  Future<void> saveMedia(String id, Uint8List bytes) async {
    final file = _media(id);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  @override
  Future<Uint8List?> readMedia(String id) async {
    final file = _media(id);
    return await file.exists() ? file.readAsBytes() : null;
  }

  @override
  Future<void> deleteMedia(String id) async {
    final file = _media(id);
    if (await file.exists()) await file.delete();
  }
}
