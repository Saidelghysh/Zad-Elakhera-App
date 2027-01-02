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
        // Re-arm the refresh alarm every time we render, whatever woke us
        // (launcher period, prayer alarm, boot, app update, app open).
        try { scheduleNextRefresh(context) } catch (_: Exception) {}
    }

    // One prayer from the 31-day schedule Dart writes to
    // 'flutter.widget_schedule': epoch|name|displayTime|six display times.
    private data class Entry(val at: Long, val name: String, val time: String, val six: List<String>)

    private fun scheduleEntries(context: Context): List<Entry> {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val raw = prefs.getString("flutter.widget_schedule", "") ?: ""
        return raw.split("\n").mapNotNull { line ->
            val p = line.split("|")
            if (p.size != 4) null
            else {
                val at = p[0].toLongOrNull() ?: return@mapNotNull null
                Entry(at, p[1], p[2], p[3].split(","))
            }
        }
    }

    // The prayer the widget should show now: the first scheduled prayer
    // that has not passed (kept for 45s after its time so the widget can
    // say "حان وقت الصلاة", then the refresh alarm flips it). Falls back
    // to recomputing from the stored six display times for installs that
    // have not opened the app since this update.
    private fun nextEntry(context: Context): Entry? {
        val now = System.currentTimeMillis()
        scheduleEntries(context).firstOrNull { it.at > now - 45_000 }?.let { return it }
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val six = (prefs.getString("flutter.widget_times", "") ?: "").split(" • ")
        if (six.size != 6) return null
        val names = listOf("الفجر", "الظهر", "العصر", "المغرب", "العشاء")
        val idx = listOf(0, 2, 3, 4, 5)
        for (dayOffset in 0..1) {
            for (i in names.indices) {
                val at = epochForDisplay(six[idx[i]], dayOffset) ?: continue
                if (at > now - 45_000) return Entry(at, names[i], six[idx[i]], six)
            }
        }
        return null
    }

    private fun epochForDisplay(time: String, dayOffset: Int): Long? {
        return try {
            val parts = time.trim().split(" ")
            val hm = parts[0].split(":")
            var hour = hm[0].toInt()
            val minute = hm[1].toInt()
            if (parts.size > 1) {
                if (parts[1].startsWith("م") && hour < 12) hour += 12
                if (parts[1].startsWith("ص") && hour == 12) hour = 0
            }
            val cal = java.util.Calendar.getInstance()
            cal.add(java.util.Calendar.DAY_OF_YEAR, dayOffset)
            cal.set(java.util.Calendar.HOUR_OF_DAY, hour)
            cal.set(java.util.Calendar.MINUTE, minute)
            cal.set(java.util.Calendar.SECOND, 0)
            cal.set(java.util.Calendar.MILLISECOND, 0)
            cal.timeInMillis
        } catch (_: Exception) {
            null
        }
    }

    // Wake up just after the shown prayer passes (to roll to the next
    // one) and at least every 15 minutes (to keep "متبقي" honest). The
    // receiver re-renders all three widgets and re-arms this alarm, so
    // the chain survives without the app ever opening.
    fun scheduleNextRefresh(context: Context) {
        val now = System.currentTimeMillis()
        val flip = nextEntry(context)?.at?.plus(50_000) ?: (now + 15 * 60_000)
        val quarter = (now / (15 * 60_000) + 1) * 15 * 60_000 + 5_000
        var at = minOf(flip, quarter)
        if (at <= now + 20_000) at = now + 60_000
        ZadNativeAlarms.scheduleAlarm(
            context, ZadNativeAlarms.ACTION_WIDGET_REFRESH, 8500, at
        )
    }

    fun update(context: Context, manager: AppWidgetManager, id: Int, kind: Int) {
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val entry = nextEntry(context)
        val name = entry?.name
            ?: prefs.getString("flutter.widget_next_name", "الصلاة القادمة") ?: "الصلاة القادمة"
        val time = entry?.time
            ?: prefs.getString("flutter.widget_next_time", "--:--") ?: "--:--"
        val remaining = if (entry != null) remainingText(entry.at) else remainingText(time)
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
                val times = entry?.six
                    ?: (prefs.getString("flutter.widget_times", "") ?: "").split(" • ")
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

    // "متبقي ساعة و12 دقيقة" from the prayer's real epoch.
    private fun remainingText(atMillis: Long): String {
        val diff = (atMillis - System.currentTimeMillis()) / 60000
        if (diff <= 0) return "حان وقت الصلاة"
        val h = diff / 60
        val m = diff % 60
        return when {
            h == 0L -> "متبقي $m دقيقة"
            m == 0L -> "متبقي $h ساعة"
            else -> "متبقي $h ساعة و$m دقيقة"
        }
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
        ZadWidgets.updateAll(context)
    }
    override fun onEnabled(context: Context) {
        ZadWidgets.updateAll(context)
    }
    companion object {
        fun updateAll(context: Context) = ZadWidgets.updateAll(context)
    }
}

class ZadWidgetCompactProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ZadWidgets.updateAll(context)
    }
    override fun onEnabled(context: Context) {
        ZadWidgets.updateAll(context)
    }
}

class ZadWidgetKhatmaProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        ZadWidgets.updateAll(context)
    }
    override fun onEnabled(context: Context) {
        ZadWidgets.updateAll(context)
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
    const val ACTION_WIDGET_REFRESH = "com.saidelghysh.zad_elakhera.WIDGET_REFRESH"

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
        // Widgets + their refresh alarm also die on reboot/app update.
        try { ZadWidgets.updateAll(context) } catch (_: Exception) {}
    }
}

// Handles silent-prayer windows and Fajr-call alarms scheduled from Dart.
class ZadAlarmReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ZadNativeAlarms.ACTION_WIDGET_REFRESH) {
            // Prayer passed (or 15-minute tick): roll every widget to the
            // next prayer and re-arm the following refresh.
            try { ZadWidgets.updateAll(context) } catch (_: Exception) {}
            return
        }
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
