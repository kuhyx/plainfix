import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:plainfix/core/host_client.dart';

void main() {
  test('a typed address is made whole', () {
    String? url(String text) => HostAddress.parse(text, ' c ')?.url.toString();
    expect(url('192.168.1.5'), 'http://192.168.1.5:8790');
    expect(url(' 192.168.1.5:9000/ '), 'http://192.168.1.5:9000');
    expect(url('https://pc.example/x'), 'https://pc.example');
    expect(url('PC.example.org'), 'https://pc.example.org');
    expect(url('pc.example.org:9000'), 'http://pc.example.org:9000');
    expect(url('http://pc.example.org'), 'http://pc.example.org:8790');
    expect(url('pc.local'), 'http://pc.local:8790');
    expect(url(''), isNull);
    expect(url('http://[bad'), isNull);
    expect(HostAddress.parse('pc', ' '), isNull);
    expect(HostAddress.parse('pc', ' c ')!.code, 'c');
  });

  test('an address comes back whole from JSON', () {
    final a = HostAddress(Uri.parse('http://pc:8790'), 'c');
    expect(HostAddress.fromJson(a.toJson()).toJson(), a.toJson());
  });

  HostClient answering(int status, String body) => HostClient(
    HostAddress(Uri.parse('http://pc:8790'), 'c'),
    MockClient((_) async => http.Response(body, status)),
  );

  test('each kind of trouble has its own words', () async {
    Matcher trouble(String why) =>
        throwsA(isA<HostTrouble>().having((e) => '$e', 'text', contains(why)));
    await expectLater(answering(401, '').state(), trouble('code is wrong'));
    await expectLater(answering(500, '').state(), trouble('fault (500)'));
    await expectLater(
      answering(200, '<html>').state(),
      trouble('not a plainfix PC'),
    );
    await expectLater(
      answering(400, 'too big').putMedia('repair-1', 'a.jpg', Uint8List(1)),
      throwsA(isA<Refused>().having((e) => '$e', 'text', 'too big')),
    );
  });

  test('an address that means this device says when it works', () async {
    Future<Object?> why(String url) => HostClient(
      HostAddress(Uri.parse(url), 'c'),
      MockClient((_) async => throw http.ClientException('no route')),
    ).state().then<Object?>((_) => null, onError: (Object e) => '$e');
    expect(await why('http://127.0.0.1:8790'), contains('USB cable'));
    expect(await why('http://pc:8790'), 'Your PC does not answer.');
  });

  test('a PC that cannot tell what is done gives null', () async {
    for (final (status, body) in [(404, ''), (200, 'null'), (200, '<html>')]) {
      expect(await answering(status, body).work('repair-1', null), isNull);
    }
  });

  test('an odd list of files is as good as none', () async {
    for (final (status, body) in [(404, ''), (200, 'x'), (200, '{}')]) {
      expect(await answering(status, body).mediaThere('repair-1'), isEmpty);
    }
    expect(await answering(200, '["a.jpg"]').mediaThere('repair-1'), {'a.jpg'});
  });

  test('a file the PC does not have is null', () async {
    expect(await answering(404, '').media('repair-1', 'abcd.jpg'), isNull);
    expect(await answering(200, 'x').media('repair-1', 'abcd.jpg'), [120]);
  });
}
