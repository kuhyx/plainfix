import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/phone_claude.dart';

import '../core/repair.dart';

/// Says that the phone answered, and which of the two on it.
class ByLabel extends StatelessWidget {
  const ByLabel(this.by, {super.key});

  final PhoneBy by;

  @override
  Widget build(BuildContext context) => AnsweredByLabel(switch (by) {
    PhoneBy.claude => AnsweredBy.phoneClaude,
    PhoneBy.small => AnsweredBy.phoneModel,
  }, languageCode: 'en');
}
