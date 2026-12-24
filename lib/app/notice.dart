import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

/// A line across the top of a screen, with one thing to do about it.
class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    this.bad = false,
    this.busy = false,
    this.action = '',
    this.onAction,
    super.key,
  });

  final String text;
  final bool bad;

  /// Whether something runs right now.
  final bool busy;
  final String action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.statusColors;
    final ink = bad ? colors.onStatus : null;
    return Material(
      color: bad
          ? colors.danger
          : Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(text, style: TextStyle(color: ink)),
                ),
                if (onAction != null)
                  TextButton(
                    onPressed: onAction,
                    child: Text(action, style: TextStyle(color: ink)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
