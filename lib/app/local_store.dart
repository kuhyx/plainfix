import 'dart:typed_data';

/// What the app keeps on this device: one text with its state, and the user's
/// files by id.
abstract interface class LocalStore {
  /// The text last given to [writeState]; null on the first start.
  Future<String?> readState();

  Future<void> writeState(String state);

  Future<void> saveMedia(String id, Uint8List bytes);

  /// Null when this device does not have the file.
  Future<Uint8List?> readMedia(String id);

  Future<void> deleteMedia(String id);
}
