import 'package:material_ui/material_ui.dart';

void main() => runApp(const PlainfixApp());

class PlainfixApp extends StatelessWidget {
  const PlainfixApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'plainfix',
        theme: ThemeData(colorSchemeSeed: Colors.teal),
        home: const Scaffold(body: Center(child: Text('What broke?'))),
      );
}
