import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import '../../src/services/settings.dart';
import 'piano_key.dart';
import 'piano_section.dart';
import 'piano_slider.dart';

class PianoView extends HookWidget {
  const PianoView({
    super.key,
    required this.octaves,
    required this.onPlay,
    this.onStop,
    required this.settings,
  });

  final int octaves;
  final ValueChanged<int> onPlay;
  final ValueChanged<int>? onStop;
  final SettingsService settings;

  @override
  Widget build(BuildContext context) {
    final controller = useScrollController();
    final currentOffset = useState(0.0);
    final keyWidthValue =
        useListenableSelector(settings.keyWidth, () => settings.keyWidth.value);
    final disableScroll = useListenableSelector(
        settings.disableScroll, () => settings.disableScroll.value);
    final haptics =
        useListenableSelector(settings.haptics, () => settings.haptics.value);

    final keyboardKey = useMemoized(GlobalKey.new);
    final registry = useMemoized(PianoKeyRegistry.new);
    final activeMidis = useMemoized(() => ValueNotifier<Set<int>>(<int>{}));
    final pointerToMidi = useRef<Map<int, int>>({});
    final pointerDownPos = useRef<Map<int, Offset>>({});
    final scrollingPointers = useRef<Set<int>>({});

    // Keep latest callbacks in refs so unmount cleanup and pointer handlers
    // always invoke the current onPlay/onStop without stale closures.
    final onPlayRef = useRef(onPlay);
    final onStopRef = useRef(onStop);
    final hapticsRef = useRef(haptics);
    final disableScrollRef = useRef(disableScroll);
    onPlayRef.value = onPlay;
    onStopRef.value = onStop;
    hapticsRef.value = haptics;
    disableScrollRef.value = disableScroll;

    useEffect(() {
      return () {
        final remaining = pointerToMidi.value.values.toSet();
        pointerToMidi.value.clear();
        pointerDownPos.value.clear();
        scrollingPointers.value.clear();
        registry.clear();
        for (final midi in remaining) {
          onStopRef.value?.call(midi);
        }
        activeMidis.dispose();
      };
    }, [activeMidis, registry]);

    final keyWidth = keyWidthValue + 4;
    final sectionSize = keyWidth * 7;

    useEffect(() {
      void listener() {
        currentOffset.value = controller.offset;
      }

      controller.addListener(listener);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        final middleC4Offset = ((keyWidth * 7) * 3) - (keyWidth * 3.5);
        currentOffset.value = middleC4Offset;
        if (controller.hasClients) {
          controller.jumpTo(middleC4Offset);
        }
      });

      return () => controller.removeListener(listener);
    }, [keyWidth]);

    int? hitTestMidi(Offset globalPosition) {
      final renderObject = keyboardKey.currentContext?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return null;
      final localPosition = renderObject.globalToLocal(globalPosition);
      if (!renderObject.paintBounds.contains(localPosition)) return null;
      return registry.hitTest(globalPosition);
    }

    void syncActiveMidis() {
      final next = pointerToMidi.value.values.toSet();
      if (next.length != activeMidis.value.length ||
          !next.containsAll(activeMidis.value)) {
        activeMidis.value = next;
      }
    }

    void pressPointer(int pointer, int midi) {
      final alreadyActive = pointerToMidi.value.containsValue(midi);
      pointerToMidi.value[pointer] = midi;
      syncActiveMidis();
      if (!alreadyActive) {
        onPlayRef.value(midi);
        if (hapticsRef.value) {
          HapticFeedback.mediumImpact();
        }
      }
    }

    void releasePointer(int pointer) {
      final prevMidi = pointerToMidi.value.remove(pointer);
      if (prevMidi == null) return;
      syncActiveMidis();
      if (!pointerToMidi.value.containsValue(prevMidi)) {
        onStopRef.value?.call(prevMidi);
      }
    }

    void handlePointerDown(PointerDownEvent event) {
      pointerDownPos.value[event.pointer] = event.position;
      scrollingPointers.value.remove(event.pointer);
      final midi = hitTestMidi(event.position);
      if (midi != null) {
        pressPointer(event.pointer, midi);
      }
    }

    void handlePointerMove(PointerMoveEvent event) {
      if (disableScrollRef.value) {
        // Glissando: seamlessly release the previous key and trigger the new
        // key as the finger slides across white or black keys.
        final nextMidi = hitTestMidi(event.position);
        final prevMidi = pointerToMidi.value[event.pointer];
        if (nextMidi == prevMidi) return;
        if (prevMidi != null) {
          releasePointer(event.pointer);
        }
        if (nextMidi != null) {
          pressPointer(event.pointer, nextMidi);
        }
        return;
      }

      // Scroll-enabled mode: keep the note sounding on minor finger jitter,
      // and release cleanly once horizontal drag crosses kTouchSlop.
      if (scrollingPointers.value.contains(event.pointer)) return;
      final downPos = pointerDownPos.value[event.pointer];
      if (downPos != null &&
          (event.position.dx - downPos.dx).abs() > kTouchSlop) {
        scrollingPointers.value.add(event.pointer);
        releasePointer(event.pointer);
      }
    }

    void handlePointerEnd(int pointer) {
      releasePointer(pointer);
      pointerDownPos.value.remove(pointer);
      scrollingPointers.value.remove(pointer);
    }

    final physics = disableScroll
        ? const NeverScrollableScrollPhysics()
        : const BouncingScrollPhysics();

    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(
            maxHeight: 50,
          ),
          child: PianoSlider(
            settings: settings,
            viewport: sectionSize,
            offset: currentOffset.value,
            offsetChanged: (value) {
              controller.jumpTo(value);
              currentOffset.value = value;
            },
          ),
        ),
        Expanded(
          flex: 1,
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: handlePointerDown,
            onPointerMove: handlePointerMove,
            onPointerUp: (event) => handlePointerEnd(event.pointer),
            onPointerCancel: (event) => handlePointerEnd(event.pointer),
            child: KeyedSubtree(
              key: keyboardKey,
              child: ListView.builder(
                physics: physics,
                itemCount: octaves,
                controller: controller,
                scrollDirection: Axis.horizontal,
                itemBuilder: (context, index) {
                  return PianoSection(
                    index: index,
                    onPlay: onPlay,
                    onStop: onStop,
                    settings: settings,
                    activeMidis: activeMidis,
                    registry: registry,
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
