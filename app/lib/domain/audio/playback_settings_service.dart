/// Optional playback controls exposed by the real player (Settings panel).
/// The mock/desktop player simply does not implement this interface.
abstract class PlaybackSettingsService {
  double get playbackSpeed;

  Future<void> setPlaybackSpeed(double speed);
}
