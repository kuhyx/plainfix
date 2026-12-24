import 'dart:typed_data';

import 'package:idb_shim/idb_shim.dart';

import 'local_store.dart';

/// Keeps everything in the browser's own database.
class IdbStore implements LocalStore {
  IdbStore(this._factory);

  static const _text = 'text';
  static const _files = 'files';

  final IdbFactory _factory;

  late final Future<Database> _db = _factory.open(
    'plainfix',
    version: 1,
    onUpgradeNeeded: (e) => e.database
      ..createObjectStore(_text)
      ..createObjectStore(_files),
  );

  Future<Object?> _get(String store, String key) async {
    final tx = (await _db).transaction(store, idbModeReadOnly);
    final value = await tx.objectStore(store).getObject(key);
    await tx.completed;
    return value;
  }

  Future<void> _change(
    String store,
    Future<Object?> Function(ObjectStore) act,
  ) async {
    final tx = (await _db).transaction(store, idbModeReadWrite);
    await act(tx.objectStore(store));
    await tx.completed;
  }

  @override
  Future<String?> readState() async => await _get(_text, 'state') as String?;

  @override
  Future<void> writeState(String state) =>
      _change(_text, (s) => s.put(state, 'state'));

  @override
  Future<void> saveMedia(String id, Uint8List bytes) =>
      _change(_files, (s) => s.put(bytes, id));

  @override
  Future<Uint8List?> readMedia(String id) async {
    final value = await _get(_files, id) as List?;
    return value == null ? null : Uint8List.fromList(value.cast<int>());
  }

  @override
  Future<void> deleteMedia(String id) =>
      _change(_files, (s) async => s.delete(id));
}
