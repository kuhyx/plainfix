import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/json_read.dart';
import '../core/ops.dart';
import '../core/repair.dart';
import '../core/work.dart';

/// Where the PC is, and the code that lets this app in.
class HostAddress {
  const HostAddress(this.url, this.code);

  factory HostAddress.fromJson(Json j) =>
      HostAddress(Uri.parse(j.str('url')), j.str('code'));

  static const defaultPort = 8790;

  /// A name the whole web knows: no IP address, no name of a home network.
  static final _webName = RegExp(
    r'\.(?!(local|lan|home|internal|arpa)$)[a-z][a-z0-9-]*$',
  );

  /// What the user typed, made whole: "192.168.1.5" or "pc.example.org" is
  /// enough. The code must not cross the web in the clear, so a web name with
  /// no port gets https.
  static HostAddress? parse(String address, String code) {
    final text = address.trim();
    final bare = !text.contains('://');
    var uri = Uri.tryParse(bare ? 'http://$text' : text);
    if (uri == null || uri.host.isEmpty || code.trim().isEmpty) return null;
    if (bare && !uri.hasPort && _webName.hasMatch(uri.host)) {
      uri = uri.replace(scheme: 'https');
    }
    final url = uri.hasPort || uri.scheme == 'https'
        ? uri
        : uri.replace(port: defaultPort);
    return HostAddress(Uri.parse(url.origin), code.trim());
  }

  final Uri url;
  final String code;

  /// Whether [url] means the device the app runs on.
  bool get isThisDevice => const {'127.0.0.1', 'localhost'}.contains(url.host);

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
    Map<String, String>? query,
    Object? body,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final request = http.Request(
      method,
      address.url.replace(
        pathSegments: ['api', ...path],
        queryParameters: query,
      ),
    )..headers['authorization'] = 'Bearer ${address.code}';
    if (body is Uint8List) request.bodyBytes = body;
    if (body is String) request.body = body;
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request))
          .timeout(timeout);
    } on Exception {
      throw HostTrouble(
        address.isThisDevice
            ? 'Your PC does not answer. The address ${address.url.host} works '
                  'only on the PC itself or over a USB cable.'
            : 'Your PC does not answer.',
      );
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

  /// What was done in the turn that runs on repair [id], added to [before];
  /// null when no turn runs, or the PC is too old to tell.
  Future<Work?> work(String id, Work? before) async {
    final response = await _send(
      'GET',
      ['work', id],
      query: {'run': ?before?.run, 'from': '${before?.steps.length ?? 0}'},
    );
    if (response.statusCode != 200) return null;
    try {
      final j = jsonDecode(response.body);
      return j is Map ? Work.fromJson(j.cast(), before) : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> sendOp(RepairOp op) =>
      _send('POST', ['ops'], body: jsonEncode(op.toJson()));

  /// Which files of repair [id] the PC has already.
  Future<Set<String>> mediaThere(String id) async {
    final response = await _send('GET', ['media', id]);
    if (response.statusCode != 200) return const {};
    try {
      final ids = jsonDecode(response.body);
      return ids is List ? ids.whereType<String>().toSet() : const {};
    } on FormatException {
      return const {};
    }
  }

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
