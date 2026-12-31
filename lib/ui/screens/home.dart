import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:observability_flutter/observability_flutter.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:signals_flutter/signals_flutter.dart';

import '../../src/flags/pocketpiano_flag.dart';
import '../../src/services/piano_analytics.dart';
import '../../src/services/settings.dart';
import '../../src/services/injection.dart';
import '../widgets/locale.dart';
import '../widgets/piano_view.dart';
import '../hooks/use_octave.dart';
import '../hooks/use_velocity.dart';
import '../hooks/use_sustain.dart';
import '../hooks/use_player.dart';
import '../hooks/use_piano_keyboard.dart';
import '../hooks/use_chord_recognition.dart';

class Home extends HookWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    final settingsService = getIt<SettingsService>();
    final observability =
        getIt.isRegistered<Observability>() ? getIt<Observability>() : null;
    final prefs = getIt.isRegistered<SharedPreferences>()
        ? getIt<SharedPreferences>()
        : null;
    final splitKeyboard = useListenableSelector(
      settingsService.splitKeyboard,
      () => settingsService.splitKeyboard.value,
    );

    final sessionTracker = useMemoized(
      () => PianoSessionTracker(
        telemetry: observability?.telemetry,
        prefs: prefs,
      ),
      [observability, prefs],
    );
    useEffect(() => sessionTracker.dispose, [sessionTracker]);

    final focusNode = useFocusNode();
    final octave = useOctave();
    final velocity = useVelocity();
    final sustain = useSustain();
    final player = usePlayer(sustain: sustain.value);
    final chord = useChordRecognition();

    final onKeyboardNoteOn = useCallback((int midi) {
      chord.onNoteOn(midi);
      sessionTracker.onNotePlayed(
        midi: midi,
        inputMethod: InputMethod.keyboard,
      );
    }, [chord, sessionTracker]);

    final onKeyEvent = usePianoKeyboard(
      octave: octave,
      velocity: velocity,
      sustain: sustain,
      player: player,
      onNoteOn: onKeyboardNoteOn,
      onNoteOff: chord.onNoteOff,
      onOctaveAdjust: (delta) => sessionTracker.onOctaveAdjusted(
        delta: delta,
        newOffset: octave.offset + delta,
        inputMethod: InputMethod.keyboard,
      ),
      onVelocityAdjust: (delta) => sessionTracker.onVelocityAdjusted(
        delta: delta,
        inputMethod: InputMethod.keyboard,
      ),
      onSustainChange: (enabled) => sessionTracker.onSustainChanged(
        enabled,
        inputMethod: InputMethod.keyboard,
      ),
    );

    const nOctaves = 7;

    final onPlay = useCallback((int midi) {
      if (!focusNode.hasFocus) {
        focusNode.requestFocus();
      }
      chord.onNoteOn(midi);
      sessionTracker.onNotePlayed(
        midi: midi,
        inputMethod: InputMethod.touch,
      );
      player.play(midi);
    }, [chord, player, focusNode, sessionTracker]);

    final onStop = useCallback((int midi) {
      chord.onNoteOff(midi);
      player.stop(midi);
    }, [chord, player]);

    final shadTheme = ShadTheme.of(context);

    return SignalBuilder(
      builder: (context) {
        final chordRecognitionEnabled = observability?.flags.isEnabled(
              PocketPianoFlag.chordRecognition,
              fallback: true,
            ) ??
            true;
        final splitKeyboardFlagEnabled = observability?.flags.isEnabled(
              PocketPianoFlag.splitKeyboard,
              fallback: true,
            ) ??
            true;

        if (chordRecognitionEnabled &&
            chord.activeNoteCount >= 2 &&
            chord.chord.isNotEmpty) {
          sessionTracker.onChordRecognized(
            chord: chord.chord,
            activeNoteCount: chord.activeNoteCount,
          );
        }

        return LayoutBuilder(builder: (context, dimens) {
          final canSplit = dimens.maxHeight > 600 && splitKeyboardFlagEnabled;
          final showControls = dimens.maxWidth > 550;
          final isLandscape =
              dimens.maxWidth > dimens.maxHeight || dimens.minWidth > 500;

          return Focus(
            focusNode: focusNode,
            autofocus: true,
            onKeyEvent: onKeyEvent,
            child: Scaffold(
              appBar: AppBar(
                title: Row(
                  children: [
                    Text(context.locale.title),
                    if (chordRecognitionEnabled &&
                        isLandscape &&
                        chord.chord.isNotEmpty) ...[
                      const SizedBox(width: 12),
                      GestureDetector(
                        key: const ValueKey('home_chord_badge'),
                        onTap: () {
                          final label = chord.chord;
                          unawaited(
                            PianoAnalytics.runExportOrShare(
                              workflowStep: 'chord_copy',
                              channel: 'clipboard',
                              contentType: 'chord_name',
                              screen: 'home',
                              telemetry: observability?.telemetry,
                              action: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: label),
                                );
                                return true;
                              },
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: shadTheme.colorScheme.accent,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            chord.chord,
                            style: shadTheme.textTheme.small.copyWith(
                              color: shadTheme.colorScheme.accentForeground,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                actions: [
                  if (showControls) ...[
                    ShadIconButton(
                      onPressed: () {
                        final next = (octave.offset - 1).clamp(-5, 5);
                        octave.adjust(-1);
                        sessionTracker.onOctaveAdjusted(
                          delta: -1,
                          newOffset: next,
                          inputMethod: InputMethod.touch,
                        );
                      },
                      icon: const Icon(LucideIcons.minus),
                    ),
                    const SizedBox(width: 4),
                    ShadIconButton.outline(
                      onPressed: () {
                        final previous = octave.offset;
                        octave.reset();
                        sessionTracker.onOctaveReset(
                          previousOffset: previous,
                          inputMethod: InputMethod.touch,
                        );
                      },
                      icon: Text(
                        octave.offset.toString(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    ShadIconButton(
                      onPressed: () {
                        final next = (octave.offset + 1).clamp(-5, 5);
                        octave.adjust(1);
                        sessionTracker.onOctaveAdjusted(
                          delta: 1,
                          newOffset: next,
                          inputMethod: InputMethod.touch,
                        );
                      },
                      icon: const Icon(LucideIcons.plus),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Text('${context.locale.sustain}:'),
                  ShadSwitch(
                    value: sustain.value,
                    onChanged: (value) {
                      sessionTracker.onSustainChanged(
                        value,
                        inputMethod: InputMethod.touch,
                      );
                      sustain.setSustain(value);
                    },
                  ),
                  if (canSplit) ...[
                    ShadIconButton.ghost(
                      onPressed: () async {
                        final next = !splitKeyboard;
                        sessionTracker.onSplitKeyboardToggled(next);
                        settingsService.splitKeyboard.value = next;
                      },
                      icon: Icon(!splitKeyboard
                          ? LucideIcons.layoutPanelTop
                          : LucideIcons.maximize),
                    ),
                  ],
                  ShadIconButton.ghost(
                    onPressed: () {
                      observability?.telemetry.recordInteraction(
                        'home.settings.open',
                        inputMethod: InputMethod.touch,
                      );
                      context.push('/settings');
                    },
                    icon: const Icon(LucideIcons.settings),
                  ),
                ],
              ),
              backgroundColor: ShadTheme.of(context).colorScheme.background,
              body: Column(
                children: [
                  Expanded(
                    child: Builder(builder: (context) {
                      if (canSplit && splitKeyboard) {
                        return Column(
                          children: [
                            Flexible(
                              child: PianoView(
                                octaves: nOctaves,
                                onPlay: onPlay,
                                onStop: onStop,
                                settings: settingsService,
                              ),
                            ),
                            Flexible(
                              child: PianoView(
                                octaves: nOctaves,
                                onPlay: onPlay,
                                onStop: onStop,
                                settings: settingsService,
                              ),
                            ),
                          ],
                        );
                      }
                      return PianoView(
                        octaves: nOctaves,
                        onPlay: onPlay,
                        onStop: onStop,
                        settings: settingsService,
                      );
                    }),
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
  }
}
