import 'dart:convert';
import 'dart:io';

import 'package:flutter_piano/src/server/server_handler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:observability_core/shelf.dart';
import 'package:shelf/shelf.dart';

void main() {
  late Directory tempWebDir;

  setUp(() {
    tempWebDir = Directory.systemTemp.createTempSync('pocketpiano_web_test_');
    File('${tempWebDir.path}/index.html').writeAsStringSync('<html></html>');
  });

  tearDown(() async {
    await disposeServerLogging();
    if (tempWebDir.existsSync()) {
      tempWebDir.deleteSync(recursive: true);
    }
  });

  test('OtlpServerExporter.fromEnvironment is a safe no-op when unset', () async {
    final exporter = OtlpServerExporter.fromEnvironment(
      serviceName: 'pocketpiano-web-server',
      environment: const {},
      flushInterval: Duration.zero,
    );
    expect(exporter.isEnabled, isFalse);
    exporter.recordLog('ERROR', 'test message');
    expect(exporter.queuedRecords, 0);
    await exporter.shutdown();
  });

  test(
    'middleware preserves COEP/COOP headers and adds correlation headers',
    () async {
      final exporter = OtlpServerExporter.fromEnvironment(
        serviceName: 'pocketpiano-web-server',
        environment: const {},
        flushInterval: Duration.zero,
      );
      final logs = <String>[];
      initServerLogging(
        exporter: exporter,
        sink: (line, {required isError}) => logs.add(line),
      );

      final handler = createPocketPianoHandler(
        exporter: exporter,
        webBuildPath: tempWebDir.path,
      );
      final response = await handler(
        Request('GET', Uri.parse('http://localhost:8080/health?token=secret123')),
      );

      expect(response.statusCode, 200);
      expect(await response.readAsString(), 'OK');
      expect(response.headers['cross-origin-embedder-policy'], 'require-corp');
      expect(response.headers['cross-origin-opener-policy'], 'same-origin');
      expect(response.headers['x-request-id'], isNotEmpty);
      expect(response.headers['traceparent'], isNotEmpty);

      expect(logs, isNotEmpty);
      final decoded = jsonDecode(logs.last) as Map<String, dynamic>;
      expect(decoded['level'], 'INFO');
      expect(decoded['logger'], 'observability.shelf.http');
      expect(decoded['message'], isNot(contains('secret123')));
      expect(decoded['traceId'], isNotEmpty);
      expect(decoded['requestId'], response.headers['x-request-id']);

      await exporter.shutdown();
    },
  );

  test(
    'error responses return redacted 500 JSON and still preserve COEP/COOP',
    () async {
      final exporter = OtlpServerExporter.fromEnvironment(
        serviceName: 'pocketpiano-web-server',
        environment: const {},
        flushInterval: Duration.zero,
      );
      final logs = <String>[];
      initServerLogging(
        exporter: exporter,
        sink: (line, {required isError}) => logs.add(line),
      );

      final handler = createPocketPianoHandler(
        exporter: exporter,
        webBuildPath: tempWebDir.path,
        routerOverride: (_) =>
            throw StateError('boom secret=topsecret Bearer sk_test_123456'),
      );
      final response = await handler(
        Request('GET', Uri.parse('http://localhost:8080/boom')),
      );

      expect(response.statusCode, 500);
      expect(response.headers['cross-origin-embedder-policy'], 'require-corp');
      expect(response.headers['cross-origin-opener-policy'], 'same-origin');
      expect(response.headers['content-type'], 'application/json');

      final body =
          jsonDecode(await response.readAsString()) as Map<String, dynamic>;
      expect(body['error'], 'Internal server error');
      expect(body['requestId'], response.headers['x-request-id']);

      expect(logs.any((l) => l.contains('topsecret')), isFalse);
      expect(logs.any((l) => l.contains('sk_test_123456')), isFalse);
      await exporter.shutdown();
    },
  );
}
