import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted sleep-timer deadline plus the Android alarm that can pause media
/// even when Flutter is not running.
class SleepAlarmService {
  static const deadlineKey = 'musiclab.sleep.deadline';
  static const _channel = MethodChannel('com.salty.musiclab/sleep_alarm');

  Future<DateTime?> loadDeadline() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ms = prefs.getInt(deadlineKey);
      if (ms == null) return null;
      return DateTime.fromMillisecondsSinceEpoch(ms);
    } catch (_) {
      return null;
    }
  }

  Future<void> schedule(DateTime deadline) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(deadlineKey, deadline.millisecondsSinceEpoch);
    } catch (_) {}

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod<bool>('schedule', {
          'deadline': deadline.millisecondsSinceEpoch,
        });
      } catch (_) {
        // The in-app timer still works even if the native alarm is unavailable.
      }
    }
  }

  Future<void> cancel() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(deadlineKey);
    } catch (_) {}

    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod<bool>('cancel');
      } catch (_) {}
    }
  }
}
