import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

import '../core/work.dart';
import 'controller.dart';

/// Seconds as a clock shows them: 75 is "1:15".
String clock(int seconds) =>
    '${seconds ~/ 60}:${'${seconds % 60}'.padLeft(2, '0')}';

IconData _icon(StepKind kind) => switch (kind) {
  StepKind.stage => Icons.settings_outlined,
  StepKind.think => Icons.psychology_outlined,
  StepKind.look => Icons.image_outlined,
  StepKind.search => Icons.search,
  StepKind.read => Icons.public,
  StepKind.say => Icons.chat_bubble_outline,
  StepKind.write => Icons.edit_outlined,
};

/// Where Claude's turn on a repair stands right now, and under it, live, all
/// it did and thought to get there.
class WorkPanel extends StatefulWidget {
  const WorkPanel({required this.app, required this.repairId, super.key});

  final AppController app;
  final String repairId;

  @override
  State<WorkPanel> createState() => _WorkPanelState();
}

class _WorkPanelState extends State<WorkPanel> {
  final _scroll = ScrollController();
  Timer? _timer;
  bool _open = true;

  @override
  void initState() {
    super.initState();
    unawaited(_watch());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _watch() async {
    await widget.app.watch(widget.repairId);
    if (mounted) _timer = Timer(const Duration(seconds: 1), _watch);
  }

  /// Keeps the newest line in view, but not for a user who scrolled up to read.
  void _follow() {
    if (_scroll.hasClients && _scroll.position.extentAfter > AppSpacing.lg) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final work = widget.app.work(widget.repairId);
    final steps = work?.steps ?? const <WorkStep>[];
    final media = MediaQuery.of(context);
    final text = Theme.of(context).textTheme;
    if (_open) _follow();
    return AppPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.app.stage(widget.repairId),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall,
                      ),
                      if (work != null)
                        Text(
                          [
                            if (work.by.isNotEmpty) work.by,
                            clock(work.seconds),
                          ].join(' · '),
                          style: text.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (steps.isNotEmpty)
                  IconButton(
                    onPressed: () => setState(() => _open = !_open),
                    tooltip: _open ? 'Less' : 'More',
                    icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
                  ),
              ],
            ),
          ),
          if (widget.app.isOnPhone(widget.repairId))
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                0,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Row(
                spacing: AppSpacing.sm,
                children: [
                  const Icon(Icons.videocam_off_outlined),
                  const Icon(Icons.draw_outlined),
                  Text('PC', style: text.bodySmall),
                ],
              ),
            ),
          if (_open && steps.isNotEmpty)
            ConstrainedBox(
              constraints: BoxConstraints(
                // Of what the keyboard leaves free.
                maxHeight: (media.size.height - media.viewInsets.bottom) * 0.35,
              ),
              child: Scrollbar(
                controller: _scroll,
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    0,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  child: Column(
                    spacing: AppSpacing.sm,
                    children: [for (final s in steps) _Step(s)],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.step);

  final WorkStep step;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quiet = theme.textTheme.bodySmall;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.sm,
      children: [
        Icon(_icon(step.kind), size: 20, color: quiet?.color),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(step.line, style: theme.textTheme.labelLarge),
              if (step.text.isNotEmpty)
                Text(step.text, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
        Text(clock(step.at), style: quiet),
      ],
    );
  }
}
