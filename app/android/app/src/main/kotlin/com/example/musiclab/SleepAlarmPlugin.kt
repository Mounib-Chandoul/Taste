package com.example.musiclab

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Build
import android.view.KeyEvent
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

private object SleepAlarmStore {
    private const val FILE = "musiclab_sleep_alarm"
    private const val DEADLINE = "deadline"

    fun save(context: Context, deadline: Long) {
        prefs(context).edit().putLong(DEADLINE, deadline).apply()
    }

    fun read(context: Context): Long = prefs(context).getLong(DEADLINE, 0L)

    fun clear(context: Context) {
        prefs(context).edit().remove(DEADLINE).apply()
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
}

/** Android alarm + media-key bridge for the persisted sleep timer. */
class SleepAlarmPlugin(private val context: Context) {
    companion object {
        private const val CHANNEL = "com.salty.musiclab/sleep_alarm"
        private const val ACTION = "com.salty.musiclab.SLEEP_TIMER"
        private const val REQUEST_CODE = 4242

        fun register(flutterEngine: FlutterEngine, context: Context) {
            val plugin = SleepAlarmPlugin(context.applicationContext)
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler(plugin::onMethodCall)
        }

        private fun pendingIntent(context: Context): PendingIntent {
            val intent = Intent(context, SleepTimerReceiver::class.java)
            intent.action = ACTION
            val immutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
            return PendingIntent.getBroadcast(
                context,
                REQUEST_CODE,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or immutable,
            )
        }

        fun schedule(context: Context, deadline: Long) {
            SleepAlarmStore.save(context, deadline)
            val now = System.currentTimeMillis()
            if (deadline <= now) {
                triggerNow(context)
                return
            }

            val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = pendingIntent(context)
            try {
                when {
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        !manager.canScheduleExactAlarms() -> {
                        manager.setAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            deadline,
                            intent,
                        )
                    }

                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.M -> {
                        manager.setExactAndAllowWhileIdle(
                            AlarmManager.RTC_WAKEUP,
                            deadline,
                            intent,
                        )
                    }

                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.KITKAT -> {
                        manager.setExact(AlarmManager.RTC_WAKEUP, deadline, intent)
                    }

                    else -> {
                        manager.set(AlarmManager.RTC_WAKEUP, deadline, intent)
                    }
                }
            } catch (_: SecurityException) {
                // Exact alarms can be revoked by the user; fall back to inexact.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    manager.setAndAllowWhileIdle(
                        AlarmManager.RTC_WAKEUP,
                        deadline,
                        intent,
                    )
                } else {
                    manager.set(AlarmManager.RTC_WAKEUP, deadline, intent)
                }
            }
        }

        fun cancel(context: Context) {
            val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            manager.cancel(pendingIntent(context))
            SleepAlarmStore.clear(context)
        }

        fun triggerNow(context: Context) {
            val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
            audio.dispatchMediaKeyEvent(
                KeyEvent(KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_MEDIA_PAUSE),
            )
            audio.dispatchMediaKeyEvent(
                KeyEvent(KeyEvent.ACTION_UP, KeyEvent.KEYCODE_MEDIA_PAUSE),
            )
            SleepAlarmStore.clear(context)
        }

        fun rescheduleAfterBoot(context: Context) {
            val deadline = SleepAlarmStore.read(context)
            if (deadline <= 0L) return
            if (deadline <= System.currentTimeMillis()) {
                triggerNow(context)
            } else {
                schedule(context, deadline)
            }
        }
    }

    private fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "schedule" -> {
                val deadline = call.argument<Long>("deadline") ?: 0L
                schedule(context, deadline)
                result.success(true)
            }

            "cancel" -> {
                cancel(context)
                result.success(true)
            }

            else -> result.notImplemented()
        }
    }
}

class SleepTimerReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        SleepAlarmPlugin.triggerNow(context)
    }
}

class SleepBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == Intent.ACTION_LOCKED_BOOT_COMPLETED
        ) {
            SleepAlarmPlugin.rescheduleAfterBoot(context)
        }
    }
}
