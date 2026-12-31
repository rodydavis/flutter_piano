import 'package:observability_flutter/observability_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Shared zero-PII product analytics, workflow, conversion, upsell, and
/// share/export helpers for The Pocket Piano (Wave 2 + Wave 3).
abstract final class PianoAnalytics {
  static const String firstNoteConvertedKey =
      'pocketpiano.analytics.first_note_converted';
  static const String firstChordConvertedKey =
      'pocketpiano.analytics.first_chord_converted';
  static const String betaInviteConvertedKey =
      'pocketpiano.analytics.beta_invite_converted';

  static SignalTelemetryService? _resolve(SignalTelemetryService? telemetry) =>
      telemetry ?? ObservabilityFlutter.instance?.telemetry;

  /// Maps raw counts into coarse zero-PII buckets.
  static String countBucket(int count) {
    if (count <= 0) return '0';
    if (count <= 2) return '1_2';
    if (count <= 10) return '3_10';
    if (count <= 50) return '11_50';
    return '51_plus';
  }

  /// Classifies a recognized chord display string into a coarse musical
  /// quality category (no free-form user input).
  static String classifyChordQuality(String chord) {
    final trimmed = chord.trim();
    if (trimmed.isEmpty) return 'none';
    if (trimmed.contains('/')) return 'slash';
    final lower = trimmed.toLowerCase();
    if (lower.contains('major') || lower.contains('maj')) return 'major';
    if (lower.contains('minor') || lower.contains('min')) return 'minor';
    if (lower.contains('dim')) return 'diminished';
    if (lower.contains('aug')) return 'augmented';
    if (lower.contains('sus')) return 'suspended';
    if (lower.contains('dom') ||
        lower.contains('7') ||
        lower.contains('9') ||
        lower.contains('11') ||
        lower.contains('13')) {
      return 'extended';
    }
    return 'interval';
  }

  /// Wraps SoundFont + PCM audio initialization in an OTLP span + `feature.use`.
  static Future<T> traceSoundfontLoad<T>(
    Future<T> Function() loader, {
    SignalTelemetryService? telemetry,
  }) {
    final t = _resolve(telemetry);
    if (t == null) return loader();
    return t.traceAction(
      'soundfont_load',
      loader,
      category: 'audio',
      screen: 'home',
    );
  }

  /// Records a standardized 4-stage upsell funnel event (`shown`, `clicked`,
  /// `converted`, `dismissed`).
  static void trackUpgradePrompt(
    UpsellStage stage, {
    required String triggerFeature,
    String planTier = 'pro',
    String? valueBucket,
    String? screen,
    Map<String, Object?>? properties,
    SignalTelemetryService? telemetry,
  }) {
    _resolve(telemetry)?.trackUpsell(
      stage,
      triggerFeature: triggerFeature,
      planTier: planTier,
      valueBucket: valueBucket,
      screen: screen,
      properties: properties,
    );
  }

  /// Records a one-time install activation conversion milestone (persisted via
  /// [prefs] when available so TTFV is emitted once per install).
  static void recordOnceConversion({
    required String prefsKey,
    required String conversionName,
    required String triggerFeature,
    SharedPreferences? prefs,
    Map<String, Object?>? properties,
    SignalTelemetryService? telemetry,
  }) {
    final t = _resolve(telemetry);
    if (t == null) return;
    if (prefs != null && (prefs.getBool(prefsKey) ?? false)) {
      return;
    }
    prefs?.setBool(prefsKey, true);
    t.trackConversion(
      conversionName,
      triggerFeature: triggerFeature,
      properties: properties,
    );
  }

  /// Runs a share or export flow (e.g. chord copy, diagnostics export, future
  /// recording export) with `recording_export` workflow tracking,
  /// `share.initiated` / `share.completed` (`#G3`), and `traceAction` latency.
  static Future<bool> runExportOrShare({
    required String workflowStep,
    required String channel,
    required String contentType,
    required String screen,
    required Future<bool> Function() action,
    SignalTelemetryService? telemetry,
  }) async {
    final t = _resolve(telemetry);
    if (t == null) return action();

    final workflowId = t.startWorkflow(
      'recording_export',
      step: workflowStep,
      properties: {'channel': channel, 'content_type': contentType},
    );
    t.recordShareInitiated(
      channel: channel,
      contentType: contentType,
      screen: screen,
    );

    try {
      final succeeded = await t.traceAction(
        'recording_export.$contentType',
        action,
        category: 'export',
        screen: screen,
        properties: {'channel': channel, 'content_type': contentType},
      );
      if (succeeded) {
        t.recordWorkflowStep(
          workflowId,
          'exported',
          properties: {'channel': channel, 'content_type': contentType},
        );
        t.recordShareCompleted(
          channel: channel,
          contentType: contentType,
          screen: screen,
        );
        t.completeWorkflow(
          workflowId,
          properties: {'channel': channel, 'content_type': contentType},
        );
      } else {
        t.abandonWorkflow(
          workflowId,
          reason: 'cancelled',
          lastStep: workflowStep,
          properties: {'channel': channel, 'content_type': contentType},
        );
      }
      return succeeded;
    } catch (_) {
      t.abandonWorkflow(
        workflowId,
        reason: 'error',
        lastStep: workflowStep,
        properties: {'channel': channel, 'content_type': contentType},
      );
      rethrow;
    }
  }
}

/// Stateful per-mount session tracker for `Home` piano play and chord practice
/// workflows. Avoids per-note telemetry spam while capturing session workflow
/// funnel steps, completion/abandonment, input methods, and TTFV conversions.
class PianoSessionTracker {
  PianoSessionTracker({
    this.telemetry,
    this.prefs,
  });

  final SignalTelemetryService? telemetry;
  final SharedPreferences? prefs;

  String? _playWorkflowId;
  String? _chordWorkflowId;
  String _lastPlayStep = 'first_note';
  String _lastChordStep = 'first_chord';
  int _noteCount = 0;
  bool _usedKeyboard = false;
  bool _usedTouch = false;
  bool _usedSustain = false;
  bool _usedSplitKeyboard = false;
  int? _minOctave;
  int? _maxOctave;
  final Set<String> _recordedPlaySteps = <String>{};
  final Set<String> _distinctChords = <String>{};
  bool _chordWorkflowCompleted = false;
  bool _disposed = false;

  SignalTelemetryService? get _resolvedTelemetry =>
      telemetry ?? ObservabilityFlutter.instance?.telemetry;

  String? get playWorkflowId => _playWorkflowId;
  String? get chordWorkflowId => _chordWorkflowId;

  void _recordPlayStepOnce(String step, {Map<String, Object?>? properties}) {
    final wfId = _playWorkflowId;
    if (wfId == null || !_recordedPlaySteps.add(step)) return;
    _lastPlayStep = step;
    _resolvedTelemetry?.recordWorkflowStep(wfId, step, properties: properties);
  }

  /// Tracks a played note without emitting per-keystroke events.
  void onNotePlayed({
    required int midi,
    required InputMethod inputMethod,
  }) {
    if (_disposed) return;
    _noteCount++;
    if (inputMethod == InputMethod.keyboard) {
      _usedKeyboard = true;
    } else {
      _usedTouch = true;
    }

    final octave = midi ~/ 12;
    _minOctave = _minOctave == null
        ? octave
        : (octave < _minOctave! ? octave : _minOctave!);
    _maxOctave = _maxOctave == null
        ? octave
        : (octave > _maxOctave! ? octave : _maxOctave!);

    final t = _resolvedTelemetry;
    if (_playWorkflowId == null && t != null) {
      _lastPlayStep = 'first_note';
      _playWorkflowId = t.startWorkflow(
        'piano_play_session',
        step: 'first_note',
        properties: {'input_method': inputMethod.wireValue},
      );
      t.trackFeature(
        'piano_play',
        category: 'instrument',
        screen: 'home',
        properties: {'input_method': inputMethod.wireValue},
      );
      PianoAnalytics.recordOnceConversion(
        prefsKey: PianoAnalytics.firstNoteConvertedKey,
        conversionName: 'first_note_played',
        triggerFeature: 'piano_play',
        prefs: prefs,
        properties: {'input_method': inputMethod.wireValue},
        telemetry: t,
      );
    } else if (_minOctave != null &&
        _maxOctave != null &&
        _maxOctave! - _minOctave! >= 1) {
      _recordPlayStepOnce('multi_octave_play');
    }
  }

  /// Tracks recognized multi-note chords for the `chord_practice` workflow.
  void onChordRecognized({
    required String chord,
    required int activeNoteCount,
  }) {
    if (_disposed || activeNoteCount < 2 || chord.trim().isEmpty) return;
    final t = _resolvedTelemetry;
    if (t == null) return;

    final quality = PianoAnalytics.classifyChordQuality(chord);
    _recordPlayStepOnce('chord_played', properties: {'chord_quality': quality});

    if (_chordWorkflowId == null) {
      _lastChordStep = 'first_chord';
      _distinctChords.add(chord);
      _chordWorkflowId = t.startWorkflow(
        'chord_practice',
        step: 'first_chord',
        properties: {'chord_quality': quality},
      );
      t.trackFeature(
        'chord_recognition',
        category: 'practice',
        screen: 'home',
        properties: {'chord_quality': quality},
      );
      PianoAnalytics.recordOnceConversion(
        prefsKey: PianoAnalytics.firstChordConvertedKey,
        conversionName: 'first_chord_recognized',
        triggerFeature: 'chord_recognition',
        prefs: prefs,
        properties: {'chord_quality': quality},
        telemetry: t,
      );
      return;
    }

    if (_chordWorkflowCompleted || !_distinctChords.add(chord)) return;

    if (_distinctChords.length == 2) {
      _lastChordStep = 'second_chord';
      t.recordWorkflowStep(
        _chordWorkflowId!,
        'second_chord',
        properties: {'distinct_chords': 2, 'chord_quality': quality},
      );
    } else if (_distinctChords.length >= 3) {
      _lastChordStep = 'chord_progression';
      t.recordWorkflowStep(
        _chordWorkflowId!,
        'chord_progression',
        properties: {
          'distinct_chords': _distinctChords.length,
          'chord_quality': quality,
        },
      );
      t.completeWorkflow(
        _chordWorkflowId!,
        properties: {
          'distinct_chords_bucket': '3_plus',
        },
      );
      _chordWorkflowCompleted = true;
    }
  }

  /// Tracks sustain pedal toggles with input method (`keyboard` vs `touch`).
  void onSustainChanged(
    bool enabled, {
    required InputMethod inputMethod,
  }) {
    if (_disposed) return;
    final t = _resolvedTelemetry;
    t?.recordInteraction(
      'home.sustain.toggle',
      inputMethod: inputMethod,
      attributes: {'enabled': enabled},
    );
    if (enabled) {
      _usedSustain = true;
      t?.trackFeature(
        'sustain_pedal',
        category: 'instrument',
        screen: 'home',
        properties: {'input_method': inputMethod.wireValue},
      );
      _recordPlayStepOnce(
        'sustain_enabled',
        properties: {'input_method': inputMethod.wireValue},
      );
    }
  }

  /// Tracks octave shift controls with input method (`keyboard` vs `touch`).
  void onOctaveAdjusted({
    required int delta,
    required int newOffset,
    required InputMethod inputMethod,
  }) {
    if (_disposed) return;
    final t = _resolvedTelemetry;
    t?.recordInteraction(
      'home.octave.adjust',
      inputMethod: inputMethod,
      attributes: {
        'direction': delta >= 0 ? 'up' : 'down',
        'offset': newOffset,
      },
    );
    t?.trackFeature(
      'octave_shift',
      category: 'instrument',
      screen: 'home',
      properties: {'input_method': inputMethod.wireValue},
    );
    _recordPlayStepOnce(
      'octave_adjusted',
      properties: {'input_method': inputMethod.wireValue},
    );
  }

  /// Tracks resetting the octave offset back to 0 (`action.is_undo` when non-zero).
  void onOctaveReset({
    required int previousOffset,
    required InputMethod inputMethod,
  }) {
    if (_disposed) return;
    _resolvedTelemetry?.recordInteraction(
      'home.octave.reset',
      inputMethod: inputMethod,
      isUndo: previousOffset != 0,
      attributes: {'had_offset': previousOffset != 0},
    );
  }

  /// Tracks velocity adjustments from hardware keyboard shortcuts.
  void onVelocityAdjusted({
    required int delta,
    required InputMethod inputMethod,
  }) {
    if (_disposed) return;
    _resolvedTelemetry?.recordInteraction(
      'home.velocity.adjust',
      inputMethod: inputMethod,
      attributes: {'direction': delta >= 0 ? 'up' : 'down'},
    );
  }

  /// Tracks toggling split keyboard layout mode.
  void onSplitKeyboardToggled(bool enabled) {
    if (_disposed) return;
    final t = _resolvedTelemetry;
    t?.recordInteraction(
      'home.split_keyboard.toggle',
      inputMethod: InputMethod.touch,
      attributes: {'enabled': enabled},
    );
    if (enabled) {
      _usedSplitKeyboard = true;
      t?.trackFeature(
        'split_keyboard',
        category: 'layout',
        screen: 'home',
      );
      _recordPlayStepOnce('split_keyboard_enabled');
    }
  }

  /// Completes or abandons active workflows cleanly when leaving Home.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final t = _resolvedTelemetry;
    if (t == null) return;

    final playId = _playWorkflowId;
    if (playId != null) {
      final props = {
        'note_count_bucket': PianoAnalytics.countBucket(_noteCount),
        'used_keyboard': _usedKeyboard,
        'used_touch': _usedTouch,
        'used_sustain': _usedSustain,
        'used_split_keyboard': _usedSplitKeyboard,
      };
      if (_noteCount >= 3) {
        t.completeWorkflow(playId, properties: props);
      } else {
        t.abandonWorkflow(
          playId,
          reason: 'short_session',
          lastStep: _lastPlayStep,
          properties: props,
        );
      }
      _playWorkflowId = null;
    }

    final chordId = _chordWorkflowId;
    if (chordId != null && !_chordWorkflowCompleted) {
      t.abandonWorkflow(
        chordId,
        reason: 'session_ended',
        lastStep: _lastChordStep,
        properties: {'distinct_chords': _distinctChords.length},
      );
      _chordWorkflowId = null;
    }
  }
}
