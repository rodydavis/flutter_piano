import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../src/models/settings_models.dart';
import '../../src/services/settings.dart';

/// Tracks mounted [PianoKey] render contexts inside a [PianoView] so pointer
/// hit-testing bypasses [Scrollable]'s internal [IgnorePointer] and supports
/// instant multi-touch polyphony and glissando across white and black keys.
class PianoKeyRegistry {
  final Map<int, ({BuildContext context, bool accidental})> _entries = {};

  void register(int midi, bool accidental, BuildContext context) {
    _entries[midi] = (context: context, accidental: accidental);
  }

  void unregister(int midi, BuildContext context) {
    final existing = _entries[midi];
    if (existing != null && identical(existing.context, context)) {
      _entries.remove(midi);
    }
  }

  /// Returns the MIDI note at [globalPosition], checking black (accidental)
  /// keys before white keys to match the painted stack order.
  int? hitTest(Offset globalPosition) {
    for (final accidental in const [true, false]) {
      for (final entry in _entries.entries) {
        if (entry.value.accidental != accidental) continue;
        final ctx = entry.value.context;
        if (!ctx.mounted) continue;
        final renderObject = ctx.findRenderObject();
        if (renderObject is! RenderBox || !renderObject.hasSize) continue;
        final local = renderObject.globalToLocal(globalPosition);
        if (renderObject.paintBounds.contains(local)) {
          return entry.key;
        }
      }
    }
    return null;
  }

  void clear() => _entries.clear();
}

class PianoKey extends HookWidget {
  const PianoKey({
    super.key,
    required this.accidental,
    required this.midi,
    required this.onPlay,
    this.onStop,
    required this.settings,
    this.activeMidis,
    this.registry,
  });

  final bool accidental;
  final int midi;
  final VoidCallback onPlay;
  final VoidCallback? onStop;
  final SettingsService settings;

  /// Optional set of currently pressed MIDI notes managed by [PianoView].
  /// When null (standalone usage), [PianoKey] handles its own pointer events.
  final ValueListenable<Set<int>>? activeMidis;

  /// Optional hit-test registry managed by [PianoView].
  final PianoKeyRegistry? registry;

  static const BorderRadius borderRadius = BorderRadius.only(
    bottomLeft: Radius.circular(8),
    bottomRight: Radius.circular(8),
  );

  @override
  Widget build(BuildContext context) {
    final labels = useListenableSelector(
        settings.keyLabels, () => settings.keyLabels.value);
    final keyWidth =
        useListenableSelector(settings.keyWidth, () => settings.keyWidth.value);
    final invertKeys = useListenableSelector(
        settings.invertKeys, () => settings.invertKeys.value);
    final haptics =
        useListenableSelector(settings.haptics, () => settings.haptics.value);

    useEffect(() {
      if (registry == null) return null;
      registry!.register(midi, accidental, context);
      return () => registry!.unregister(midi, context);
    }, [registry, midi, accidental]);

    final localPressed = useState(false);
    final managedPressed = activeMidis != null
        ? useListenableSelector(
            activeMidis!,
            () => activeMidis!.value.contains(midi),
          )
        : false;
    final isPressed = activeMidis != null ? managedPressed : localPressed.value;
    final pitchName = midi.pitchName(labels);

    final shadTheme = ShadTheme.of(context);
    final shadColors = shadTheme.colorScheme;

    Color black = shadColors.foreground;
    Color white = shadColors.background;

    if (invertKeys) {
      final tmp = black;
      black = white;
      white = tmp;
    }

    final bgColor = accidental ? black : white;
    final fgColor = !accidental ? black : white;

    Widget keyBody = AnimatedContainer(
      duration: const Duration(milliseconds: 40),
      width: keyWidth,
      margin: const EdgeInsets.symmetric(horizontal: 1.0),
      decoration: BoxDecoration(
        color: isPressed
            ? (accidental
                ? bgColor.withValues(alpha: 0.8)
                : Color.lerp(bgColor, fgColor, 0.14))
            : bgColor,
        borderRadius: borderRadius,
        border: Border.all(
          color: shadColors.border,
          width: accidental ? 0 : 0.5,
        ),
        boxShadow: [
          if (!isPressed)
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 2,
              offset: const Offset(0, 2),
            ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Semantics(
            button: true,
            label: pitchName.isNotEmpty ? pitchName : 'MIDI $midi',
            onTap: onPlay,
            child: const SizedBox.expand(),
          ),
          Positioned(
            left: 0.0,
            right: 0.0,
            bottom: 12.0,
            child: pitchName.isNotEmpty
                ? Text(
                    pitchName.split('/').join('\n'),
                    textAlign: TextAlign.center,
                    style: shadTheme.textTheme.small.copyWith(
                      color: fgColor,
                      fontWeight: FontWeight.bold,
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );

    if (activeMidis == null) {
      keyBody = Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          onPlay();
          localPressed.value = true;
          if (haptics) {
            HapticFeedback.mediumImpact();
          }
        },
        onPointerUp: (_) {
          localPressed.value = false;
          onStop?.call();
        },
        onPointerCancel: (_) {
          localPressed.value = false;
          onStop?.call();
        },
        child: keyBody,
      );
    }

    return keyBody;
  }
}
