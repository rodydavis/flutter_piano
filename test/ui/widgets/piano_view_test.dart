import 'package:flutter/material.dart';
import 'package:flutter_piano/src/services/settings.dart';
import 'package:flutter_piano/ui/widgets/piano_key.dart';
import 'package:flutter_piano/ui/widgets/piano_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SettingsService settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    settings = SettingsService(prefs);
  });

  Widget buildHarness({
    required ValueChanged<int> onPlay,
    required ValueChanged<int> onStop,
  }) {
    return ShadApp(
      home: Scaffold(
        body: SizedBox(
          width: 800,
          height: 360,
          child: PianoView(
            octaves: 7,
            onPlay: onPlay,
            onStop: onStop,
            settings: settings,
          ),
        ),
      ),
    );
  }

  List<PianoKey> visibleWhiteKeys(WidgetTester tester) {
    final viewRect = tester.getRect(find.byType(PianoView));
    return tester
        .widgetList<PianoKey>(find.byType(PianoKey))
        .where((k) {
          if (k.accidental) return false;
          final r = tester.getRect(find.byWidget(k));
          return r.left >= viewRect.left + 4 && r.right <= viewRect.right - 4;
        })
        .toList();
  }

  testWidgets('plays immediately on pointer down and supports multi-touch', (
    WidgetTester tester,
  ) async {
    final played = <int>[];
    final stopped = <int>[];

    await tester.pumpWidget(
      buildHarness(onPlay: played.add, onStop: stopped.add),
    );
    await tester.pumpAndSettle();

    final whiteKeys = visibleWhiteKeys(tester);
    expect(whiteKeys.length, greaterThanOrEqualTo(3));

    final firstKeyCenter =
        tester.getRect(find.byWidget(whiteKeys[0])).bottomCenter -
            const Offset(0, 20);
    final thirdKeyCenter =
        tester.getRect(find.byWidget(whiteKeys[2])).bottomCenter -
            const Offset(0, 20);

    // First finger down triggers immediate note-on before pointer up.
    final g1 = await tester.startGesture(firstKeyCenter, pointer: 1);
    await tester.pump();
    expect(played, [whiteKeys[0].midi]);
    expect(stopped, isEmpty);

    // Second finger down simultaneously triggers polyphonic second note.
    final g2 = await tester.startGesture(thirdKeyCenter, pointer: 2);
    await tester.pump();
    expect(played, [whiteKeys[0].midi, whiteKeys[2].midi]);
    expect(stopped, isEmpty);

    await g1.up();
    await tester.pump();
    expect(stopped, [whiteKeys[0].midi]);

    await g2.up();
    await tester.pump();
    expect(stopped, [whiteKeys[0].midi, whiteKeys[2].midi]);
  });

  testWidgets('supports glissando across keys when scroll is disabled', (
    WidgetTester tester,
  ) async {
    settings.disableScroll.value = true;
    final played = <int>[];
    final stopped = <int>[];

    await tester.pumpWidget(
      buildHarness(onPlay: played.add, onStop: stopped.add),
    );
    await tester.pumpAndSettle();

    final whiteKeys = visibleWhiteKeys(tester);

    final p0 = tester.getRect(find.byWidget(whiteKeys[0])).bottomCenter -
        const Offset(0, 20);
    final p1 = tester.getRect(find.byWidget(whiteKeys[1])).bottomCenter -
        const Offset(0, 20);
    final p2 = tester.getRect(find.byWidget(whiteKeys[2])).bottomCenter -
        const Offset(0, 20);

    final gesture = await tester.startGesture(p0, pointer: 10);
    await tester.pump();
    expect(played, [whiteKeys[0].midi]);

    await gesture.moveTo(p1);
    await tester.pump();
    expect(played, [whiteKeys[0].midi, whiteKeys[1].midi]);
    expect(stopped, [whiteKeys[0].midi]);

    await gesture.moveTo(p2);
    await tester.pump();
    expect(played, [whiteKeys[0].midi, whiteKeys[1].midi, whiteKeys[2].midi]);
    expect(stopped, [whiteKeys[0].midi, whiteKeys[1].midi]);

    await gesture.up();
    await tester.pump();
    expect(stopped, [whiteKeys[0].midi, whiteKeys[1].midi, whiteKeys[2].midi]);
  });

  testWidgets('releases note cleanly when horizontal scrolling begins', (
    WidgetTester tester,
  ) async {
    settings.disableScroll.value = false;
    final played = <int>[];
    final stopped = <int>[];

    await tester.pumpWidget(
      buildHarness(onPlay: played.add, onStop: stopped.add),
    );
    await tester.pumpAndSettle();

    final whiteKeys = visibleWhiteKeys(tester);

    final p0 = tester.getRect(find.byWidget(whiteKeys[1])).bottomCenter -
        const Offset(0, 20);

    final gesture = await tester.startGesture(p0, pointer: 20);
    await tester.pump();
    expect(played, [whiteKeys[1].midi]);
    expect(stopped, isEmpty);

    // Drag past kTouchSlop horizontally -> releases note instead of sticking.
    await gesture.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(stopped, [whiteKeys[1].midi]);

    await gesture.up();
    await tester.pump();
    expect(stopped, [whiteKeys[1].midi]);
  });

  testWidgets('black keys take hit-test priority over underlying white keys', (
    WidgetTester tester,
  ) async {
    final played = <int>[];
    final stopped = <int>[];

    await tester.pumpWidget(
      buildHarness(onPlay: played.add, onStop: stopped.add),
    );
    await tester.pumpAndSettle();

    final viewRect = tester.getRect(find.byType(PianoView));
    final blackKeys = tester
        .widgetList<PianoKey>(find.byType(PianoKey))
        .where((k) {
          if (!k.accidental) return false;
          final r = tester.getRect(find.byWidget(k));
          return r.left >= viewRect.left + 4 && r.right <= viewRect.right - 4;
        })
        .toList();
    expect(blackKeys, isNotEmpty);

    final blackCenter = tester.getCenter(find.byWidget(blackKeys.first));
    final g = await tester.startGesture(blackCenter, pointer: 30);
    await tester.pump();
    expect(played, [blackKeys.first.midi]);

    await g.up();
    await tester.pump();
    expect(stopped, [blackKeys.first.midi]);
  });
}
