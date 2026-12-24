import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/json_read.dart';
import '../core/ops.dart';
import '../core/repair.dart';

/// Where the PC is, and the code that lets this app in.
class HostAddress {
  const HostAddress(this.url, this.code);

  factory HostAddress.fromJson(Json j) =>
      HostAddress(Uri.parse(j.str('url')), j.str('code'));

  static const defaultPort = 8790;

  /// What the user typed, made whole: "192.168.1.5" is enough.
  static HostAddress? parse(String address, String code) {
    final text = address.trim();
    final uri = Uri.tryParse(text.contains('://') ? text : 'http://$text');
    if (uri == null || uri.host.isEmpty || code.trim().isEmpty) return null;
    final url = uri.hasPort || uri.scheme == 'https'
        ? uri
        : uri.replace(port: defaultPort);
    return HostAddress(Uri.parse(url.origin), code.trim());
  }

  final Uri url;
  final String code;

  Json toJson() => {'url': '$url', 'code': code};
}

/// The PC said no to one thing for good: sending it again cannot help.
class Refused implements Exception {
  const Refused(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The PC could not be reached, or would not let this app in.
class HostTrouble implements Exception {
  const HostTrouble(this.message);

  final String message;

  @override
  String toString() => message;
}

/// All repairs on the PC, and what Claude does on each right now.
typedef HostState = ({List<Repair> repairs, Map<String, String> progress});

class HostClient {
  HostClient(this.address, this._http);

  final HostAddress address;
  final http.Client _http;

  Future<http.Response> _send(
    String method,
    List<String> path, {
    Object? body,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final request = http.Request(
      method,
      address.url.replace(pathSegments: ['api', ...path]),
    )..headers['authorization'] = 'Bearer ${address.code}';
    if (body is Uint8List) request.bodyBytes = body;
    if (body is String) request.body = body;
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request))
          .timeout(timeout);
    } on Exception {
      throw const HostTrouble('Your PC does not answer.');
    }
    return switch (response.statusCode) {
      200 || 404 => response,
      400 => throw Refused(response.body),
      401 => throw const HostTrouble('The code is wrong.'),
      final code => throw HostTrouble('Your PC has a fault ($code).'),
    };
  }

  Future<HostState> state() async {
    final response = await _send('GET', ['repairs']);
    try {
      final list = <String, Object?>{'repairs': jsonDecode(response.body)}
          .objects('repairs', (r) => r);
      return (
        repairs: [for (final r in list) Repair.fromJson(r)],
        progress: {for (final r in list) r.str('id'): r.optStr('progress')},
      );
    } on FormatException {
      throw const HostTrouble('This address is not a plainfix PC.');
    }
  }

  Future<void> sendOp(RepairOp op) =>
      _send('POST', ['ops'], body: jsonEncode(op.toJson()));

  /// Large videos on a slow network take a while.
  Future<void> putMedia(String repairId, String id, Uint8List bytes) => _send(
    'PUT',
    ['media', repairId, id],
    body: bytes,
    timeout: const Duration(minutes: 10),
  );

  Future<Uint8List?> media(String repairId, String id) async {
    final response = await _send('GET', ['media', repairId, id]);
    return response.statusCode == 200 ? response.bodyBytes : null;
  }
}
