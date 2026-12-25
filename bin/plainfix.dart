import 'dart:io';

import 'package:plainfix/cli/cli.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runCli(
    arguments,
    say: stdout.writeln,
    tell: stderr.writeln,
    environment: Platform.environment,
  );
}
