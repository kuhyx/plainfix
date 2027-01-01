import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// A line across the top of a screen, with one thing to do about it.
class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    this.bad = false,
    this.action = '',
    this.onAction,
    super.key,
  });

  final String text;
  final bool bad;

  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => AppCard(
    padding: EdgeInsets.zero,
    child: ListTile(
      leading: Icon(
        bad ? Icons.error_outline : Icons.info_outline,
        color: bad ? context.statusColors.danger : null,
      ),
      title: Text(text),
      trailing: onAction == null
          ? null
          : TextButton(onPressed: onAction, child: Text(action)),
    ),
  );
}
