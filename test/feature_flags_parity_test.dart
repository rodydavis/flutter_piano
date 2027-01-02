import 'dart:io';

import 'package:flutter_piano/src/flags/pocketpiano_flag.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PocketPianoFlag stays in 1:1 parity with config/flags.textproto', () {
    final file = File('config/flags.textproto');
    expect(file.existsSync(), isTrue, reason: 'config/flags.textproto missing');
    final content = file.readAsStringSync();

    final blockPattern = RegExp(r'flag\s*\{([\s\S]*?)\n\}');
    final keyPattern = RegExp(r'key:\s*"([^"]+)"');
    final typePattern = RegExp(r'type:\s*([A-Z_]+)');
    final defaultBoolPattern = RegExp(r'default_bool:\s*(true|false)');

    final parsedDefaults = <String, Object>{};
    for (final match in blockPattern.allMatches(content)) {
      final block = match.group(1)!;
      final key = keyPattern.firstMatch(block)?.group(1);
      final type = typePattern.firstMatch(block)?.group(1);
      expect(key, isNotNull, reason: 'Flag block missing key:\n$block');
      expect(type, 'BOOL', reason: 'Unexpected flag type for $key: $type');
      final defaultStr = defaultBoolPattern.firstMatch(block)?.group(1);
      expect(
        defaultStr,
        isNotNull,
        reason: 'BOOL flag $key missing default_bool',
      );
      parsedDefaults[key!] = defaultStr == 'true';
    }

    expect(
      parsedDefaults.keys.toSet(),
      PocketPianoFlag.allKeys.toSet(),
      reason: 'Flag keys in PocketPianoFlag must match config/flags.textproto',
    );
    expect(parsedDefaults, PocketPianoFlag.defaultMap);

    final platformsPattern = RegExp(r'platforms:\s*\[([^\]]*)\]');
    for (final match in blockPattern.allMatches(content)) {
      final block = match.group(1)!;
      final key = keyPattern.firstMatch(block)?.group(1);
      final platformsRaw = platformsPattern.firstMatch(block)?.group(1) ?? '';
      if (platformsRaw.contains('"ios"')) {
        expect(
          platformsRaw,
          contains('"ipados"'),
          reason: 'Flag $key targets "ios" and must also include "ipados"',
        );
      }
    }
  });
}
