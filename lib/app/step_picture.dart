import 'dart:async';
import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ops.dart';
import '../core/repair.dart';
import 'controller.dart';

/// What to do in a step, as a picture. While Claude still draws it, a box of
/// the same size holds its place, so the buttons below do not jump.
class StepPicture extends StatelessWidget {
  const StepPicture({
    required this.app,
    required this.repair,
    required this.step,
    super.key,
  });

  final AppController app;
  final Repair repair;
  final int step;

  @override
  Widget build(BuildContext context) {
    final id = repair.pictures?[step];
    if (id != null) {
      return _Frame(_Loaded(app, repair.id, id, key: ValueKey(id)));
    }
    // Only a PC draws.
    if (app.byHand(repair.id)) return const SizedBox.shrink();
    if (repair.isDrawing) {
      return const _Frame(_Wait('Claude draws this step. It takes a while.'));
    }
    if (repair.pictureError.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('No picture. ${repair.pictureError}'),
        TextButton.icon(
          onPressed: () =>
              app.act(RetryTurn(repairId: repair.id, at: app.now().toUtc())),
          icon: const Icon(Icons.refresh),
          label: const Text('Draw again'),
        ),
      ],
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame(this.child);

  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: Center(
      child: ConstrainedBox(
        // On a wide screen the words below must stay in view.
        constraints: const BoxConstraints(maxWidth: 560),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.sm),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

class _Wait extends StatelessWidget {
  const _Wait(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    spacing: AppSpacing.md,
    children: [
      const CircularProgressIndicator(),
      Text(text, textAlign: TextAlign.center),
    ],
  );
}

class _Loaded extends StatefulWidget {
  const _Loaded(this.app, this.repairId, this.id, {super.key});

  final AppController app;
  final String repairId;
  final String id;

  @override
  State<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends State<_Loaded> {
  late Future<Uint8List?> _bytes = _load();

  Future<Uint8List?> _load() => widget.app.media(widget.repairId, widget.id);

  /// The picture alone, to zoom in on.
  void _zoom(Uint8List bytes) => unawaited(
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(),
          body: SafeArea(
            child: InteractiveViewer(
              maxScale: 6,
              child: Center(child: Image.memory(bytes)),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _bytes,
    builder: (context, loaded) {
      final bytes = loaded.data;
      if (bytes != null) {
        return Semantics(
          label: 'Picture of this step',
          button: true,
          // one-look: the picture itself opens large when tapped; it has no button face.
          child: InkWell(
            onTap: () => _zoom(bytes),
            child: Image.memory(bytes, excludeFromSemantics: true),
          ),
        );
      }
      if (loaded.connectionState != ConnectionState.done) {
        return const _Wait('Loads the picture');
      }
      return Center(
        child: TextButton.icon(
          onPressed: () => setState(() {
            _bytes = _load();
          }),
          icon: const Icon(Icons.refresh),
          label: const Text('Load the picture'),
        ),
      );
    },
  );
}
