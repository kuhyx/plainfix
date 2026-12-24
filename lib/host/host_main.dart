import 'dart:io';
import 'dart:math';

import 'package:args/args.dart';

import '../core/prompt.dart';
import '../rules/plain_rules.dart';
import '../rules/plain_words.dart';
import 'claude_cli.dart';
import 'drawing.dart';
import 'host_server.dart';
import 'media_prep.dart';
import 'repair_host.dart';
import 'repair_store.dart';

const defaultPort = 8790;

/// How hard Claude thinks for a picture. "high" takes half as long again for
/// the same picture, and "low" saves little and places things less well.
const drawEffort = 'medium';

/// Where the host keeps repairs, the pair code and the speech model.
Directory dataFolder(Map<String, String> environment) => Directory(
  '${environment['XDG_DATA_HOME'] ?? '${environment['HOME']}/.local/share'}/plainfix',
);

/// The pair code in [data]; made on the first start, readable by the user only.
String pairCode(Directory data) {
  final file = File('${data.path}/code');
  if (file.existsSync()) return file.readAsStringSync().trim();
  data.createSync(recursive: true);
  const letters = 'abcdefghjkmnpqrstuvwxyz23456789';
  final random = Random.secure();
  final code = [
    for (var g = 0; g < 4; g++)
      [for (var i = 0; i < 4; i++) letters[random.nextInt(letters.length)]]
          .join(),
  ].join('-');
  file.createSync();
  Process.runSync('chmod', ['600', file.path]);
  file.writeAsStringSync(code);
  return code;
}

/// Whether a phone could reach this PC over the net [name]: the nets that
/// containers and virtual machines use end at this PC.
bool phoneCanReach(String name) =>
    !RegExp('^(docker|br-|veth|virbr|podman)').hasMatch(name);

/// Lets nobody new in, and gives a call that still sends a file [patience] to
/// end. Claude's runs go on by themselves; the next host finds them.
Future<void> closeHost(
  HttpServer server, {
  Duration patience = const Duration(seconds: 90),
}) async {
  await server.close();
  final waited = Stopwatch()..start();
  while (server.connectionsInfo().active > 0 && waited.elapsed < patience) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
}

/// Starts the host; null when [arguments] only ask for help or are wrong.
Future<HttpServer?> runHost(
  List<String> arguments, {
  required void Function(String line) say,
  Map<String, String>? environment,
  AskClaude? ask,
}) async {
  final env = environment ?? Platform.environment;
  final parser = ArgParser()
    ..addOption('port', defaultsTo: '$defaultPort')
    ..addFlag(
      'lan',
      negatable: false,
      help: 'Let your phone in, not only this PC.',
    )
    ..addOption(
      'model',
      defaultsTo: ClaudeCli.defaultModel,
      help: 'The Claude model.',
    )
    ..addOption(
      'effort',
      defaultsTo: ClaudeCli.defaultEffort,
      help: 'low, medium, high, xhigh, max.',
    )
    ..addOption('data', defaultsTo: dataFolder(env).path)
    ..addFlag('help', negatable: false);
  final ArgResults options;
  try {
    options = parser.parse(arguments);
  } on FormatException catch (e) {
    say('${e.message}\n${parser.usage}');
    return null;
  }
  final port = int.tryParse(options.option('port')!);
  if (options.flag('help') || port == null) {
    say(parser.usage);
    return null;
  }
  final data = Directory(options.option('data')!);
  final code = pairCode(data);
  AskClaude claude(String system, String effort, {required bool web}) =>
      ask ??
      ClaudeCli(
        systemPrompt: system,
        model: options.option('model')!,
        effort: effort,
        web: web,
        environment: env,
      ).ask;
  final host = RepairHost(
    store: RepairStore(Directory('${data.path}/repairs')),
    ask: claude(systemPrompt, options.option('effort')!, web: true),
    draw: claude(drawSystemPrompt, drawEffort, web: false),
    prep: MediaPrep(speechModel: File('${data.path}/speech-model.bin')),
    rules: PlainRules(plainWords),
  )..resume();
  final lan = options.flag('lan');
  final server = await HostServer(
    host,
    code: code,
  ).listen(lan ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4, port);
  say('plainfix host is up. In the app, type one address and the code.');
  say('  http://127.0.0.1:${server.port}');
  if (lan) {
    final nets = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final open = nets.where((n) => phoneCanReach(n.name));
    for (final a in open.expand((n) => n.addresses)) {
      say('  http://${a.address}:${server.port}');
    }
  }
  say('  code: $code');
  return server;
}
