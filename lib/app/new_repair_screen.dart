import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

import '../core/ops.dart';
import '../core/repair.dart';
import 'composer.dart';
import 'controller.dart';

/// Takes in all the user knows about the broken thing. Pops with the id of
/// the new repair.
class NewRepairScreen extends StatefulWidget {
  const NewRepairScreen({required this.app, super.key});

  final AppController app;

  @override
  State<NewRepairScreen> createState() => _NewRepairScreenState();
}

class _NewRepairScreenState extends State<NewRepairScreen> {
  final _wrong = TextEditingController();
  final _name = TextEditingController();
  final _serial = TextEditingController();
  final _more = TextEditingController();
  List<Media> _media = const [];

  @override
  void dispose() {
    for (final c in [_wrong, _name, _serial, _more]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _start() async {
    final text = _wrong.text.trim();
    if (text.isEmpty && _media.isEmpty) {
      showError(context, 'Say what is wrong, or add a photo or video.');
      return;
    }
    final id = widget.app.newId();
    await widget.app.act(
      CreateRepair(
        repairId: id,
        at: widget.app.now().toUtc(),
        device: Device(
          name: _name.text.trim(),
          serial: _serial.text.trim(),
          more: _more.text.trim(),
        ),
        text: text,
        media: _media,
      ),
    );
    if (mounted) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    Widget field(
      TextEditingController controller,
      String label,
      String hint, {
      int lines = 1,
    }) => TextField(
      controller: controller,
      minLines: lines,
      maxLines: lines == 1 ? 1 : 8,
      textCapitalization: TextCapitalization.sentences,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('What broke?')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kProseMaxWidth),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.md),
              children: [
                field(
                  _wrong,
                  'What is wrong?',
                  'What does it do, or not do? Since when?',
                  lines: 4,
                ),
                const SizedBox(height: AppSpacing.md),
                MediaField(
                  app: widget.app,
                  media: _media,
                  onChanged: (m) => setState(() => _media = m),
                ),
                const SizedBox(height: AppSpacing.lg),
                field(_name, 'What is it?', 'Maker, name, model'),
                const SizedBox(height: AppSpacing.md),
                field(_serial, 'Serial number', 'Look at the back or base'),
                const SizedBox(height: AppSpacing.md),
                field(
                  _more,
                  'What else do you know?',
                  'Your land, your tools, what you tried',
                  lines: 2,
                ),
                const SizedBox(height: AppSpacing.lg),
                FilledButton(onPressed: _start, child: const Text('Start')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
