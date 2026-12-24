import 'dart:convert';
import 'dart:io';

import '../core/ops.dart';
import '../core/repair.dart';
import 'repair_host.dart';

/// The small HTTP door the app comes through. Every request must carry the
/// pair code, on this PC too: a turn spends the user's Claude plan.
class HostServer {
  HostServer(this.host, {required this.code, this.maxUpload = 1 << 30});

  final RepairHost host;
  final String code;

  /// Largest file taken, in bytes.
  final int maxUpload;

  Future<HttpServer> listen(InternetAddress address, int port) async {
    final server = await HttpServer.bind(address, port);
    server.listen(handle);
    return server;
  }

  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.headers.value('authorization') != 'Bearer $code') {
        response.statusCode = HttpStatus.unauthorized;
      } else {
        await _route(request);
      }
    } on FormatException catch (e) {
      response
        ..statusCode = HttpStatus.badRequest
        ..headers.contentType = ContentType('text', 'plain', charset: 'utf-8')
        ..write(e.message);
    } on Exception catch (e) {
      stderr.writeln('${request.method} ${request.uri.path}: $e');
      response.statusCode = HttpStatus.internalServerError;
    }
    await response.close();
  }

  Future<void> _route(HttpRequest request) async {
    final store = host.store;
    switch ((request.method, request.uri.pathSegments)) {
      case ('GET', ['api', 'repairs']):
        _json(request, [for (final r in store.all()) _view(r)]);
      case ('POST', ['api', 'ops']):
        final body = jsonDecode(await utf8.decodeStream(request));
        if (body is! Map) throw const FormatException('an op is an object');
        final op = RepairOp.fromJson(body.cast());
        final missing = [
          for (final m in op.media)
            if (!store.mediaFile(op.repairId, m.id).existsSync()) m.id,
        ];
        if (missing.isNotEmpty) {
          throw FormatException('send these files first: $missing');
        }
        final after = host.handle(op);
        _json(request, after == null ? null : _view(after));
      case ('GET', ['api', 'work', final id]):
        final asked = request.uri.queryParameters;
        _json(
          request,
          host
              .work(id)
              ?.since(
                asked['run'] ?? '',
                int.tryParse('${asked['from']}') ?? 0,
              ),
        );
      case ('PUT', ['api', 'media', final id, final mediaId])
          when isSafeId(id) && isSafeMediaId(mediaId):
        await _save(request, store.mediaFile(id, mediaId));
      case ('GET', ['api', 'media', final id]) when isSafeId(id):
        _json(request, store.mediaIds(id));
      case ('GET', ['api', 'media', final id, final mediaId])
          when isSafeId(id) && isSafeMediaId(mediaId):
        final file = store.mediaFile(id, mediaId);
        if (file.existsSync()) {
          await request.response.addStream(file.openRead());
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
      default:
        request.response.statusCode = HttpStatus.notFound;
    }
  }

  Map<String, Object?> _view(Repair r) => {
    ...r.toJson(),
    'progress': host.work(r.id)?.line ?? '',
  };

  void _json(HttpRequest request, Object? body) => request.response
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));

  /// A cut upload leaves no file, so an op can trust the files it finds.
  Future<void> _save(HttpRequest request, File file) async {
    file.parent.createSync(recursive: true);
    final part = File('${file.path}.part');
    final sink = part.openWrite();
    var size = 0;
    try {
      await for (final chunk in request) {
        size += chunk.length;
        if (size > maxUpload) throw const FormatException('file too large');
        sink.add(chunk);
      }
      await sink.close();
      part.renameSync(file.path);
    } on Exception {
      await sink.close();
      part.deleteSync();
      rethrow;
    }
  }
}
