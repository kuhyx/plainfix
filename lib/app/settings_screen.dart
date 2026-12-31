import 'package:design_system/design_system.dart';
import 'package:kuhy_credit/kuhy_credit.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import '../core/host_client.dart';

/// Links this app to the PC that runs Claude.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({required this.app, super.key});

  final AppController app;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final _address = TextEditingController(
    text: widget.app.host?.url.toString(),
  );
  late final _code = TextEditingController(text: widget.app.host?.code);
  bool _busy = false;

  @override
  void dispose() {
    _address.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    final host = HostAddress.parse(_address.text, _code.text);
    if (host == null) {
      showError(context, 'Incomplete');
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.app.connect(host);
      if (mounted) showToast(context, 'Linked');
    } on Exception catch (e) {
      if (mounted) showError(context, '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _unlink() async {
    await widget.app.disconnect();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => AppPage(
    name: 'PC',
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: kProseMaxWidth),
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.md) + AppPage.room,
          children: [
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.terminal),
              title: SelectableText('plainfix_host'),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextField(
              controller: _address,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Address',
                hintText: '192.168.1.5',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: _code,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: 'Code'),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _busy ? null : _connect,
              child: const Text('Link'),
            ),
            if (widget.app.host != null)
              TextButton(onPressed: _unlink, child: const Text('Unlink')),
            const SizedBox(height: AppSpacing.lg),
            const Center(child: KuhyCredit()),
          ],
        ),
      ),
    ),
  );
}
