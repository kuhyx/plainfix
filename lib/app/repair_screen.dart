import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

import '../core/guide.dart';
import '../core/ops.dart';
import '../core/repair.dart';
import 'buy_view.dart';
import 'controller.dart';
import 'guide_view.dart';
import 'notice.dart';
import 'plain_text.dart';
import 'talk_view.dart';
import 'work_panel.dart';

/// One repair: only the talk at first, and tabs once there is a guide.
class RepairScreen extends StatelessWidget {
  const RepairScreen({required this.app, required this.repairId, super.key});

  final AppController app;
  final String repairId;

  Future<void> _delete(BuildContext context) async {
    final navigator = Navigator.of(context);
    final sure = await confirmDestructive(
      context,
      title: 'Delete this repair?',
      message: 'The guide, the talk and your files are gone for good.',
    );
    if (!sure) return;
    navigator.pop();
    await app.act(DeleteRepair(repairId: repairId, at: app.now().toUtc()));
  }

  Widget? _notice(Repair r) {
    if (app.isOnPhone(r.id)) return WorkPanel(app: app, repairId: r.id);
    final wait = app.waitWords(r.id);
    return switch (r.status) {
      Status.stopped => Notice(
        [
          'Do not fix this at home. ${r.messages.last.text}',
          ?switch (r.messages.last.by) {
            PhoneBy.small =>
              'The small model on the phone said this, not Claude. It may be '
                  'wrong.',
            PhoneBy.claude => 'Claude on the phone said this.',
            null => null,
          },
        ].join(' '),
        bad: true,
      ),
      Status.failed => Notice(
        [
          'Something went wrong: ${r.error}',
          if (wait.isNotEmpty) wait,
        ].join(' '),
        bad: true,
        action: 'Try again',
        onAction: () =>
            app.act(RetryTurn(repairId: r.id, at: app.now().toUtc())),
      ),
      Status.thinking when app.byHand(r.id) =>
        wait.isEmpty ? null : _waiting(r.id, wait),
      // Not "at work" while the PC may not even have the question.
      Status.thinking
          when !app.isSending && (app.trouble.isNotEmpty || wait.isNotEmpty) =>
        _waiting(
          r.id,
          [app.trouble, wait].where((w) => w.isNotEmpty).join(' '),
        ),
      Status.thinking => WorkPanel(app: app, repairId: r.id),
      _ => null,
    };
  }

  Widget _waiting(String id, String words) => Notice(
    words,
    bad: true,
    action: 'Try again',
    onAction: () {
      app.askAgain(id);
      unawaited(app.sync());
    },
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: app,
    builder: (context, _) {
      final repair = app.repair(repairId);
      // Deleted here or on another device.
      if (repair == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyState(
            icon: Icons.delete_outline,
            title: 'This repair is gone',
            message: 'It was deleted.',
          ),
        );
      }
      final guide = repair.guide;
      final talk = TalkView(app: app, repair: repair);
      final screen = Scaffold(
        appBar: AppBar(
          title: Text(repair.title),
          actions: [
            IconButton(
              onPressed: () => _delete(context),
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
            ),
          ],
          bottom: guide == null
              ? null
              : const TabBar(
                  tabs: [
                    Tab(text: 'Guide'),
                    Tab(text: 'Talk'),
                    Tab(text: 'Buy'),
                    Tab(text: 'Words'),
                  ],
                ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              ?_notice(repair),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: kProseMaxWidth),
                    child: guide == null
                        ? talk
                        : TabBarView(
                            children: [
                              _Kept(
                                Builder(
                                  builder: (context) => GuideView(
                                    app: app,
                                    repair: repair,
                                    onNeeds: () =>
                                        DefaultTabController.of(context)
                                            .animateTo(2),
                                  ),
                                ),
                              ),
                              _Kept(talk),
                              BuyView(app: app, repair: repair),
                              WordsView(guide.glossary),
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      return guide == null
          ? screen
          : DefaultTabController(length: 4, child: screen);
    },
  );
}

/// Holds on to a tab's page and half-written text while another tab shows.
class _Kept extends StatefulWidget {
  const _Kept(this.child);

  final Widget child;

  @override
  State<_Kept> createState() => _KeptState();
}

class _KeptState extends State<_Kept> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Every hard word of the guide with its meaning.
class WordsView extends StatelessWidget {
  const WordsView(this.glossary, {super.key});

  final List<GlossaryEntry> glossary;

  @override
  Widget build(BuildContext context) => glossary.isEmpty
      ? const EmptyState(
          icon: Icons.menu_book_outlined,
          title: 'No hard words',
          message: 'This guide has only short, well known words.',
        )
      : ListView(
          children: [
            for (final e in glossary)
              ListTile(
                title: Text(e.word),
                subtitle: PlainText(e.meaning, glossary: glossary),
              ),
          ],
        );
}
