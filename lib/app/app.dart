import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'home_screen.dart';

/// Bundled, so the web build asks no other site for letters.
const _font = 'Roboto';

ThemeData _withFont(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(fontFamily: _font),
  primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: _font),
);

class PlainfixApp extends StatelessWidget {
  const PlainfixApp({required this.app, super.key});

  final AppController app;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Plainfix',
    theme: _withFont(buildLightTheme()),
    darkTheme: _withFont(buildDarkTheme()),
    home: HomeScreen(app: app),
  );
}
