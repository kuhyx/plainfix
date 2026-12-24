import 'package:design_system/design_system.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/repair.dart';
import 'controller.dart';

/// The files the user adds to a message: buttons to add, and a chip for each.
class MediaField extends StatelessWidget {
  const MediaField({
    required this.app,
    required this.media,
    required this.onChanged,
    super.key,
  });

  /// The PC makes photos this small for Claude anyway; sent whole, each one
  /// takes minutes on a slow link.
  static const _side = 2000.0;
  static const _quality = 85;

  final AppController app;
  final List<Media> media;
  final ValueChanged<List<Media>> onChanged;

  Future<void> _add(
    BuildContext context,
    Future<List<XFile>> Function(ImagePicker) pick,
  ) async {
    try {
      final files = await pick(ImagePicker());
      final kept = await app.keep([
        for (final f in files) (name: f.name, bytes: await f.readAsBytes()),
      ]);
      if (kept.isNotEmpty) onChanged([...media, ...kept]);
      if (kept.length < files.length && context.mounted) {
        showError(context, 'This kind of file does not work here.');
      }
    } on Exception catch (e) {
      if (context.mounted) showError(context, 'No file was added: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final camera = ImagePicker().supportsImageSource(ImageSource.camera);
    Widget button(
      IconData icon,
      String label,
      Future<List<XFile>> Function(ImagePicker) pick,
    ) => OutlinedButton.icon(
      onPressed: () => _add(context, pick),
      icon: Icon(icon),
      label: Text(label),
    );
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        if (camera) ...[
          button(
            Icons.photo_camera_outlined,
            'Photo',
            (p) async => [
              ?await p.pickImage(
                source: ImageSource.camera,
                maxWidth: _side,
                maxHeight: _side,
                imageQuality: _quality,
              ),
            ],
          ),
          button(
            Icons.videocam_outlined,
            'Video',
            (p) async => [?await p.pickVideo(source: ImageSource.camera)],
          ),
        ],
        button(
          Icons.attach_file,
          'Files',
          (p) => p.pickMultipleMedia(
            maxWidth: _side,
            maxHeight: _side,
            imageQuality: _quality,
          ),
        ),
        for (final (i, m) in media.indexed)
          InputChip(
            avatar: Icon(mediaIcon(m.kind)),
            label: Text('${m.kind.name} ${i + 1}'),
            onDeleted: () => onChanged([...media]..removeAt(i)),
          ),
      ],
    );
  }
}

IconData mediaIcon(MediaKind kind) => switch (kind) {
  MediaKind.photo => Icons.photo_outlined,
  MediaKind.video => Icons.movie_outlined,
  MediaKind.sound => Icons.graphic_eq,
};

/// A text box with files, for one message to Claude.
class Composer extends StatefulWidget {
  const Composer({
    required this.app,
    required this.hint,
    required this.onSend,
    super.key,
  });

  final AppController app;
  final String hint;
  final Future<void> Function(String text, List<Media> media) onSend;

  @override
  State<Composer> createState() => _ComposerState();
}

class _ComposerState extends State<Composer> {
  final _text = TextEditingController();
  List<Media> _media = const [];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    final media = _media;
    if (text.isEmpty && media.isEmpty) return;
    _text.clear();
    setState(() => _media = const []);
    await widget.onSend(text, media);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.sm,
    children: [
      TextField(
        controller: _text,
        minLines: 1,
        maxLines: 5,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(hintText: widget.hint),
      ),
      MediaField(
        app: widget.app,
        media: _media,
        onChanged: (m) => setState(() => _media = m),
      ),
      FilledButton.icon(
        onPressed: _send,
        icon: const Icon(Icons.send),
        label: const Text('Send'),
      ),
    ],
  );
}
