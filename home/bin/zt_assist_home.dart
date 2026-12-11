import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qr/qr.dart';
import 'package:zt_assist_home/runner.dart';
import 'package:zt_assist_home/server.dart';
import 'package:zt_home_link/zt_home_link.dart';

const _help =
    '''
ZT Assist Home: lets ZT Assist on your phone use a model on this computer.

  zt-assist-home            start, and show the pairing code the first time
  zt-assist-home pair       show the pairing code again
  zt-assist-home new-key    throw the secret away: every phone must pair again

Options:
  --port <number>      the port to listen on (default $homeDefaultPort)
  --runner <kind>      ollama (default) or openai (llama.cpp server, LM Studio)
  --runner-url <url>   where the runner listens (default http://127.0.0.1:11434
                       for ollama, http://127.0.0.1:8080 for openai)
  --address <ip>       an extra address to put in the pairing code
                       (a Tailscale or WireGuard address)
  --config <file>      where the secret is kept
''';

String _configPath() {
  final env = Platform.environment;
  final base = Platform.isWindows
      ? (env['APPDATA'] ?? env['USERPROFILE'] ?? '.')
      : (env['XDG_CONFIG_HOME'] ?? '${env['HOME'] ?? '.'}/.config');
  return '$base${Platform.pathSeparator}zt-assist-home${Platform.pathSeparator}config.json';
}

/// The secret, made on first use and kept in a file only this user reads.
Future<Uint8List> _key(File file, {bool fresh = false}) async {
  if (!fresh && file.existsSync()) {
    try {
      final json =
          jsonDecode(await file.readAsString()) as Map<String, Object?>;
      final key = base64Url.decode(json['key'] as String);
      if (key.length == 32) return Uint8List.fromList(key);
    } on Object {
      stderr.writeln('The saved secret could not be read; making a new one.');
    }
  }
  final key = HomePairing.newKey();
  await file.parent.create(recursive: true);
  await file.writeAsString(jsonEncode({'key': base64Url.encode(key)}));
  if (!Platform.isWindows) {
    await Process.run('chmod', ['600', file.path]);
  }
  return key;
}

/// This computer's addresses on home networks and VPNs.
Future<List<String>> _addresses(List<String> extra) async {
  final found = <String>[...extra];
  for (final interface in await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  )) {
    for (final address in interface.addresses) {
      if (!address.isLoopback && !address.isLinkLocal) {
        if (!found.contains(address.address)) found.add(address.address);
      }
    }
  }
  return found;
}

/// The code as a QR picture made of half blocks, two rows per line.
String qrText(String data) {
  final code = QrCode.fromData(
    data: data,
    errorCorrectLevel: QrErrorCorrectLevel.L,
  );
  final image = QrImage(code);
  final size = image.moduleCount;
  bool dark(int x, int y) =>
      x >= 0 && y >= 0 && x < size && y < size && image.isDark(y, x);
  final out = StringBuffer();
  // Dark on light, with a quiet border, so it scans from any terminal
  // theme: the blocks drawn are the light squares.
  for (var y = -2; y < size + 2; y += 2) {
    for (var x = -2; x < size + 2; x++) {
      final top = !dark(x, y), bottom = !dark(x, y + 1);
      out.write(
        top && bottom
            ? '█'
            : top
            ? '▀'
            : bottom
            ? '▄'
            : ' ',
      );
    }
    out.writeln();
  }
  return out.toString();
}

Future<void> main(List<String> arguments) async {
  String? option(String name) {
    final at = arguments.indexOf(name);
    return at >= 0 && at + 1 < arguments.length ? arguments[at + 1] : null;
  }

  if (arguments.contains('--help') || arguments.contains('-h')) {
    stdout.write(_help);
    return;
  }
  final command = arguments.isNotEmpty && !arguments.first.startsWith('-')
      ? arguments.first
      : 'run';
  final port = int.tryParse(option('--port') ?? '') ?? homeDefaultPort;
  final config = File(option('--config') ?? _configPath());
  final firstRun = !config.existsSync();
  final key = await _key(config, fresh: command == 'new-key');
  final name = Platform.localHostname;
  final addresses = await _addresses([
    for (var i = 0; i < arguments.length - 1; i++)
      if (arguments[i] == '--address') arguments[i + 1],
  ]);

  void showPairing() {
    if (addresses.isEmpty) {
      stdout.writeln(
        'This computer has no network address yet. Connect it to your '
        'network and run "zt-assist-home pair".',
      );
      return;
    }
    final code = HomePairing(
      name: name,
      addresses: addresses,
      port: port,
      key: key,
    ).encode();
    stdout
      ..writeln('On the phone: ZT Assist > Settings > Home model > Pair,')
      ..writeln('then scan this code (or paste the line under it).')
      ..writeln()
      ..writeln(qrText(code))
      ..writeln(code)
      ..writeln()
      ..writeln(
        'Anyone who sees this code can use this computer\'s model. '
        'Clear the window after pairing.',
      )
      ..writeln();
  }

  if (command == 'pair' || command == 'new-key') {
    showPairing();
    return;
  }
  if (command != 'run') {
    stdout.write(_help);
    exitCode = 64;
    return;
  }

  final kind = option('--runner') ?? 'ollama';
  final url = option('--runner-url');
  final Runner runner = kind == 'openai'
      ? OpenAiRunner(base: Uri.parse(url ?? 'http://127.0.0.1:8080'))
      : OllamaRunner(base: url == null ? null : Uri.parse(url));

  stdout.writeln('ZT Assist Home on $name');
  try {
    final models = await runner.models();
    stdout.writeln('${await runner.describe()}, ${models.length} models:');
    for (final model in models) {
      final size = model.bytes == 0
          ? ''
          : ' (${(model.bytes / 1e9).toStringAsFixed(1)} GB)';
      stdout.writeln('  ${model.name}$size');
    }
    if (models.isEmpty) {
      stdout.writeln('  none yet. Get one with: ollama pull gemma4:e4b');
    }
  } on RunnerError {
    stdout.writeln(
      'The model runner does not answer. Start Ollama (or pass --runner '
      'and --runner-url); ZT Assist Home keeps trying on every request.',
    );
  }

  final server = HomeServer(
    seal: await HomeSeal.of(key),
    runner: runner,
    name: name,
    log: (line) {
      final now = DateTime.now();
      final time =
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
      stdout.writeln('$time  $line');
    },
  );
  try {
    await server.start(port: port);
  } on SocketException catch (error) {
    stderr.writeln('Port $port cannot be used: ${error.message}');
    exitCode = 1;
    return;
  }
  stdout
    ..writeln('Listening on port $port (${addresses.join(', ')}).')
    ..writeln(
      'Only paired phones are answered. Windows may ask to allow it '
      'through the firewall: allow private networks.',
    )
    ..writeln();
  if (firstRun) showPairing();
  stdout.writeln('Leave this window open. Ctrl+C stops it.');
  ProcessSignal.sigint.watch().listen((_) async {
    await server.stop();
    exit(0);
  });
}
