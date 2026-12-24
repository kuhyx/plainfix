import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plainfix/app/file_store.dart';
import 'package:plainfix/app/idb_store.dart';
import 'package:plainfix/app/local_store.dart';
import 'package:plainfix/app/open_store.dart' as native;
import 'package:plainfix/app/open_store_web.dart' as web;

import 'support.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('plainfix-store'));
  tearDown(() => root.deleteSync(recursive: true));

  void behaves(String name, LocalStore Function() open) => test(name, () async {
    final store = open();
    expect(await store.readState(), isNull);
    await store.writeState('one');
    await store.writeState('two');
    expect(await store.readState(), 'two');

    expect(await store.readMedia('abcd.jpg'), isNull);
    await store.deleteMedia('abcd.jpg');
    await store.saveMedia('abcd.jpg', Uint8List.fromList([1, 2]));
    expect(await store.readMedia('abcd.jpg'), [1, 2]);
    await store.deleteMedia('abcd.jpg');
    expect(await store.readMedia('abcd.jpg'), isNull);
  });

  behaves('files', () => FileStore(Directory('${root.path}/new')));
  behaves('browser database', () => IdbStore(newIdbFactoryMemory()));

  test('each platform opens its own store', () async {
    PathProviderPlatform.instance = FakePaths(root.path);
    final store = await native.openStore();
    await store.writeState('x');
    expect(File('${root.path}/state.json').readAsStringSync(), 'x');
    expect(await web.openStore(), isA<IdbStore>());
  });
}
