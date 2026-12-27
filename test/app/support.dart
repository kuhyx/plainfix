import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:phone_claude/phone_claude.dart';
import 'package:plainfix/app/controller.dart';
import 'package:plainfix/core/host_client.dart';
import 'package:plainfix/app/local_store.dart';
import 'package:plainfix/core/ops.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/host/work_log.dart';
import 'package:plainfix/rules/plain_rules.dart';
import 'package:plainfix/rules/plain_words.dart';

import '../repairs.dart';

class FakePaths extends PathProviderPlatform {
  FakePaths(this.path);

  final String path;

  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class MemoryStore implements LocalStore {
  String? state;
  final files = <String, Uint8List>{};

  @override
  Future<String?> readState() async => state;
  @override
  Future<void> writeState(String text) async => state = text;
  @override
  Future<void> saveMedia(String id, Uint8List bytes) async => files[id] = bytes;
  @override
  Future<Uint8List?> readMedia(String id) async => files[id];
  @override
  Future<void> deleteMedia(String id) async => files.remove(id);
}

/// A PC in memory: takes ops with the same code as the real one.
class FakePc {
  final repairs = <String, Repair>{};
  final files = <String, Uint8List>{};
  final progress = <String, String>{};
  final work = <String, WorkLog>{};
  final calls = <String>[];
  bool down = false;
  int? answerWith;
  String refuse = '';

  /// Runs while an op is on its way.
  Future<void> Function()? onOp;

  /// Runs while a file is on its way.
  Future<void> Function()? onFile;

  static final address = HostAddress(Uri.parse('http://pc:8790'), 'code');

  late final client = MockClient((request) async {
    final path = request.url.pathSegments.skip(1).toList();
    calls.add('${request.method} ${path.join('/')}');
    if (down) throw http.ClientException('no route');
    if (answerWith != null) return http.Response('odd', answerWith!);
    if (request.headers['authorization'] != 'Bearer code') {
      return http.Response('', 401);
    }
    switch ((request.method, path)) {
      case ('GET', ['repairs']):
        return _json([
          for (final r in repairs.values)
            {
              ...r.toJson(),
              'progress': work[r.id]?.line ?? progress[r.id] ?? '',
            },
        ]);
      case ('POST', ['ops']):
        if (refuse.isNotEmpty) return http.Response(refuse, 400);
        final op = RepairOp.fromJson((jsonDecode(request.body) as Map).cast());
        final after = op.apply(repairs[op.repairId]);
        after == null
            ? repairs.remove(op.repairId)
            : repairs[op.repairId] = after;
        await onOp?.call();
        return _json(after?.toJson());
      case ('GET', ['work', final id]) when repairs.containsKey(id):
        final asked = request.url.queryParameters;
        return _json(
          work[id]?.since(asked['run'] ?? '', int.parse(asked['from']!)),
        );
      case ('GET', ['media', _]):
        return _json(files.keys.toList());
      case ('PUT', ['media', _, final id]):
        await onFile?.call();
        files[id] = request.bodyBytes;
        return http.Response('', 200);
      case ('GET', ['media', _, final id]) when files.containsKey(id):
        return http.Response.bytes(files[id]!, 200);
      default:
        return http.Response('', 404);
    }
  });

  http.Response _json(Object? body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
}

/// The app's brain on [store], linked to [pc] when there is one.
AppController controller({
  MemoryStore? store,
  FakePc? pc,
  PhoneClaude? phone,
  DateTime Function()? now,
  bool closes = true,
}) {
  final app = AppController(
    store: store ?? MemoryStore(),
    rules: PlainRules(plainWords),
    client: pc?.client ?? MockClient((_) async => http.Response('', 500)),
    phone: phone,
    now: now ?? () => t0,
    random: Random(1),
  );
  if (closes) addTearDown(app.dispose);
  return app;
}

/// Lets each waiting future run.
Future<void> settle() => pumpEventQueue(times: 60);

/// An app linked to [pc].
Future<AppController> linked(
  FakePc pc, [
  MemoryStore? store,
  PhoneClaude? phone,
]) async {
  final app = controller(pc: pc, store: store, phone: phone);
  await app.connect(FakePc.address);
  return app;
}
