/// Web/unknown-platform fallback. Web has no cellular radio, so auto-download
/// is always allowed there.
Future<bool> hasWifiConnection() async => true;
