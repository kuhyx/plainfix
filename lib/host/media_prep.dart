import 'dart:io';

import '../core/repair.dart';

typedef RunTool = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

/// Turns what the user sent into what Claude can take in: it reads pictures
/// and text, not video or sound. A video becomes still pictures, its speech
/// text (whisper.cpp) and its sound a picture (ffmpeg).
class MediaPrep {
  const MediaPrep({this.run = Process.run, this.speechModel});

  final RunTool run;

  /// A whisper.cpp model file; without it speech is not written down.
  final File? speechModel;

  static const _readable = {'jpg', 'jpeg', 'png', 'webp', 'gif'};

  /// What [media] in `<folder>/media` holds, with the paths (from [folder])
  /// Claude must read. Made once, then kept in `<folder>/view`.
  Future<String> describe(Media media, Directory folder) async {
    final view = Directory('${folder.path}/view');
    final kept = File('${view.path}/${media.id}.txt');
    if (kept.existsSync()) return kept.readAsStringSync();
    view.createSync(recursive: true);
    final text = await switch (media.kind) {
      MediaKind.photo => _photo(media, folder),
      MediaKind.video => _video(media, folder),
      MediaKind.sound => _sound(media, folder, 'a sound recording'),
    };
    kept.writeAsStringSync(text);
    return text;
  }

  Future<bool> _ffmpeg(List<String> arguments) async =>
      await _output('ffmpeg', ['-v', 'error', '-y', ...arguments]) != null;

  /// What the tool printed, or null when it failed or is not installed.
  Future<String?> _output(String tool, List<String> arguments) async {
    try {
      final result = await run(tool, arguments);
      return result.exitCode == 0 ? '${result.stdout}'.trim() : null;
    } on ProcessException {
      return null;
    }
  }

  static const _fit =
      "scale='min(2000,iw)':'min(2000,ih)':force_original_aspect_ratio=decrease";

  Future<String> _photo(Media media, Directory folder) async {
    final small = 'view/${media.id}.jpg';
    final made = await _ffmpeg([
      '-i', '${folder.path}/media/${media.id}', //
      '-vf', _fit, '-frames:v', '1', '-q:v', '3', '${folder.path}/$small',
    ]);
    if (made) return 'a photo, read $small';
    return _readable.contains(media.id.split('.').last)
        ? 'a photo, read media/${media.id}'
        : 'a photo in a format that cannot be read; ask for a JPG';
  }

  Future<String> _video(Media media, Directory folder) async {
    final file = '${folder.path}/media/${media.id}';
    final length = double.tryParse(
      await _output('ffprobe', [
            '-v', 'error', '-show_entries', 'format=duration', //
            '-of', 'default=nk=1:nw=1', file,
          ]) ??
          '',
    );
    if (length == null || length <= 0) {
      return 'a video that cannot be read; ask for photos';
    }
    final count = (length / 2).round().clamp(4, 12);
    final made = await _ffmpeg([
      '-i', file, '-vf', 'fps=$count/$length,$_fit', //
      '-frames:v', '$count', '-q:v', '3',
      '${folder.path}/view/${media.id}-%02d.jpg',
    ]);
    final stills = [
      for (var i = 1; i <= count; i++)
        if (File('${folder.path}/view/${media.id}-${'$i'.padLeft(2, '0')}.jpg')
            .existsSync())
          'view/${media.id}-${'$i'.padLeft(2, '0')}.jpg',
    ];
    final pictures = made && stills.isNotEmpty
        ? 'read these stills, evenly spread in time: ${stills.join(', ')}'
        : 'its pictures cannot be read';
    return 'a video of ${length.round()} s; $pictures; '
        '${await _sound(media, folder, 'its sound')}';
  }

  Future<String> _sound(Media media, Directory folder, String name) async {
    final wav = '${folder.path}/view/${media.id}.wav';
    final hasSound = await _ffmpeg([
      '-i', '${folder.path}/media/${media.id}', //
      '-vn', '-ar', '16000', '-ac', '1', wav,
    ]);
    if (!hasSound) return '$name: none';
    final plot = 'view/${media.id}.sound.png';
    final plotted = await _ffmpeg([
      '-i', wav, '-lavfi', 'showspectrumpic=s=1200x500', //
      '${folder.path}/$plot',
    ]);
    final model = speechModel;
    final speech = model == null || !model.existsSync()
        ? null
        : await _output('whisper-cli', [
            '-m',
            model.path,
            '-f',
            wav,
            '-l',
            'auto',
            '-nt',
            '-np',
          ]);
    return [
      name,
      if (plotted) 'as a picture: read $plot',
      speech == null ? 'speech was not written down' : 'speech: "$speech"',
    ].join('; ');
  }
}
