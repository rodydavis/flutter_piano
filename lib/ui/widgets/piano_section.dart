import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../src/services/settings.dart';
import 'piano_key.dart';

class PianoSection extends HookWidget {
  const PianoSection({
    super.key,
    required this.index,
    required this.onPlay,
    this.onStop,
    required this.settings,
    this.activeMidis,
    this.registry,
  });

  final int index;
  final ValueChanged<int> onPlay;
  final ValueChanged<int>? onStop;
  final SettingsService settings;
  final ValueListenable<Set<int>>? activeMidis;
  final PianoKeyRegistry? registry;

  @override
  Widget build(BuildContext context) {
    final keyWidth =
        useListenableSelector(settings.keyWidth, () => settings.keyWidth.value);
    final int i = index * 12;
    return SafeArea(
      child: Stack(
        children: <Widget>[
          Row(mainAxisSize: MainAxisSize.min, children: [
            _buildKey(24 + i, false),
            _buildKey(26 + i, false),
            _buildKey(28 + i, false),
            _buildKey(29 + i, false),
            _buildKey(31 + i, false),
            _buildKey(33 + i, false),
            _buildKey(35 + i, false),
          ]),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: 100,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(width: keyWidth * .5),
                _buildKey(25 + i, true),
                _buildKey(27 + i, true),
                SizedBox(width: keyWidth),
                _buildKey(30 + i, true),
                _buildKey(32 + i, true),
                _buildKey(34 + i, true),
                SizedBox(width: keyWidth * .5),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKey(int midi, bool accidental) {
    return PianoKey(
      settings: settings,
      midi: midi,
      accidental: accidental,
      activeMidis: activeMidis,
      registry: registry,
      onPlay: () => onPlay(midi),
      onStop: onStop != null ? () => onStop!(midi) : null,
    );
  }
}
