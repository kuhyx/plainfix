import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plainfix/app/idb_store.dart';
import 'package:plainfix/app/open_store_web.dart' as web;
import 'package:plainfix/app/stay_awake.dart';
import 'package:plainfix/main.dart' as app;

import 'app/support.dart';

void main() {
  testWidgets('starts with an empty list', (t) async {
    final dir = Directory.systemTemp.createTempSync('plainfix');
    addTearDown(() => dir.deleteSync(recursive: true));
    PathProviderPlatform.instance = FakePaths(dir.path);
    final asked = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      sendChannel,
      (call) async => asked.add(call.method),
    );
    await t.runAsync(app.main);
    await t.pumpAndSettle();
    expect(find.text('What broke?'), findsOne);
    expect(asked, ['stop']);
  });

  test('the browser keeps its data in IndexedDB', () async {
    expect(await web.openStore(), isA<IdbStore>());
  });
}
