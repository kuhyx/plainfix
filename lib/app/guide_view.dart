import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/guide.dart';
import '../core/ops.dart';
import '../core/repair.dart';
import 'composer.dart';
import 'by_label.dart';
import 'controller.dart';
import 'plain_text.dart';
import 'step_picture.dart';

/// The guide, one page at a time: first what is wrong, then each step.
class GuideView extends StatefulWidget {
  const GuideView({
    required this.app,
    required this.repair,
    required this.onNeeds,
    this.heading,
    super.key,
  });

  final AppController app;
  final Repair repair;

  /// The repair's name, over the first page.
  final Widget? heading;

  /// Opens the list of all the user needs.
  final VoidCallback onNeeds;

  @override
  State<GuideView> createState() => _GuideViewState();
}

class _GuideViewState extends State<GuideView> {
  /// -1 is the first page; the step count is the last one.
  late int _page = widget.repair.ticks.isEmpty
      ? -1
      : widget.repair.isDone
      ? _guide.steps.length
      : widget.repair.currentStep;

  Guide get _guide => widget.repair.guide!;

  void _go(int page) => setState(() => _page = page);

  Future<void> _tick(int step, {required bool done}) async {
    await widget.app.act(
      SetTick(
        repairId: widget.repair.id,
        at: widget.app.now().toUtc(),
        step: step,
        stepText: _guide.steps[step].text,
        done: done,
      ),
    );
    if (done && mounted) _go(step + 1);
  }

  @override
  Widget build(BuildContext context) {
    // A new guide can be shorter than the old one.
    final page = widget.app.mustReadDangers(widget.repair)
        ? -1
        : _page.clamp(-1, _guide.steps.length);
    return ListView(
      key: ValueKey(page),
      padding: const EdgeInsets.all(AppSpacing.md) + AppPage.room,
      children: page < 0
          ? [?widget.heading, ..._intro(context)]
          : page == _guide.steps.length
          ? _end(context)
          : _step(context, page),
    );
  }

  Future<void> _allSteps() async {
    final step = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          for (final (i, s) in _guide.steps.indexed)
            ListTile(
              leading: Icon(
                widget.repair.ticks.contains(i)
                    ? Icons.check_circle
                    : Icons.circle_outlined,
              ),
              title: Text('${i + 1}. ${s.text}'),
              onTap: () => Navigator.of(context).pop(i),
            ),
        ],
      ),
    );
    if (step != null && mounted) _go(step);
  }

  static const _gap = SizedBox(height: AppSpacing.md);

  PlainText _plain(String text, [TextStyle? style]) =>
      PlainText(text, glossary: _guide.glossary, style: style);

  List<Widget> _intro(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final app = widget.app;
    final mustRead = app.mustReadDangers(widget.repair);
    return [
      Text('Cause', style: text.titleMedium),
      _plain(_guide.cause),
      Row(
        spacing: AppSpacing.xs,
        children: [
          Icon(switch (_guide.sureness) {
            Sureness.sure => Icons.verified_outlined,
            Sureness.likely => Icons.thumb_up_outlined,
            Sureness.guess => Icons.help_outline,
          }),
          Text(_guide.sureness.line),
        ],
      ),
      if (widget.repair.guideBy case final by?) ByLabel(by),
      if (_guide.brokenRules.isNotEmpty)
        const Row(
          spacing: AppSpacing.xs,
          children: [Icon(Icons.menu_book_outlined), Text('Jargon')],
        ),
      _gap,
      for (final d in _guide.dangers) WarningBox(dangerWarnings[d]!),
      if (!mustRead && widget.repair.missing.isNotEmpty) ...[
        Text('Needed', style: text.titleMedium),
        for (final p in widget.repair.missing) _plain(p.what),
        OutlinedButton.icon(
          onPressed: widget.onNeeds,
          icon: const Icon(Icons.shopping_basket_outlined),
          label: const Text('Parts'),
        ),
        _gap,
      ],
      if (mustRead)
        FilledButton(
          onPressed: () => app.dangersRead(widget.repair),
          child: const Text('Understood'),
        )
      else
        FilledButton(
          onPressed: () => _go(widget.repair.currentStep),
          child: Text('Step ${widget.repair.currentStep + 1}'),
        ),
      if (_guide.sources.isNotEmpty) ...[
        _gap,
        Text('Sources', style: text.titleMedium),
        for (final s in _guide.sources)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.title),
            subtitle: Text(s.link?.host ?? s.url),
            onTap: s.link == null
                ? null
                : () =>
                      launchUrl(s.link!, mode: LaunchMode.externalApplication),
          ),
      ],
    ];
  }

  List<Widget> _step(BuildContext context, int i) {
    final theme = Theme.of(context).textTheme;
    final step = _guide.steps[i];
    final count = _guide.steps.length;
    final ticked = widget.repair.ticks.contains(i);
    final check = widget.repair.messages
        .where((m) => !m.fromUser && m.step == i)
        .lastOrNull;
    return [
      Text('Step ${i + 1}/$count', style: theme.labelMedium),
      LinearProgressIndicator(value: widget.repair.ticks.length / count),
      _gap,
      StepPicture(app: widget.app, repair: widget.repair, step: i),
      if (step.warning.isNotEmpty) WarningBox(step.warning),
      _plain(step.text, theme.titleLarge),
      _gap,
      Row(
        spacing: AppSpacing.xs,
        children: [
          const Icon(Icons.visibility_outlined),
          Text('Expected:', style: theme.labelMedium),
        ],
      ),
      _plain(step.done),
      _gap,
      FilledButton.icon(
        onPressed: () => _tick(i, done: !ticked),
        icon: Icon(ticked ? Icons.undo : Icons.check),
        label: Text(ticked ? 'Undo' : 'Done'),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(onPressed: () => _go(i - 1), child: const Text('Back')),
          TextButton(onPressed: _allSteps, child: const Text('Steps')),
          TextButton(onPressed: () => _go(i + 1), child: const Text('Next')),
        ],
      ),
      if (check != null) Text('Claude: ${check.text}'),
      ExpansionTile(
        title: const Text('Ask'),
        childrenPadding: const EdgeInsets.all(AppSpacing.sm),
        children: [
          Composer(
            app: widget.app,
            hint: 'Message',
            onSend: (text, media) => widget.app.act(
              SendMessage(
                repairId: widget.repair.id,
                at: widget.app.now().toUtc(),
                messageId: widget.app.newId(),
                text: text,
                media: media,
                step: i,
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _end(BuildContext context) {
    final left = _guide.steps.length - widget.repair.ticks.length;
    return [
      Text(
        left == 0 ? '✓ Done' : 'Left: $left',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      _gap,
      TextButton(
        onPressed: () => _go(widget.repair.currentStep),
        child: const Text('Back'),
      ),
    ];
  }
}

class WarningBox extends StatelessWidget {
  const WarningBox(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xs),
    child: AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(
          Icons.warning_amber,
          color: context.statusColors.warning,
        ),
        title: Text(text),
      ),
    ),
  );
}
