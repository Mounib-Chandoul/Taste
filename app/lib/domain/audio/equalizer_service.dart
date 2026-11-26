import 'package:just_audio/just_audio.dart';

/// Saved EQ curve. Gains are in dB, one per band (interpolated to whatever the
/// device actually exposes), plus the loudness enhancer's target gain.
class EqualizerSettings {
  const EqualizerSettings({
    required this.gains,
    required this.boostDb,
  });

  final List<double> gains;
  final double boostDb;
}

/// Optional capability implemented by the real player on Android.
///
/// The UI checks `audio is EqualizerService` instead of casting to a concrete
/// player, so the mock/desktop players simply don't offer the control.
abstract class EqualizerService {
  bool get equalizerAvailable;

  /// Whether the native effects are currently in the audio graph.
  bool get equalizerEnabled;

  /// Turns the native effects on/off without discarding the saved curve.
  Future<void> setEqualizerEnabled(bool enabled);

  /// Exposed for the loudness fader; null on platforms without effects.
  AndroidLoudnessEnhancer? get loudnessEnhancer;

  /// null when the platform has no native equalizer (web/Windows).
  Future<AndroidEqualizerParameters?> equalizerParameters();

  Future<EqualizerSettings?> loadEqualizer();

  Future<void> saveEqualizer({
    required List<double> gains,
    required double boostDb,
  });
}
