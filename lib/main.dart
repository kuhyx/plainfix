import 'package:material_ui/material_ui.dart';
import 'package:phone_claude/phone_claude.dart';

import 'app/app.dart';
import 'app/controller.dart';
import 'app/open_store.dart';
import 'app/stay_awake.dart';
import 'rules/plain_rules.dart';
import 'rules/plain_words.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final app = AppController(
    store: await openStore(),
    rules: PlainRules(plainWords),
    stayAwake: stayAwake,
    phone: PhoneClaude.instance,
  );
  await app.load();
  runApp(PlainfixApp(app: app));
}
