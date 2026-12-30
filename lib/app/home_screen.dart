import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';

import '../core/repair.dart';
import '../site_app.dart';
import 'controller.dart';
import 'new_repair_screen.dart';
import 'notice.dart';
import 'repair_screen.dart';
import 'sample.dart';
import 'settings_screen.dart';

/// Where a repair stands, in one line; [stage] is how far Claude's turn is.
String statusLine(Repair r, {required bool byHand, required String stage}) =>
    switch (r.status) {
      Status.thinking when byHand => 'Copy',
      Status.thinking => stage,
      Status.asking => 'Question',
      Status.ready when r.isDone => 'Done',
      Status.ready => '${r.ticks.length}/${r.guide!.steps.length}',
      Status.stopped => 'Unsafe',
      Status.failed => 'Failed',
    };

IconData _statusIcon(Repair r) => switch (r.status) {
  Status.thinking => Icons.hourglass_top,
  Status.asking => Icons.help_outline,
  Status.ready => r.isDone ? Icons.check_circle_outline : Icons.build_outlined,
  Status.stopped => Icons.block,
  Status.failed => Icons.error_outline,
};

/// All repairs, newest first.
class HomeScreen extends StatelessWidget {
  const HomeScreen({required this.app, this.canLink = !siteApp, super.key});

  final AppController app;

  /// Whether this build can reach a PC at all.
  final bool canLink;

  void _open(NavigatorState navigator, String id) => navigator.push(
    MaterialPageRoute<void>(
      builder: (_) => RepairScreen(app: app, repairId: id),
    ),
  );

  Future<void> _new(BuildContext context) async {
    final navigator = Navigator.of(context);
    final id = await navigator.push(
      MaterialPageRoute<String>(builder: (_) => NewRepairScreen(app: app)),
    );
    if (id != null) _open(navigator, id);
  }

  Future<void> _sample(BuildContext context) async {
    final navigator = Navigator.of(context);
    final sample = sampleRepair(app.newId(), app.now().toUtc());
    await app.addLocal(sample);
    _open(navigator, sample.id);
  }

  void _settings(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => SettingsScreen(app: app)));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final repairs = app.repairs;
      return Scaffold(
        appBar: AppBar(
          title: const Text('Plainfix'),
          actions: [
            if (canLink)
              IconButton(
                onPressed: () => _settings(context),
                tooltip: 'PC',
                icon: const Icon(Icons.computer),
              ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: KuhyCredit(size: 36, below: true),
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _new(context),
          icon: const Icon(Icons.add),
          label: const Text('Repair'),
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (app.trouble.isNotEmpty)
                Notice(
                  app.trouble,
                  bad: true,
                  action: 'Retry',
                  onAction: app.sync,
                )
              else if (canLink && app.host == null)
                Notice(
                  'Unlinked',
                  action: 'Link',
                  onAction: () => _settings(context),
                ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: kProseMaxWidth),
                    child: repairs.isEmpty
                        ? _Empty(onSample: () => _sample(context))
                        : ListView(
                            // Room for the button that floats on top.
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.xxl * 2,
                            ),
                            children: [
                              for (final r in repairs)
                                ListTile(
                                  leading: Icon(_statusIcon(r)),
                                  title: Text(
                                    r.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    statusLine(
                                      r,
                                      byHand: app.byHand(r.id),
                                      stage: app.stage(r.id),
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: () =>
                                      _open(Navigator.of(context), r.id),
                                ),
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onSample});

  final VoidCallback onSample;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      children: [
        const EmptyState(
          icon: Icons.build_outlined,
          title: 'Broken?',
          message: '',
        ),
        TextButton(onPressed: onSample, child: const Text('Sample')),
      ],
    ),
  );
}
