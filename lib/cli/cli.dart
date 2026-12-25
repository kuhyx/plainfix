import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:http/http.dart' as http;

import '../core/host_client.dart';
import '../core/ops.dart';
import '../core/repair.dart';
import '../host/host_main.dart' show dataFolder;
import 'in_words.dart';
import 'pc.dart';

/// All that the app does, for a terminal or a script: it talks to the same
/// host. Returns the exit code. [say] is the answer, [tell] what goes on
/// meanwhile and what went wrong.
Future<int> runCli(
  List<String> arguments, {
  required void Function(String line) say,
  required void Function(String line) tell,
  required Map<String, String> environment,
  Duration pause = const Duration(seconds: 3),
}) async {
  final client = http.Client();
  final cli = _Cli(
    say,
    tell,
    (url) => Pc(_address(url, environment), client, pause: pause),
  );
  try {
    await cli.runner.run(arguments);
    return 0;
  } on UsageException catch (e) {
    tell('$e');
    return 64;
  } on Exception catch (e) {
    tell('$e');
    return 1;
  } finally {
    client.close();
  }
}

HostAddress _address(String url, Map<String, String> environment) {
  final file = File('${dataFolder(environment).path}/code');
  final code =
      environment['PLAINFIX_CODE'] ??
      (file.existsSync() ? file.readAsStringSync() : '');
  return HostAddress.parse(url, code) ??
      (throw Fault(
        'It needs the address of the host and its code. The code is in '
        '${file.path} on the PC of the host; elsewhere put it in '
        'PLAINFIX_CODE.',
      ));
}

typedef _Do = Future<void> Function(ArgResults options, List<String> rest);

class _Verb extends Command<void> {
  _Verb(
    this.name,
    this._takes,
    this.description,
    this._do, {
    this.least = 1,
    this.most = 1,
    void Function(ArgParser)? options,
  }) {
    options?.call(argParser);
  }

  @override
  final String name;
  @override
  final String description;
  final String _takes;
  final _Do _do;

  /// How many words it takes. [most] is null when there is no end.
  final int least;
  final int? most;

  @override
  String get invocation => 'plainfix $name $_takes'.trim();

  @override
  Future<void> run() {
    final rest = argResults!.rest;
    if (rest.length < least || rest.length > (most ?? rest.length)) {
      usageException('It takes: $invocation');
    }
    return _do(argResults!, rest);
  }
}

class _Cli {
  _Cli(this.say, this.tell, this._connect) {
    void wait(ArgParser p) => p.addFlag(
      'wait',
      negatable: false,
      help: "Wait for Claude's answer and print it.",
    );
    void files(ArgParser p) => p.addMultiOption(
      'file',
      splitCommas: false,
      valueHelp: 'path',
      help: 'A photo, video or sound; give it again for more.',
    );
    for (final verb in [
      _Verb('list', '', 'All guides, newest first.', _list, least: 0, most: 0),
      _Verb('show', '<guide>', 'What you need, and all steps.', _show),
      _Verb('talk', '<guide>', 'What you and Claude wrote.', _talk),
      _Verb(
        'new',
        '[text]',
        'Tell Claude about a broken thing.',
        _new,
        least: 0,
        options: (p) {
          p
            ..addOption('name', defaultsTo: '', help: 'What it is.')
            ..addOption('serial', defaultsTo: '', help: 'Its serial number.')
            ..addOption('more', defaultsTo: '', help: 'What else you know.');
          files(p);
          wait(p);
        },
      ),
      _Verb(
        'send',
        '<guide> [text]',
        'Write to Claude about a guide.',
        _send,
        most: 2,
        options: (p) {
          p.addOption('step', help: 'The step it is about, from 1.');
          files(p);
          wait(p);
        },
      ),
      _Verb(
        'wait',
        '<guide>',
        'Show what Claude does until it has answered.',
        (o, rest) async =>
            _await(await _pc.find(rest.first), pictures: o.flag('pictures')),
        options: (p) => p.addFlag(
          'pictures',
          negatable: false,
          help: 'Wait for the pictures too.',
        ),
      ),
      for (final done in [true, false])
        _Verb(
          done ? 'tick' : 'untick',
          '<guide> <step>...',
          'Mark steps as ${done ? '' : 'not '}done.',
          (_, rest) => _tick(rest, done: done),
          least: 2,
          most: null,
        ),
      for (final have in [true, false])
        _Verb(
          have ? 'have' : 'lack',
          '<guide> <thing>...',
          'Note that you ${have ? '' : 'do not '}have things.',
          (_, rest) => _have(rest, have: have),
          least: 2,
          most: null,
        ),
      _Verb('retry', '<guide>', 'Ask Claude again after a fault.', _retry),
      _Verb(
        'redraw',
        '<guide> [step]...',
        'Have steps drawn anew; all of them when you name none.',
        _redraw,
        most: null,
      ),
      _Verb(
        'save',
        '<guide> <folder>',
        'Save the pictures and the files of the talk.',
        _save,
        least: 2,
        most: 2,
      ),
      _Verb(
        'delete',
        '<guide>',
        'Delete a guide and its files for good.',
        _delete,
        options: (p) => p.addFlag(
          'yes',
          negatable: false,
          help: 'Needed, for there is no way back.',
        ),
      ),
    ]) {
      runner.addCommand(verb);
    }
  }

  final void Function(String line) say;
  final void Function(String line) tell;
  final Pc Function(String url) _connect;

  late final runner =
      _Runner(
          'plainfix',
          'Plainfix without a screen. <guide> is its id, the start of it, or '
              'a part of its title. Steps count from 1.',
          say,
        )
        ..argParser.addOption(
          'url',
          defaultsTo: 'http://127.0.0.1:${HostAddress.defaultPort}',
          help: 'Where the host is.',
        )
        ..argParser.addFlag(
          'json',
          negatable: false,
          help: 'Print the guide as JSON.',
          callback: (on) => _json = on,
        );

  bool _json = false;
  late final Pc _pc = _connect(runner.url);

  static DateTime get _now => DateTime.now().toUtc();

  void _print(Repair repair, String Function(Repair) words) =>
      say(_json ? jsonEncode(repair.toJson()) : words(repair));

  Future<void> _act(List<RepairOp> ops) async {
    final after = await _pc.act(ops);
    if (after != null) _print(after, inOneLine);
  }

  Future<void> _await(Repair repair, {bool pictures = false}) async {
    final after = await _pc.wait(repair.id, pictures: pictures, tell: tell);
    _print(
      after,
      (r) => [
        inOneLine(r),
        // A new guide may come with no message; an older one is no answer.
        if (r.messages.lastOrNull case Message(fromUser: false, :final text))
          text
        else if (r.guide != null && r.status == Status.ready)
          'The guide is new. To see it: plainfix show ${r.id}',
      ].join('\n'),
    );
    final why = [
      if (after.status == Status.failed) after.error,
      if (pictures) after.pictureError,
    ].where((e) => e.isNotEmpty);
    if (why.isNotEmpty) throw Fault(why.join('\n'));
  }

  Future<void> _list(ArgResults _, List<String> _) async {
    final repairs = await _pc.all();
    if (_json) {
      say(jsonEncode([for (final r in repairs) r.toJson()]));
    } else {
      repairs.map(inOneLine).forEach(say);
    }
  }

  Future<void> _show(ArgResults _, List<String> rest) async =>
      _print(await _pc.find(rest.first), inWords);

  Future<void> _talk(ArgResults _, List<String> rest) async =>
      _print(await _pc.find(rest.first), talkInWords);

  Future<void> _new(ArgResults options, List<String> rest) async {
    final id = newId(_pc.random);
    final device = Device(
      name: options.option('name')!,
      serial: options.option('serial')!,
      more: options.option('more')!,
    );
    final paths = options.multiOption('file');
    final text = rest.firstOrNull ?? '';
    if ('${device.name}$text'.trim().isEmpty && paths.isEmpty) {
      throw const Fault('Say what is broken, or send a --file.');
    }
    await _talkOn(
      CreateRepair(
        repairId: id,
        at: _now,
        device: device,
        text: text,
        media: await _pc.upload(id, paths),
      ),
      options,
    );
  }

  Future<void> _send(ArgResults options, List<String> rest) async {
    final repair = await _pc.find(rest.first);
    final paths = options.multiOption('file');
    final text = rest.elementAtOrNull(1) ?? '';
    if (text.trim().isEmpty && paths.isEmpty) {
      throw const Fault('Write something, or send a --file.');
    }
    final step = options.option('step');
    await _talkOn(
      SendMessage(
        repairId: repair.id,
        at: _now,
        messageId: newId(_pc.random),
        text: text,
        step: step == null ? null : _steps(repair, [step]).single,
        media: await _pc.upload(repair.id, paths),
      ),
      options,
    );
  }

  Future<void> _talkOn(RepairOp op, ArgResults options) async {
    if (!options.flag('wait')) return _act([op]);
    await _await((await _pc.act([op]))!);
  }

  /// The steps, from 0, that the user typed from 1.
  List<int> _steps(Repair repair, Iterable<String> typed) {
    final count = repair.guide?.steps.length ?? 0;
    return [
      for (final t in typed)
        switch (int.tryParse(t)) {
          final n? when n > 0 && n <= count => n - 1,
          _ => throw Fault('There is no step "$t": the guide has $count.'),
        },
    ];
  }

  Future<void> _tick(List<String> rest, {required bool done}) async {
    final repair = await _pc.find(rest.first);
    await _act([
      for (final i in _steps(repair, rest.skip(1)))
        SetTick(
          repairId: repair.id,
          at: _now,
          step: i,
          stepText: repair.guide!.steps[i].text,
          done: done,
        ),
    ]);
  }

  Future<void> _have(List<String> rest, {required bool have}) async {
    final repair = await _pc.find(rest.first);
    final all = [...?repair.guide?.parts.map((p) => p.what)];
    await _act([
      for (final typed in rest.skip(1))
        SetHave(
          repairId: repair.id,
          at: _now,
          what:
              all
                  .where((w) => w.toLowerCase() == typed.toLowerCase())
                  .firstOrNull ??
              (throw Fault(
                'The guide needs no "$typed". It needs: ${all.join(', ')}.',
              )),
          have: have,
        ),
    ]);
  }

  Future<void> _retry(ArgResults _, List<String> rest) async =>
      _act([RetryTurn(repairId: (await _pc.find(rest.first)).id, at: _now)]);

  Future<void> _redraw(ArgResults _, List<String> rest) async {
    final repair = await _pc.find(rest.first);
    if (repair.isDone) {
      throw const Fault('All steps are done, so nobody draws them anew.');
    }
    final pictures = repair.pictures ?? const {};
    final steps = rest.length == 1
        ? pictures.keys
        : _steps(repair, rest.skip(1));
    await _act([
      RedrawSteps(
        repairId: repair.id,
        at: _now,
        pictures: [for (final i in steps) ?pictures[i]],
      ),
    ]);
  }

  Future<void> _save(ArgResults _, List<String> rest) async {
    final repair = await _pc.find(rest.first);
    final folder = Directory(rest.last)..createSync(recursive: true);
    final files = {
      for (final MapEntry(key: i, value: id)
          in (repair.pictures ?? const {}).entries)
        id: 'step-${'${i + 1}'.padLeft(3, '0')}.png',
      for (final m in repair.messages.expand((m) => m.media)) m.id: m.id,
    };
    for (final MapEntry(key: id, value: name) in files.entries) {
      final bytes = await _pc.client.media(repair.id, id);
      if (bytes == null) throw Fault('The host has lost $id.');
      File('${folder.path}/$name').writeAsBytesSync(bytes);
    }
    say('${files.length} files are in ${folder.path}');
  }

  Future<void> _delete(ArgResults options, List<String> rest) async {
    final repair = await _pc.find(rest.first);
    if (!options.flag('yes')) {
      throw Fault('This deletes "${repair.title}" for good. Add --yes.');
    }
    await _act([DeleteRepair(repairId: repair.id, at: _now)]);
    tell('Deleted: ${repair.title}');
  }
}

class _Runner extends CommandRunner<void> {
  _Runner(super.executableName, super.description, this._say);

  final void Function(String line) _say;

  /// The address that was typed.
  String url = '';

  @override
  void printUsage() => _say(usage);

  @override
  Future<void> runCommand(ArgResults topLevelResults) {
    url = topLevelResults.option('url')!;
    return super.runCommand(topLevelResults);
  }
}
