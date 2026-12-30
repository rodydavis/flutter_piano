/// Canonical feature flag keys and compiled defaults for The Pocket Piano.
///
/// Kept in 1:1 parity with `config/flags.textproto` (verified by
/// `test/feature_flags_parity_test.dart`).
abstract final class PocketPianoFlag {
  /// Baseline kill-switch flag for real-time chord recognition display.
  static const String chordRecognition = 'chord_recognition';

  /// Baseline kill-switch flag for dual stacked keyboard mode.
  static const String splitKeyboard = 'split_keyboard';

  /// Experimental on-screen sustain pedal toggle for multi-note resonance.
  static const String expSustainPedal = 'exp_sustain_pedal';

  /// All registered flag keys.
  static const List<String> allKeys = [
    chordRecognition,
    splitKeyboard,
    expSustainPedal,
  ];

  /// Compiled default values mirroring `config/flags.textproto`.
  static const Map<String, Object> defaultMap = {
    chordRecognition: true,
    splitKeyboard: true,
    expSustainPedal: false,
  };
}
