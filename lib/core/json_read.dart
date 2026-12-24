typedef Json = Map<String, Object?>;

/// Typed reads that name the bad field, so Claude can be told what to fix.
extension JsonRead on Json {
  Never _bad(String key, String want) =>
      throw FormatException('"$key" must be $want, got ${this[key]}');

  String str(String key) {
    final v = this[key];
    return v is String && v.trim().isNotEmpty ? v.trim() : _bad(key, 'a text');
  }

  /// An empty text when [key] is absent or null.
  String optStr(String key) {
    final v = this[key] ?? '';
    return v is String ? v.trim() : _bad(key, 'a text or null');
  }

  int? optInt(String key) {
    final v = this[key];
    return v is int? ? v : _bad(key, 'a whole number or null');
  }

  double? optNum(String key) {
    final v = this[key];
    return v is num? ? v?.toDouble() : _bad(key, 'a number or null');
  }

  bool flag(String key) => this[key] == true;

  T oneOf<T extends Enum>(String key, List<T> values) {
    for (final v in values) {
      if (v.name == this[key]) return v;
    }
    return _bad(key, 'one of ${values.map((v) => v.name).join(', ')}');
  }

  /// The items of a list field; an absent list is empty.
  List<Object?> items(String key) {
    final v = this[key] ?? const <Object?>[];
    return v is List ? v : _bad(key, 'a list');
  }

  List<T> objects<T>(String key, T Function(Json) read) => [
        for (final v in items(key))
          v is Map ? read(v.cast<String, Object?>()) : _bad(key, 'a list of objects'),
      ];

  List<String> strings(String key) => [
        for (final v in items(key))
          v is String ? v : _bad(key, 'a list of texts'),
      ];
}
