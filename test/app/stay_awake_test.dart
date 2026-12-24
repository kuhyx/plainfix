import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/app/stay_awake.dart';

void main() {
  test('asks Android, and nobody else', () async {
    final calls = <String>[];
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(sendChannel, (call) async {
          calls.add(call.method);
          return null;
        });
    await stayAwake(on: true);
    await stayAwake(on: false);
    expect(calls, ['start', 'stop']);

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await stayAwake(on: true);
    expect(calls, hasLength(2));
  });
}
