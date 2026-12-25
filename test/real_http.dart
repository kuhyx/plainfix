import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Gives each test of the calling `main` the real HTTP client: all test files
/// share one process, and a widget test before this one leaves Flutter's stub,
/// which answers 400.
void useRealHttp() {
  late HttpOverrides? stub;
  setUp(() {
    stub = HttpOverrides.current;
    HttpOverrides.global = null;
  });
  tearDown(() => HttpOverrides.global = stub);
}
