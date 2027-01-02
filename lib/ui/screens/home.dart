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
        final expSustainPedalEnabled = observability?.flags.isEnabled(
              PocketPianoFlag.expSustainPedal,
              fallback: false,
            ) ??
            false;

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
          final isCompact = dimens.maxWidth < 430;
          final isLandscape =
              dimens.maxWidth > dimens.maxHeight || dimens.minWidth > 500;

          return Focus(
            focusNode: focusNode,
            autofocus: true,
            onKeyEvent: onKeyEvent,
            child: Scaffold(
              appBar: AppBar(
                titleSpacing: isCompact ? 8 : null,
                title: Row(
                  children: [
                    Expanded(
                      child: _MarqueeText(
                        text: context.locale.title,
                        style: isCompact
                            ? shadTheme.textTheme.p.copyWith(
                                fontWeight: FontWeight.w600,
                              )
                            : null,
                      ),
                    ),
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
                  if (!isCompact) Text('${context.locale.sustain}:'),
                  Tooltip(
                    message: context.locale.sustain,
                    child: Semantics(
                      label: context.locale.sustain,
                      toggled: sustain.value,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? 4 : 6,
                        ),
                        child: ShadSwitch(
                          value: sustain.value,
                          onChanged: (value) {
                            sessionTracker.onSustainChanged(
                              value,
                              inputMethod: InputMethod.touch,
                            );
                            sustain.setSustain(value);
                          },
                        ),
                      ),
                    ),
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
                  if (expSustainPedalEnabled)
                    _ExperimentalSustainPedalBar(
                      sustainActive: sustain.value,
                      label: context.locale.sustain,
                      onChanged: (enabled) {
                        sessionTracker.onSustainChanged(
                          enabled,
                          inputMethod: InputMethod.touch,
                        );
                        sustain.setSustain(enabled);
                      },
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

class _MarqueeText extends StatefulWidget {
  const _MarqueeText({
    required this.text,
    this.style,
  });

  final String text;
  final TextStyle? style;

  @override
  State<_MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<_MarqueeText>
    with SingleTickerProviderStateMixin {
  late final ScrollController _scrollController;
  AnimationController? _animationController;
  double _maxScrollExtent = 0;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
  }

  @override
  void dispose() {
    _animationController?.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _syncMarquee(double overflowWidth, bool disableAnimations) {
    if (overflowWidth <= 0 || disableAnimations) {
      if (_animationController != null) {
        _animationController!.stop();
        _animationController!.dispose();
        _animationController = null;
      }
      _maxScrollExtent = 0;
      if (_scrollController.hasClients && _scrollController.offset != 0) {
        _scrollController.jumpTo(0);
      }
      return;
    }

    if ((_maxScrollExtent - overflowWidth).abs() < 1.0 &&
        _animationController != null) {
      return;
    }

    _maxScrollExtent = overflowWidth;
    _animationController?.dispose();

    // Smooth back-and-forth marquee (~35 px/s) with a brief pause at each end.
    final travelMs = ((overflowWidth / 35.0) * 1000).round().clamp(1200, 6000);
    final controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: travelMs),
    );
    controller.addListener(() {
      if (_scrollController.hasClients) {
        final maxExtent = _scrollController.position.maxScrollExtent;
        if (maxExtent > 0) {
          _scrollController.jumpTo(
            Curves.easeInOut.transform(controller.value) * maxExtent,
          );
        }
      }
    });
    _animationController = controller;
    controller.repeat(reverse: true);
  }

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(widget.style);
    final textDirection = Directionality.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final disableAnimations = MediaQuery.disableAnimationsOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite || maxWidth <= 0) {
          return Text(
            widget.text,
            style: widget.style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
          );
        }

        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: effectiveStyle),
          maxLines: 1,
          textDirection: textDirection,
          textScaler: textScaler,
        )..layout();

        final overflow = painter.width - maxWidth;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _syncMarquee(overflow, disableAnimations);
          }
        });

        if (overflow <= 0 || disableAnimations) {
          return Text(
            widget.text,
            style: widget.style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            softWrap: false,
          );
        }

        return ClipRect(
          child: SingleChildScrollView(
            controller: _scrollController,
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: Text(
              widget.text,
              style: widget.style,
              maxLines: 1,
              softWrap: false,
            ),
          ),
        );
      },
    );
  }
}

class _ExperimentalSustainPedalBar extends StatefulWidget {
  const _ExperimentalSustainPedalBar({
    required this.sustainActive,
    required this.label,
    required this.onChanged,
  });

  final bool sustainActive;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  State<_ExperimentalSustainPedalBar> createState() =>
      _ExperimentalSustainPedalBarState();
}

class _ExperimentalSustainPedalBarState
    extends State<_ExperimentalSustainPedalBar> {
  bool _momentaryPressed = false;

  void _setMomentary(bool pressed) {
    if (_momentaryPressed == pressed) return;
    setState(() => _momentaryPressed = pressed);
    if (pressed) {
      if (!widget.sustainActive) {
        widget.onChanged(true);
      }
    } else if (widget.sustainActive) {
      widget.onChanged(false);
    }
  }

  @override
  void dispose() {
    if (_momentaryPressed && widget.sustainActive) {
      widget.onChanged(false);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    final active = widget.sustainActive;
    final bgColor = active
        ? theme.colorScheme.primary
        : theme.colorScheme.secondary;
    final fgColor = active
        ? theme.colorScheme.primaryForeground
        : theme.colorScheme.secondaryForeground;

    return SafeArea(
      top: false,
      child: Container(
        key: const ValueKey('exp_sustain_pedal_bar'),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        decoration: BoxDecoration(
          color: theme.colorScheme.background,
          border: Border(
            top: BorderSide(color: theme.colorScheme.border),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                button: true,
                toggled: active,
                label: widget.label,
                child: Listener(
                  onPointerDown: (_) => _setMomentary(true),
                  onPointerUp: (_) => _setMomentary(false),
                  onPointerCancel: (_) => _setMomentary(false),
                  child: AnimatedContainer(
                    key: const ValueKey('exp_sustain_pedal_control'),
                    duration: const Duration(milliseconds: 100),
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: bgColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: active
                            ? theme.colorScheme.primary
                            : theme.colorScheme.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          active ? LucideIcons.disc : LucideIcons.circleDot,
                          size: 16,
                          color: fgColor,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          widget.label,
                          style: theme.textTheme.small.copyWith(
                            color: fgColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ShadIconButton.outline(
              key: const ValueKey('exp_sustain_pedal_latch'),
              onPressed: () {
                _momentaryPressed = false;
                widget.onChanged(!active);
              },
              icon: Icon(
                active ? LucideIcons.lock : LucideIcons.lockOpen,
                size: 16,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
