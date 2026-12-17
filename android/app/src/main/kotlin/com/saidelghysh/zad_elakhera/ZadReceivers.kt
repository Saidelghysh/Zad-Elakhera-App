package com.saidelghysh.zad_elakhera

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

class ZadWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) updateWidget(context, manager, id)
    }
    companion object {
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, ZadWidgetProvider::class.java))
            for (id in ids) updateWidget(context, manager, id)
        }
        private fun updateWidget(context: Context, manager: AppWidgetManager, id: Int) {
            val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val name = prefs.getString("flutter.widget_next_name", "الصلاة القادمة") ?: "الصلاة القادمة"
            val time = prefs.getString("flutter.widget_next_time", "--:--") ?: "--:--"
            val views = RemoteViews(context.packageName, R.layout.zad_widget)
            views.setTextViewText(R.id.zad_widget_next, name)
            views.setTextViewText(R.id.zad_widget_time, time)
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            if (launch != null) {
                val pi = PendingIntent.getActivity(
                    context, 0, launch,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                views.setOnClickPendingIntent(R.id.zad_widget_root, pi)
            }
            manager.updateAppWidget(id, views)
        }
    }
}

// Handles silent-prayer windows and Fajr-call alarms scheduled from Dart.
class ZadAlarmReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val audio = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
        when (intent.action) {
            "com.saidelghysh.zad_elakhera.SILENT_ON" -> {
                val prefs = context.getSharedPreferences("zad_native", Context.MODE_PRIVATE)
                prefs.edit().putInt("saved_ringer", audio.ringerMode).apply()
                try { audio.ringerMode = AudioManager.RINGER_MODE_VIBRATE } catch (_: Exception) {}
            }
            "com.saidelghysh.zad_elakhera.SILENT_OFF" -> {
                val prefs = context.getSharedPreferences("zad_native", Context.MODE_PRIVATE)
                val saved = prefs.getInt("saved_ringer", AudioManager.RINGER_MODE_NORMAL)
                try { audio.ringerMode = saved } catch (_: Exception) {}
            }
            "com.saidelghysh.zad_elakhera.FAJR_CALLS" -> {
                // Best-effort: try to start the first call; Android may block
                // background activity starts, so always also post a
                // high-priority notification that opens the app to run the
                // sequential list with user confirmation.
                val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                val raw = prefs.getString("flutter.fajr_calls_list", null)
                var firstNumber: String? = null
                if (raw != null) {
                    // SharedPreferences string-list is stored as JSON-ish by
                    // the plugin; extract the first phone-like token safely.
                    val match = Regex("[+0-9][0-9\\s-]{6,}").find(raw)
                    firstNumber = match?.value?.replace(" ", "")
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
        val pi = if (launch != null) PendingIntent.getActivity(
            context, 7701, launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        ) else null
        val notification = NotificationCompat.Builder(context, "fajr_calls")
            .setSmallIcon(R.mipmap.ic_launcher_zad)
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
