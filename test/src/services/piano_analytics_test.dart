import 'package:flutter_piano/src/flags/pocketpiano_flag.dart';
import 'package:flutter_piano/src/services/piano_analytics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:observability_flutter/observability_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, Object?> _eventAttrs(Map<String, Object?> record) {
  final attrs = record['attrs'] ?? record['attributes'];
  if (attrs is Map) {
    return Map<String, Object?>.from(attrs);
  }
  return const {};
}

List<Map<String, Object?>> _eventsNamed(
  TelemetryClient client,
  String eventName,
) {
  return client.recentEvents
      .where((e) => e['eventName'] == eventName)
      .toList();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Observability> createObs({
    Map<String, Object> initialPrefs = const {},
  }) async {
    SharedPreferences.setMockInitialValues(initialPrefs);
    final prefs = await SharedPreferences.getInstance();
    return ObservabilityFlutter.init(
      appSlug: 'pocketpiano',
      appWriteKey: '',
      appVersion: '2026.12.31+506',
      flagDefaults: PocketPianoFlag.defaultMap,
      entitlementTier: EntitlementTier.free,
      sharedPreferences: prefs,
      telemetryStorage: MemoryTelemetryStorage(),
      logStore: MemoryRotatingLogStore(),
      wireCrashHandlers: false,
      wireLifecycleFlush: false,
      captureEnvironmentSnapshot: false,
      captureColdStart: false,
      captureFrameJank: false,
      refreshFlagsOnInit: false,
      periodicFlushInterval: Duration.zero,
    );
  }

  test(
    'PianoSessionTracker completes piano_play_session & chord_practice with one-time conversions',
    () async {
      final obs = await createObs();
      addTearDown(obs.dispose);
      final prefs = await SharedPreferences.getInstance();

      final tracker = PianoSessionTracker(
        telemetry: obs.telemetry,
        prefs: prefs,
      );

      // Play 3 notes across two octaves using keyboard & touch.
      tracker.onNotePlayed(midi: 60, inputMethod: InputMethod.keyboard);
      tracker.onNotePlayed(midi: 64, inputMethod: InputMethod.touch);
      tracker.onNotePlayed(midi: 72, inputMethod: InputMethod.touch);

      // Use sustain, octave adjust/reset (undo), and split keyboard.
      tracker.onSustainChanged(true, inputMethod: InputMethod.keyboard);
      tracker.onOctaveAdjusted(
        delta: 1,
        newOffset: 1,
        inputMethod: InputMethod.keyboard,
      );
      tracker.onOctaveReset(
        previousOffset: 1,
        inputMethod: InputMethod.touch,
      );
      tracker.onSplitKeyboardToggled(true);

      // Recognize 3 distinct chords to complete chord_practice workflow.
      tracker.onChordRecognized(chord: 'C Major', activeNoteCount: 3);
      tracker.onChordRecognized(chord: 'A Minor', activeNoteCount: 3);
      tracker.onChordRecognized(chord: 'G Dom 7', activeNoteCount: 4);

      tracker.dispose();

      final client = obs.telemetry.client;
      final starts = _eventsNamed(client, ObsEventNames.workflowStart);
      final completes = _eventsNamed(client, ObsEventNames.workflowComplete);
      final steps = _eventsNamed(client, ObsEventNames.workflowStep);

      expect(
        starts.map((e) => _eventAttrs(e)[ObsAttr.appWorkflowName]),
        containsAll(['piano_play_session', 'chord_practice']),
      );
      expect(
        completes.map((e) => _eventAttrs(e)[ObsAttr.appWorkflowName]),
        containsAll(['piano_play_session', 'chord_practice']),
      );
      expect(
        steps.map((e) => _eventAttrs(e)[ObsAttr.appWorkflowStep]),
        containsAll([
          'multi_octave_play',
          'sustain_enabled',
          'octave_adjusted',
          'split_keyboard_enabled',
          'chord_played',
          'second_chord',
          'chord_progression',
        ]),
      );

      // Conversions fired once and persisted.
      expect(
        _eventsNamed(client, 'conversion.first_note_played'),
        hasLength(1),
      );
      expect(
        _eventsNamed(client, 'conversion.first_chord_recognized'),
        hasLength(1),
      );
      expect(prefs.getBool(PianoAnalytics.firstNoteConvertedKey), isTrue);
      expect(prefs.getBool(PianoAnalytics.firstChordConvertedKey), isTrue);

      // Undo attribute on octave reset & input_method attributes.
      final interactions = _eventsNamed(client, ObsEventNames.uiInteraction);
      final octaveReset = interactions.firstWhere(
        (e) => _eventAttrs(e)[ObsAttr.appInteractionId] == 'home.octave.reset',
      );
      expect(_eventAttrs(octaveReset)[ObsAttr.actionIsUndo], isTrue);
      expect(_eventAttrs(octaveReset)[ObsAttr.appInputMethod], 'touch');

      final sustainToggle = interactions.firstWhere(
        (e) => _eventAttrs(e)[ObsAttr.appInteractionId] == 'home.sustain.toggle',
      );
      expect(_eventAttrs(sustainToggle)[ObsAttr.appInputMethod], 'keyboard');

      // Starting a second session does not re-emit install-once conversions.
      final tracker2 = PianoSessionTracker(
        telemetry: obs.telemetry,
        prefs: prefs,
      );
      tracker2.onNotePlayed(midi: 60, inputMethod: InputMethod.touch);
      tracker2.onChordRecognized(chord: 'F Major', activeNoteCount: 3);
      tracker2.dispose();

      expect(
        _eventsNamed(client, 'conversion.first_note_played'),
        hasLength(1),
      );
      expect(
        _eventsNamed(client, 'conversion.first_chord_recognized'),
        hasLength(1),
      );

      // Short session (< 3 notes) & incomplete chord practice emit abandon.
      final abandons = _eventsNamed(client, ObsEventNames.workflowAbandon);
      expect(
        abandons.map((e) => _eventAttrs(e)[ObsAttr.appWorkflowName]),
        containsAll(['piano_play_session', 'chord_practice']),
      );
    },
  );

  test(
    'PianoAnalytics.runExportOrShare records recording_export workflow, share.* events, and abandon on cancel',
    () async {
      final obs = await createObs();
      addTearDown(obs.dispose);

      final ok = await PianoAnalytics.runExportOrShare(
        workflowStep: 'chord_copy',
        channel: 'clipboard',
        contentType: 'chord_name',
        screen: 'home',
        telemetry: obs.telemetry,
        action: () async => true,
      );
      expect(ok, isTrue);

      final cancelled = await PianoAnalytics.runExportOrShare(
        workflowStep: 'chord_copy',
        channel: 'clipboard',
        contentType: 'chord_name',
        screen: 'home',
        telemetry: obs.telemetry,
        action: () async => false,
      );
      expect(cancelled, isFalse);

      final client = obs.telemetry.client;
      expect(_eventsNamed(client, ObsEventNames.shareInitiated), hasLength(2));
      expect(_eventsNamed(client, ObsEventNames.shareCompleted), hasLength(1));
      expect(
        _eventsNamed(client, ObsEventNames.workflowComplete)
            .map((e) => _eventAttrs(e)[ObsAttr.appWorkflowName]),
        contains('recording_export'),
      );
      expect(
        _eventsNamed(client, ObsEventNames.workflowAbandon)
            .map((e) => _eventAttrs(e)[ObsAttr.appWorkflowName]),
        contains('recording_export'),
      );
      expect(
        _eventsNamed(client, ObsEventNames.featureUse)
            .map((e) => _eventAttrs(e)[ObsAttr.appFeatureName]),
        contains('recording_export.chord_name'),
      );
    },
  );

  test(
    'PianoAnalytics tracks all 4 upsell stages and soundfont_load traceAction',
    () async {
      final obs = await createObs();
      addTearDown(obs.dispose);

      for (final stage in UpsellStage.values) {
        PianoAnalytics.trackUpgradePrompt(
          stage,
          triggerFeature: 'pro_soundfonts',
          planTier: 'pro',
          valueBucket: 'under_20',
          screen: 'settings',
          telemetry: obs.telemetry,
        );
      }

      final loaded = await PianoAnalytics.traceSoundfontLoad(
        () async => 'loaded',
        telemetry: obs.telemetry,
      );
      expect(loaded, 'loaded');

      final client = obs.telemetry.client;
      expect(_eventsNamed(client, ObsEventNames.upsellShown), hasLength(1));
      expect(_eventsNamed(client, ObsEventNames.upsellClicked), hasLength(1));
      expect(_eventsNamed(client, ObsEventNames.upsellConverted), hasLength(1));
      expect(_eventsNamed(client, ObsEventNames.upsellDismissed), hasLength(1));
      expect(
        _eventsNamed(client, ObsEventNames.featureUse)
            .map((e) => _eventAttrs(e)[ObsAttr.appFeatureName]),
        contains('soundfont_load'),
      );
    },
  );
}
