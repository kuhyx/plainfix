import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plainfix/app/composer.dart';
import 'package:plainfix/core/repair.dart';

import 'screens.dart';
import 'support.dart';

void main() {
  final sent = <(String, List<Media>)>[];
  setUp(sent.clear);

  Future<void> open(WidgetTester tester) => show(
    tester,
    Composer(
      app: controller(),
      hint: 'Write',
      onSend: (text, media) async => sent.add((text, media)),
    ),
  );

  testWidgets('sends the text and the files, then starts afresh', (t) async {
    final picker = FakePicker();
    await open(t);
    await type(t, 'Write', ' It hums. ');
    await tap(t, 'Photo');
    picker.next = [FakePicker.file('clip.MP4')];
    await tap(t, 'Video');
    picker.next = [FakePicker.file('hum.m4a'), FakePicker.file('b.png')];
    await tap(t, 'Files');
    expect(find.text('photo 1'), findsOne);
    expect(find.text('video 2'), findsOne);
    expect(find.text('sound 3'), findsOne);

    await tap(
      t,
      find.descendant(
        of: find.widgetWithText(InputChip, 'photo 1'),
        matching: find.byTooltip('Delete'),
      ),
    );
    await tap(t, 'Send');
    final (text, media) = sent.single;
    expect(text, 'It hums.');
    expect(media.map((m) => m.kind), [
      MediaKind.video,
      MediaKind.sound,
      MediaKind.photo,
    ]);
    expect(find.byType(InputChip), findsNothing);
    expect(find.text(' It hums. '), findsNothing);
  });

  testWidgets('sends nothing when there is nothing to send', (t) async {
    FakePicker().next = [];
    await open(t);
    await tap(t, 'Photo');
    await tap(t, 'Send');
    expect(sent, isEmpty);
  });

  testWidgets('says so when a file cannot be used', (t) async {
    FakePicker().next = [FakePicker.file('a.exe'), FakePicker.file('b.jpg')];
    await open(t);
    await tap(t, 'Files');
    expect(find.text('This kind of file does not work here.'), findsOne);
    expect(find.byType(InputChip), findsOne);
  });

  testWidgets('says so when the camera is not let in', (t) async {
    FakePicker().broken = true;
    await open(t);
    await tap(t, 'Photo');
    expect(find.textContaining('No file was added'), findsOne);
  });

  testWidgets('has no camera buttons where there is no camera', (t) async {
    FakePicker(camera: false);
    await open(t);
    expect(find.text('Photo'), findsNothing);
    expect(find.text('Files'), findsOne);
  });
}
