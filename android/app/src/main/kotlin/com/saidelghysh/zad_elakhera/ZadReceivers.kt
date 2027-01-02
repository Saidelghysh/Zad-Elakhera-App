package com.saidelghysh.zad_elakhera

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import org.json.JSONArray

// Three home-screen widgets, all emerald-gold like the approved design
// board panel 1: large (next prayer + six times + Cairo radio), compact
// (next prayer + radio) and Khatma (real progress from the saved Mushaf
// page + radio). Data comes from FlutterSharedPreferences written by the
// app; tapping a widget opens the app.
object ZadWidgets {
    const val LARGE = 0
    const val COMPACT = 1
    const val KHATMA = 2

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        val kinds = listOf(
            ZadWidgetProvider::class.java to LARGE,
            ZadWidgetCompactProvider::class.java to COMPACT,
            ZadWidgetKhatmaProvider::class.java to KHATMA
        )
        for ((cls, kind) in kinds) {
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            for (id in ids) update(context, manager, id, kind)
        }
    }

    fun update(context: Context, manager: AppWidgetManager, id: Int, kind: Int) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val name = prefs.getString("flutter.widget_next_name", "الصلاة القادمة") ?: "الصلاة القادمة"
        val time = prefs.getString("flutter.widget_next_time", "--:--") ?: "--:--"
        val remaining = remainingText(time)
        val layout = when (kind) {
            COMPACT -> R.layout.zad_widget_compact
            KHATMA -> R.layout.zad_widget_khatma
            else -> R.layout.zad_widget
        }
        val views = RemoteViews(context.packageName, layout)
        when (kind) {
            LARGE -> {
                views.setTextViewText(R.id.zad_widget_next, name)
                views.setTextViewText(R.id.zad_widget_time, time)
                views.setTextViewText(R.id.zad_widget_remaining, remaining)
                val times = (prefs.getString("flutter.widget_times", "") ?: "").split(" • ")
                val names = listOf("الفجر", "الشروق", "الظهر", "العصر", "المغرب", "العشاء")
                val chips = listOf(
                    R.id.zad_widget_chip0, R.id.zad_widget_chip1, R.id.zad_widget_chip2,
                    R.id.zad_widget_chip3, R.id.zad_widget_chip4, R.id.zad_widget_chip5
                )
                val nameIds = listOf(
                    R.id.zad_widget_n0, R.id.zad_widget_n1, R.id.zad_widget_n2,
                    R.id.zad_widget_n3, R.id.zad_widget_n4, R.id.zad_widget_n5
                )
                val timeIds = listOf(
                    R.id.zad_widget_t0, R.id.zad_widget_t1, R.id.zad_widget_t2,
                    R.id.zad_widget_t3, R.id.zad_widget_t4, R.id.zad_widget_t5
                )
                for (i in names.indices) {
                    views.setTextViewText(timeIds[i], times.getOrNull(i) ?: "--:--")
                    if (names[i] == name) {
                        views.setInt(chips[i], "setBackgroundResource", R.drawable.zad_widget_chip_active)
                        views.setTextColor(nameIds[i], 0xFF04231A.toInt())
                        views.setTextColor(timeIds[i], 0xFF04231A.toInt())
                    }
                }
            }
            COMPACT -> {
                views.setTextViewText(R.id.zad_widget_compact_next, name)
                views.setTextViewText(R.id.zad_widget_compact_time, time)
                views.setTextViewText(R.id.zad_widget_compact_remaining, remaining)
            }
            KHATMA -> {
                val page = try {
                    prefs.getLong("flutter.last_mushaf_page", 1L).toInt()
                } catch (_: Exception) {
                    try { prefs.getInt("flutter.last_mushaf_page", 1) } catch (_: Exception) { 1 }
                }.coerceIn(1, 604)
                val percent = (page * 100) / 604
                val juz = (((page - 1) * 30) / 604 + 1).coerceIn(1, 30)
                views.setTextViewText(R.id.zad_widget_khatma_percent, "$percent٪")
                views.setTextViewText(R.id.zad_widget_khatma_page, "الصفحة $page من 604")
                views.setTextViewText(R.id.zad_widget_khatma_juz, "الجزء $juz من 30")
                views.setTextViewText(
                    R.id.zad_widget_khatma_next,
                    if (time == "--:--") "" else "الصلاة القادمة: $name $time"
                )
            }
        }
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        if (launch != null) {
            val pi = PendingIntent.getActivity(
                context, kind, launch,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            val rootId = when (kind) {
                COMPACT -> R.id.zad_widget_compact_root
                KHATMA -> R.id.zad_widget_khatma_root
                else -> R.id.zad_widget_root
            }
            val radioId = when (kind) {
                COMPACT -> R.id.zad_widget_compact_radio
                KHATMA -> R.id.zad_widget_khatma_radio
                else -> R.id.zad_widget_radio
            }
            views.setOnClickPendingIntent(rootId, pi)
            views.setOnClickPendingIntent(radioId, pi)
        }
        manager.updateAppWidget(id, views)
    }

    // "متبقي ساعة و12 دقيقة" from the stored display time (24h or ص/م).
    private fun remainingText(time: String): String {
        return try {
            val parts = time.trim().split(" ")
            val hm = parts[0].split(":")
            var hour = hm[0].toInt()
            val minute = hm[1].toInt()
            if (parts.size > 1) {
                if (parts[1].startsWith("م") && hour < 12) hour += 12
                if (parts[1].startsWith("ص") && hour == 12) hour = 0
            }
            val now = java.util.Calendar.getInstance()
            val target = java.util.Calendar.getInstance()
            target.set(java.util.Calendar.HOUR_OF_DAY, hour)
            target.set(java.util.Calendar.MINUTE, minute)
            target.set(java.util.Calendar.SECOND, 0)
            var diff = (target.timeInMillis - now.timeInMillis) / 60000
            if (diff < 0) diff += 24 * 60
            val h = diff / 60
            val m = diff % 60
            when {
                diff == 0L -> "حان وقت الصلاة"
                h == 0L -> "متبقي $m دقيقة"
                m == 0L -> "متبقي $h ساعة"
                else -> "متبقي $h ساعة و$m دقيقة"
            }
        } catch (_: Exception) {
            ""
        }
    }
}

class ZadWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) ZadWidgets.update(context, manager, id, ZadWidgets.LARGE)
    }
    companion object {
        fun updateAll(context: Context) = ZadWidgets.updateAll(context)
    }
}

class ZadWidgetCompactProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) ZadWidgets.update(context, manager, id, ZadWidgets.COMPACT)
    }
}

class ZadWidgetKhatmaProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) ZadWidgets.update(context, manager, id, ZadWidgets.KHATMA)
    }
}

// Native alarm scheduling shared by MainActivity (from Dart) and the boot
// receiver. Windows/times are persisted so silent-prayer windows and Fajr
// calls survive reboot and app updates; Android clears AlarmManager alarms
// on reboot, and the flutter_local_notifications boot receiver only restores
// notification alarms, not these native ones.
object ZadNativeAlarms {
    private const val PREFS = "zad_native"
    const val ACTION_SILENT_ON = "com.saidelghysh.zad_elakhera.SILENT_ON"
    const val ACTION_SILENT_OFF = "com.saidelghysh.zad_elakhera.SILENT_OFF"
    const val ACTION_FAJR_CALLS = "com.saidelghysh.zad_elakhera.FAJR_CALLS"

    fun alarmPending(context: Context, action: String, code: Int): PendingIntent {
        val intent = Intent(context, ZadAlarmReceiver::class.java).setAction(action)
        return PendingIntent.getBroadcast(
            context, code, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    fun scheduleAlarm(context: Context, action: String, code: Int, atMillis: Long) {
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pending = alarmPending(context, action, code)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && !manager.canScheduleExactAlarms()) {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pending)
            } else {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pending)
            }
        } catch (_: Exception) {
            try {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMillis, pending)
            } catch (_: Exception) {}
        }
    }

    fun scheduleSilentWindows(
        context: Context,
        windows: List<Pair<Long, Long>>,
        persist: Boolean = true
    ) {
        if (persist) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("silent_windows", windows.joinToString(",") { "${it.first}:${it.second}" })
                .apply()
        }
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (code in 8000 until 8300) {
            try { manager.cancel(alarmPending(context, ACTION_SILENT_ON, code)) } catch (_: Exception) {}
            try { manager.cancel(alarmPending(context, ACTION_SILENT_OFF, code)) } catch (_: Exception) {}
        }
        var code = 8000
        for (window in windows.take(100)) {
            if (window.first > System.currentTimeMillis()) {
                scheduleAlarm(context, ACTION_SILENT_ON, code, window.first)
            }
            if (window.second > System.currentTimeMillis()) {
                scheduleAlarm(context, ACTION_SILENT_OFF, code + 150, window.second)
            }
            code++
        }
    }

    fun scheduleFajrCalls(context: Context, times: List<Long>, persist: Boolean = true) {
        if (persist) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("fajr_call_times", times.joinToString(","))
                .apply()
        }
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        for (code in 8400 until 8440) {
            try { manager.cancel(alarmPending(context, ACTION_FAJR_CALLS, code)) } catch (_: Exception) {}
        }
        var code = 8400
        for (at in times.take(30)) {
            if (at > System.currentTimeMillis()) {
                scheduleAlarm(context, ACTION_FAJR_CALLS, code, at)
            }
            code++
        }
    }

    // Re-arm future native alarms from persisted state (boot, app update,
    // or an app open that skips the full reschedule).
    fun restore(context: Context) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val windows = (prefs.getString("silent_windows", "") ?: "")
            .split(",").mapNotNull { entry ->
                val parts = entry.split(":")
                if (parts.size != 2) null
                else {
                    val start = parts[0].toLongOrNull()
                    val end = parts[1].toLongOrNull()
                    if (start == null || end == null || end <= now) null else start to end
                }
            }
        if (windows.isNotEmpty()) scheduleSilentWindows(context, windows, persist = false)
        val times = (prefs.getString("fajr_call_times", "") ?: "")
            .split(",").mapNotNull { it.toLongOrNull() }.filter { it > now }
        if (times.isNotEmpty()) scheduleFajrCalls(context, times, persist = false)
    }
}

// Restores native silent/Fajr alarms after reboot or app update.
class ZadBootReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        try { ZadNativeAlarms.restore(context) } catch (_: Exception) {}
    }
}

// Handles silent-prayer windows and Fajr-call alarms scheduled from Dart.
class ZadAlarmReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        when (intent.action) {
            ZadNativeAlarms.ACTION_SILENT_ON -> {
                // Changing ringer mode needs Do Not Disturb policy access on
                // Android 6+; without it the call throws and nothing happens.
                // Check first so we never save a ringer state we did not set.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    val manager = context.getSystemService(Context.NOTIFICATION_SERVICE)
                        as NotificationManager
                    if (!manager.isNotificationPolicyAccessGranted) return
                }
                val prefs = context.getSharedPreferences("zad_native", Context.MODE_PRIVATE)
                // Overlapping windows: keep the ringer mode from before the
                // first window, not the vibrate mode we set ourselves.
                if (!prefs.getBoolean("silent_window_active", false)) {
                    prefs.edit()
                        .putInt("saved_ringer", audio.ringerMode)
                        .putBoolean("silent_window_active", true)
                        .apply()
                }
                try { audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE } catch (_: Exception) {}
            }
            ZadNativeAlarms.ACTION_SILENT_OFF -> {
                val prefs = context.getSharedPreferences("zad_native", Context.MODE_PRIVATE)
                if (!prefs.getBoolean("silent_window_active", false)) return
                val saved = prefs.getInt("saved_ringer", AudioManager.RINGER_MODE_NORMAL)
                prefs.edit().putBoolean("silent_window_active", false).apply()
                // Only restore if the phone is still in the vibrate mode we
                // set; if the user changed ringer mode during the window,
                // their choice wins.
                if (audio.ringerMode == AudioManager.RINGER_MODE_VIBRATE) {
                    try { audio.ringerMode = saved } catch (_: Exception) {}
                }
            }
            ZadNativeAlarms.ACTION_FAJR_CALLS -> {
                // Best-effort: try to start the first call; Android may block
                // background activity starts, so always also post a
                // high-priority notification that opens the app to run the
                // sequential list with user confirmation.
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val raw = prefs.getString("flutter.fajr_calls_list", null)
                var firstNumber: String? = null
                if (raw != null) {
                    // shared_preferences stores a StringList as a JSON array
                    // of "name|number" entries. Parse it properly and take
                    // the number after the last '|' so digits inside a
                    // contact name can never be dialled.
                    try {
                        val entries = JSONArray(raw)
                        if (entries.length() > 0) {
                            val entry = entries.optString(0)
                            val numberPart = entry.substringAfterLast('|', "")
                            val cleaned = numberPart.filter { it.isDigit() || it == '+' }
                            if (cleaned.count { it.isDigit() } >= 7) firstNumber = cleaned
                        }
                    } catch (_: Exception) { /* notification fallback still posted */ }
                }
                notifyFajr(context)
                if (firstNumber != null) {
                    try {
                        val call = Intent(Intent.ACTION_CALL, Uri.parse("tel:$firstNumber"))
                        call.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        context.startActivity(call)
                    } catch (_: Exception) { /* notification fallback already posted */ }
                }
            }
        }
    }
    private fun notifyFajr(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel("fajr_calls", "قائمة الفجر", NotificationManager.IMPORTANCE_HIGH)
            )
        }
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
        // Tapping the notification must start the sequential Fajr list in
        // the app, not just open the home screen: MainActivity records this
        // extra and Dart consumes it on launch/resume.
        launch?.putExtra("zad_fajr_calls", true)
        val pi = if (launch != null) PendingIntent.getActivity(
            context, 7701, launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        ) else null
        val notification = NotificationCompat.Builder(context, "fajr_calls")
            .setSmallIcon(R.drawable.ic_stat_zad)
            .setContentTitle("قائمة الفجر")
            .setContentText("حان وقت الاتصال بقائمة الفجر — اضغط لبدء المكالمات بالترتيب")
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        try { manager.notify(7701, notification) } catch (_: Exception) {}
    }
}
