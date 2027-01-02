package com.saidelghysh.zad_elakhera

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.ContactsContract
import android.provider.Settings
import android.telecom.TelecomManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private var pendingContactResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        recordFajrCallsExtra(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        recordFajrCallsExtra(intent)
    }

    // Fajr notification tap: Dart consumes this flag on launch/resume and
    // runs the sequential call list with user confirmation.
    private fun recordFajrCallsExtra(intent: Intent?) {
        if (intent?.getBooleanExtra("zad_fajr_calls", false) == true) {
            getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .edit().putBoolean("flutter.zad_fajr_calls_pending", true).apply()
            intent.removeExtra("zad_fajr_calls")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zad/settings")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestPinWidget" -> result.success(requestPinWidget())
                    "pickContact" -> pickContact(result)
                    "callNumber" -> {
                        val number = call.argument<String>("number") ?: ""
                        val sim = call.argument<Int>("sim") ?: 1
                        result.success(callNumber(number, sim))
                    }
                    "ringerMode" -> {
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        result.success(audio.ringerMode)
                    }
                    "setAlarmVolume" -> {
                        val level = call.argument<Int>("level") ?: 10
                        val audio = getSystemService(Context.AUDIO_SERVICE) as AudioManager
                        val max = audio.getStreamMaxVolume(AudioManager.STREAM_ALARM)
                        val target = (max * level.coerceIn(0, 10) / 10.0).toInt()
                        try {
                            audio.setStreamVolume(AudioManager.STREAM_ALARM, target, 0)
                        } catch (_: Exception) {}
                        result.success(null)
                    }
                    "scheduleSilentWindows" -> {
                        @Suppress("UNCHECKED_CAST")
                        val windows = call.argument<List<Map<String, Any>>>("windows") ?: emptyList()
                        scheduleSilentWindows(windows)
                        result.success(null)
                    }
                    "scheduleFajrCalls" -> {
                        val times = call.argument<List<Any>>("times") ?: emptyList()
                        scheduleFajrCalls(times.mapNotNull { (it as? Number)?.toLong() })
                        result.success(null)
                    }
                    "openSettings" -> {
                        openSettings(call.argument<String>("which") ?: "app")
                        result.success(null)
                    }
                    "restoreNativeAlarms" -> {
                        try { ZadNativeAlarms.restore(this) } catch (_: Exception) {}
                        result.success(null)
                    }
                    "contentUriExists" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        result.success(contentUriExists(uri))
                    }
                    "permissionStatus" -> result.success(permissionStatus())
                    "canInstallPackages" -> result.success(canInstallPackages())
                    "updateWidget" -> {
                        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                        prefs.edit()
                            .putString("flutter.widget_next_name", call.argument<String>("name") ?: "")
                            .putString("flutter.widget_next_time", call.argument<String>("time") ?: "")
                            .apply()
                        ZadWidgetProvider.updateAll(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun requestPinWidget(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val manager = AppWidgetManager.getInstance(this)
        if (!manager.isRequestPinAppWidgetSupported) return false
        return try {
            manager.requestPinAppWidget(
                ComponentName(this, ZadWidgetProvider::class.java), null, null
            )
        } catch (_: Exception) { false }
    }

    private fun pickContact(result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CONTACTS)
            != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.READ_CONTACTS), 4101
            )
        }
        pendingContactResult = result
        val intent = Intent(
            Intent.ACTION_PICK,
            ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        )
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, 4102)
        } catch (_: Exception) {
            pendingContactResult = null
            result.success(null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 4102) return
        val result = pendingContactResult ?: return
        pendingContactResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        var name = ""
        var number = ""
        try {
            contentResolver.query(
                uri,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                ),
                null, null, null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    name = cursor.getString(0) ?: ""
                    number = cursor.getString(1) ?: ""
                }
            }
        } catch (_: Exception) {}
        if (number.isEmpty()) result.success(null)
        else result.success(mapOf("name" to name, "number" to number))
    }

    private fun callNumber(number: String, sim: Int): Boolean {
        if (number.isBlank()) return false
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE)
            != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(
                this, arrayOf(Manifest.permission.CALL_PHONE), 4103
            )
            // Fall back to dialer so the user can confirm this call now.
            return try {
                startActivity(Intent(Intent.ACTION_DIAL, Uri.parse("tel:$number")))
                true
            } catch (_: Exception) { false }
        }
        val intent = Intent(Intent.ACTION_CALL, Uri.parse("tel:$number"))
        // Best-effort SIM selection: pick the call-capable phone account for
        // the requested slot when Android exposes it.
        try {
            val telecom = getSystemService(Context.TELECOM_SERVICE) as TelecomManager
            val accounts = telecom.callCapablePhoneAccounts
            val index = (sim - 1).coerceIn(0, maxOf(0, accounts.size - 1))
            if (accounts.isNotEmpty()) {
                intent.putExtra(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, accounts[index])
            }
        } catch (_: Exception) {}
        return try {
            startActivity(intent)
            true
        } catch (_: Exception) { false }
    }

    private fun scheduleSilentWindows(windows: List<Map<String, Any>>) {
        val pairs = windows.mapNotNull { window ->
            val start = (window["start"] as? Number)?.toLong()
            val end = (window["end"] as? Number)?.toLong()
            if (start == null || end == null) null else start to end
        }
        ZadNativeAlarms.scheduleSilentWindows(this, pairs)
    }

    private fun scheduleFajrCalls(times: List<Long>) {
        ZadNativeAlarms.scheduleFajrCalls(this, times)
    }

    // A cached MediaStore content:// notification sound can be deleted by
    // the user (e.g. cleaning Music/ZadAlAkhira); Dart verifies it before
    // reusing it so the adhan never arrives silent on a stale URI.
    private fun contentUriExists(uri: String): Boolean {
        if (uri.isBlank()) return false
        return try {
            contentResolver.openAssetFileDescriptor(Uri.parse(uri), "r")?.use { true } ?: false
        } catch (_: Exception) { false }
    }

    private fun openSettings(which: String) {
        val intent = when (which) {
            "notifications" -> Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            "exactAlarm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                    .setData(Uri.parse("package:$packageName"))
            } else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.parse("package:$packageName"))
            "battery" -> Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
            "dnd" -> Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)
            "install" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                    .setData(Uri.parse("package:$packageName"))
            } else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.parse("package:$packageName"))
            else -> Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.parse("package:$packageName"))
        }
        try { startActivity(intent) } catch (_: Exception) {}
    }

    private fun canInstallPackages(): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            packageManager.canRequestPackageInstalls()

    private fun permissionStatus(): Map<String, Boolean> {
        fun granted(permission: String) =
            ContextCompat.checkSelfPermission(this, permission) == PackageManager.PERMISSION_GRANTED
        val alarm = getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        return mapOf(
            "notifications" to (Build.VERSION.SDK_INT < 33 || granted(Manifest.permission.POST_NOTIFICATIONS)),
            "exactAlarm" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarm.canScheduleExactAlarms()),
            "location" to (granted(Manifest.permission.ACCESS_FINE_LOCATION) ||
                granted(Manifest.permission.ACCESS_COARSE_LOCATION)),
            "contacts" to granted(Manifest.permission.READ_CONTACTS),
            "calls" to granted(Manifest.permission.CALL_PHONE),
            "battery" to power.isIgnoringBatteryOptimizations(packageName),
            "dnd" to (Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
                (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                    .isNotificationPolicyAccessGranted)
        )
    }
}
