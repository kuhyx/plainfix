import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plainfix/core/repair.dart';
import 'package:plainfix/host/media_prep.dart';

void main() {
  late Directory folder;
  late List<String> calls;
  late Set<String> broken;
  late String length;
  late bool drawsStills;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('plainfix-media');
    calls = [];
    broken = {};
    length = '9.6\n';
    drawsStills = true;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  /// Stands in for ffmpeg, ffprobe and whisper-cli.
  Future<ProcessResult> run(String tool, List<String> arguments) async {
    final what = arguments.contains('-vn')
        ? 'wav'
        : arguments.contains('-lavfi')
        ? 'plot'
        : tool;
    calls.add(what);
    if (broken.contains('no $what')) throw ProcessException(tool, arguments);
    if (broken.contains(what)) return ProcessResult(1, 1, '', 'bad');
    if (arguments.last.contains('%02d') && drawsStills) {
      for (final n in ['01', '02', '03', '04', '05']) {
        File(arguments.last.replaceFirst('%02d', n)).writeAsStringSync('');
      }
    }
    return ProcessResult(1, 0, switch (tool) {
      'ffprobe' => length,
      'whisper-cli' => ' It hums. \n',
      _ => '',
    }, '');
  }

  Future<String> describe(String id, MediaKind kind, {bool model = true}) {
    final file = File('${folder.path}/model.bin');
    if (model) file.writeAsStringSync('');
    return MediaPrep(
      run: run,
      speechModel: file,
    ).describe(Media(id, kind), folder);
  }

  test('a photo is made small, once', () async {
    expect(
      await describe('abcd.jpg', MediaKind.photo),
      'a photo, read view/abcd.jpg.jpg',
    );
    await describe('abcd.jpg', MediaKind.photo);
    expect(calls, ['ffmpeg'], reason: 'the second answer was kept');
  });

  test('with no ffmpeg Claude gets the photo as it is, if it can', () async {
    broken = {'no ffmpeg'};
    expect(
      await describe('abcd.png', MediaKind.photo),
      'a photo, read media/abcd.png',
    );
    expect(
      await describe('abcd.heic', MediaKind.photo),
      contains('ask for a JPG'),
    );
  });

  test('a video becomes stills, speech and a picture of its sound', () async {
    expect(
      await describe('abcd.mp4', MediaKind.video),
      'a video of 10 s; read these stills, evenly spread in time: '
      'view/abcd.mp4-01.jpg, view/abcd.mp4-02.jpg, view/abcd.mp4-03.jpg, '
      'view/abcd.mp4-04.jpg, view/abcd.mp4-05.jpg; its sound; '
      'as a picture: read view/abcd.mp4.sound.png; speech: "It hums."',
    );
  });

  test('a video in part or in whole unreadable says so', () async {
    drawsStills = false;
    broken = {'wav'};
    expect(
      await describe('aaaa.mp4', MediaKind.video),
      'a video of 10 s; its pictures cannot be read; its sound: none',
    );
    length = 'N/A';
    expect(
      await describe('bbbb.mp4', MediaKind.video),
      'a video that cannot be read; ask for photos',
    );
    broken = {'ffprobe'};
    expect(
      await describe('cccc.mp4', MediaKind.video),
      contains('cannot be read'),
    );
  });

  test('sound with no speech program or model still goes through', () async {
    broken = {'no whisper-cli', 'plot'};
    expect(
      await describe('aaaa.m4a', MediaKind.sound),
      'a sound recording; speech was not written down',
    );
    broken = {};
    File('${folder.path}/model.bin').deleteSync();
    expect(
      await describe('cccc.m4a', MediaKind.sound, model: false),
      'a sound recording; as a picture: read view/cccc.m4a.sound.png; '
      'speech was not written down',
    );
  });
}
