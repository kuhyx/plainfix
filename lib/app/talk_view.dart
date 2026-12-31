import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ops.dart';
import '../core/prompt.dart';
import '../core/repair.dart';
import 'by_label.dart';
import 'composer.dart';
import 'controller.dart';

/// All that the user and Claude said, and a box to say more.
class TalkView extends StatelessWidget {
  const TalkView({
    required this.app,
    required this.repair,
    this.heading,
    super.key,
  });

  final AppController app;
  final Repair repair;

  /// The repair's name, over what was said.
  final Widget? heading;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(AppSpacing.md) + AppPage.room,
    children: [
      ?heading,
      for (final m in repair.messages) _Bubble(app, repair, m),
      // Said by the small model: Claude can still look at it.
      if (repair.endsSmall && repair.status != Status.thinking)
        OutlinedButton.icon(
          onPressed: () =>
              app.act(RetryTurn(repairId: repair.id, at: app.now().toUtc())),
          icon: const Icon(Icons.fact_check_outlined),
          label: const Text('Claude'),
        ),
      const SizedBox(height: AppSpacing.md),
      if (repair.status == Status.thinking &&
          app.byHand(repair.id) &&
          !app.isOnPhone(repair.id))
        HandPanel(app: app, repair: repair)
      else
        Composer(
          app: app,
          hint: 'Message',
          onSend: (text, media) => app.act(
            SendMessage(
              repairId: repair.id,
              at: app.now().toUtc(),
              messageId: app.newId(),
              text: text,
              media: media,
            ),
          ),
        ),
    ],
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.app, this.repair, this.message);

  final AppController app;
  final Repair repair;
  final Message message;

  @override
  Widget build(BuildContext context) {
    final step = message.step;
    return AppCard(
      margin: const EdgeInsets.all(AppSpacing.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          Text(
            '${message.fromUser ? 'You' : 'Claude'}'
            '${step == null ? '' : ' · step ${step + 1}'}',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          if (message.text.isNotEmpty) SelectableText(message.text),
          for (final (i, q) in message.questions.indexed)
            Text('${i + 1}. ${q.text}'),
          for (final m in message.media) MediaThumb(app, repair.id, m),
          if (message.by case final by?) ByLabel(by),
        ],
      ),
    );
  }
}

/// A photo as a small picture; other files as an icon.
class MediaThumb extends StatefulWidget {
  const MediaThumb(this.app, this.repairId, this.media, {super.key});

  final AppController app;
  final String repairId;
  final Media media;

  @override
  State<MediaThumb> createState() => _MediaThumbState();
}

class _MediaThumbState extends State<MediaThumb> {
  late final Future<Uint8List?>? _bytes = widget.media.kind == MediaKind.photo
      ? widget.app.media(widget.repairId, widget.media.id)
      : null;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(mediaIcon(widget.media.kind), size: AppSpacing.xxl);
    return FutureBuilder(
      future: _bytes,
      builder: (context, bytes) => bytes.data == null
          ? icon
          : Image.memory(
              bytes.data!,
              height: 160,
              cacheHeight: 480,
              errorBuilder: (_, _, _) => icon,
            ),
    );
  }
}

/// For a repair with no PC: the user carries the text to a Claude chat of
/// their own and brings the answer back.
class HandPanel extends StatefulWidget {
  const HandPanel({required this.app, required this.repair, super.key});

  final AppController app;
  final Repair repair;

  @override
  State<HandPanel> createState() => _HandPanelState();
}

class _HandPanelState extends State<HandPanel> {
  final _answer = TextEditingController();
  List<String> _problems = const [];

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showToast(context, 'Copied');
  }

  Future<void> _use({bool anyway = false}) async {
    final problems = await widget.app.takeAnswer(
      widget.repair.id,
      _answer.text,
      anyway: anyway,
    );
    if (mounted) setState(() => _problems = problems);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: AppSpacing.sm,
    children: [
      // Copy, paste it in a chat with the photos, bring the answer back.
      const ExcludeSemantics(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          spacing: AppSpacing.sm,
          children: [
            Icon(Icons.copy),
            Icon(Icons.arrow_forward),
            Icon(Icons.forum_outlined),
            Icon(Icons.add_a_photo_outlined),
            Icon(Icons.arrow_forward),
            Icon(Icons.content_paste),
          ],
        ),
      ),
      AppTip(
        word: 'Copy',
        demo: AppDemo.copy,
        child: FilledButton.icon(
          onPressed: () => _copy(widget.app.handPrompt(widget.repair)),
          icon: const Icon(Icons.copy),
          label: const Text('Copy'),
        ),
      ),
      TextField(
        controller: _answer,
        minLines: 2,
        maxLines: 6,
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.content_paste),
          hintText: 'Answer',
        ),
      ),
      FilledButton.icon(
        onPressed: _use,
        icon: const Icon(Icons.check),
        label: const Text('Use'),
      ),
      if (_problems.isNotEmpty) ...[
        Text('Faults: ${_problems.length}'),
        for (final p in _problems.take(5)) Text('• $p'),
        OutlinedButton.icon(
          onPressed: () => _copy(fixPrompt(_answer.text, _problems)),
          icon: const Icon(Icons.copy),
          label: const Text('Faults'),
        ),
        TextButton(
          onPressed: () => _use(anyway: true),
          child: const Text('Anyway'),
        ),
      ],
    ],
  );
}
