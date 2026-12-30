import 'dart:async';
import 'dart:io';

import 'package:flutter_piano/src/server/server_handler.dart';
import 'package:flutter_piano/src/version.dart';
import 'package:logging/logging.dart';
import 'package:observability_core/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;

final Logger _serverLog = Logger('pocketpiano.server');

Future<void> main(List<String> args) async {
  final exporter = OtlpServerExporter.fromEnvironment(
    serviceName: 'pocketpiano-web-server',
    serviceVersion: packageVersion,
  );
  initServerLogging(exporter: exporter);

  final handler = createPocketPianoHandler(exporter: exporter);

  // Use PORT from environment or default to 8080.
  final port = int.tryParse(Platform.environment['PORT'] ?? '8080') ?? 8080;
  final ip = InternetAddress.anyIPv4;

  final server = await io.serve(handler, ip, port);
  _serverLog.info('Server listening on port ${server.port}');

  // Flush any buffered OTLP records on graceful termination.
  final signals = <ProcessSignal>[ProcessSignal.sigint];
  if (!Platform.isWindows) {
    signals.add(ProcessSignal.sigterm);
  }
  final subscriptions = <StreamSubscription<ProcessSignal>>[];
  var shuttingDown = false;
  for (final sig in signals) {
    subscriptions.add(
      sig.watch().listen((_) async {
        if (shuttingDown) return;
        shuttingDown = true;
        _serverLog.info('Shutting down server');
        for (final sub in subscriptions) {
          await sub.cancel();
        }
        await exporter.shutdown();
        await disposeServerLogging();
        await server.close();
        exit(0);
      }),
    );
  }
}
