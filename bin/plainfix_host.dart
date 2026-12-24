import 'dart:io';

import 'package:plainfix/host/host_main.dart';

Future<void> main(List<String> arguments) async {
  final server = await runHost(arguments, say: stdout.writeln);
  if (server == null) {
    exitCode = 64;
    return;
  }
  await ProcessSignal.sigterm.watch().first;
  await closeHost(server);
  exit(0);
}
