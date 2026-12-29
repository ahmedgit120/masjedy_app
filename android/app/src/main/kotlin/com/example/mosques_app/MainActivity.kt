package com.example.mosques_app

import android.app.AlarmManager
import android.hardware.GeomagneticField
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import com.example.mosques_app.widgets.BasePrayerWidgetProvider
import com.example.mosques_app.applock.AppLockManager
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private val TIME_CHANNEL   = "com.example.mosques_app/time_format"
    private val SYSTEM_CHANNEL = "com.example.mosques_app/system"
    private val WIDGET_CHANNEL = "com.example.mosques_app/home_widget"
    private val APP_LOCK_CHANNEL = "com.example.mosques_app/app_lock"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, TIME_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "is24HourFormat") {
                    val value = Settings.System.getString(
                        contentResolver,
                        Settings.System.TIME_12_24
                    )
                    result.success(value == "24")
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SYSTEM_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "canScheduleExactAlarms" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                            val am = getSystemService(Context.ALARM_SERVICE) as AlarmManager
                            result.success(am.canScheduleExactAlarms())
                        } else {
                            result.success(true)
                        }
                    }
                    "canUseFullScreenIntent" -> {
                        // Android 14+ (API 34) restricts
                        // USE_FULL_SCREEN_INTENT: only alarm/calling
                        // apps are auto-granted, others need a manual
                        // grant. Before 34 the declared permission is
                        // granted at install.
                        if (Build.VERSION.SDK_INT >= 34) {
                            val nm = getSystemService(Context.NOTIFICATION_SERVICE)
                                as NotificationManager
                            result.success(nm.canUseFullScreenIntent())
                        } else {
                            result.success(true)
                        }
                    }
                    "openFullScreenIntentSettings" -> {
                        // Deep link to the per-app full-screen-intent
                        // grant page (API 34+); fall back to the app
                        // details page if an OEM build lacks it.
                        try {
                            if (Build.VERSION.SDK_INT >= 34) {
                                val intent = Intent(
                                    Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT,
                                    Uri.parse("package:$packageName")
                                )
                                startActivity(intent)
                            } else {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                        Uri.parse("package:$packageName")
                                    )
                                )
                            }
                        } catch (e: Exception) {
                            try {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                        Uri.parse("package:$packageName")
                                    )
                                )
                            } catch (_: Exception) { /* ignore */ }
                        }
                        result.success(null)
                    }
                    "magneticDeclination" -> {
                        // Android compass headings are magnetic;
                        // the Qibla bearing is from true north.
                        // GeomagneticField (WMM) gives the local
                        // declination to add, east positive.
                        val lat = (call.argument<Number>("latitude"))?.toDouble()
                        val lng = (call.argument<Number>("longitude"))?.toDouble()
                        if (lat == null || lng == null) {
                            result.error("bad_args", "latitude/longitude required", null)
                        } else {
                            val field = GeomagneticField(
                                lat.toFloat(), lng.toFloat(), 0f,
                                System.currentTimeMillis()
                            )
                            result.success(field.declination.toDouble())
                        }
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        try {
                            val intent = Intent(
                                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                                Uri.parse("package:$packageName")
                            )
                            startActivity(intent)
                            result.success(null)
                        } catch (e: Exception) {
                            // Fallback: open general battery settings if specific intent fails
                            try {
                                startActivity(Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS))
                            } catch (_: Exception) { /* ignore */ }
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // Prayer-time app locking engine (see applock/AppLock.kt).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_LOCK_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(mapOf(
                        "platform" to "android",
                        "usageAccess" to AppLockManager.hasUsageAccess(this),
                        "overlay" to AppLockManager.canOverlay(this),
                        "screenTimeAuthorized" to false,
                        "selectedCount" to
                            AppLockManager.selectedPackages(this).size,
                        "lockActive" to AppLockManager.isLockActive(this),
                        "supported" to true,
                        "exactAlarm" to AppLockManager.canExactAlarm(this),
                        "testActive" to AppLockManager.isTestActive(this),
                        "lastError" to AppLockManager.lastError(this),
                    ))
                    "listApps" -> result.success(AppLockManager.listApps(this))
                    "openUsageAccessSettings" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                            )
                        } catch (_: Exception) { /* ignore */ }
                        result.success(null)
                    }
                    "openOverlaySettings" -> {
                        try {
                            startActivity(Intent(
                                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                Uri.parse("package:$packageName")
                            ))
                        } catch (_: Exception) { /* ignore */ }
                        result.success(null)
                    }
                    "syncSchedule" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val packages =
                            call.argument<List<String>>("selectedPackages")
                                ?: emptyList()
                        @Suppress("UNCHECKED_CAST")
                        val windows =
                            call.argument<List<Map<String, Any>>>("windows")
                                ?: emptyList()
                        val theme =
                            call.argument<String>("theme") ?: "classic"
                        @Suppress("UNCHECKED_CAST")
                        val prayerTimes =
                            call.argument<Map<String, String>>("prayerTimes")
                                ?: emptyMap()
                        val includedPrayers =
                            call.argument<List<String>>("includedPrayers")
                                ?: emptyList()
                        val durationMinutes =
                            call.argument<Number>("durationMinutes")
                                ?.toInt() ?: 15
                        val windowsProvided =
                            call.argument<Boolean>("windowsProvided") ?: true
                        val includedPrayersProvided =
                            call.argument<Boolean>(
                                "includedPrayersProvided"
                            ) ?: true
                        val prayerTimesProvided =
                            call.argument<Boolean>(
                                "prayerTimesProvided"
                            ) ?: prayerTimes.isNotEmpty()
                        AppLockManager.sync(
                            this, enabled, packages, windows,
                            theme, prayerTimes,
                            includedPrayers, durationMinutes,
                            windowsProvided,
                            includedPrayersProvided,
                            prayerTimesProvided,
                            // App language for the shield (AR/EN
                            // parity with the rich screen).
                            call.argument<String>("language"),
                        )
                        result.success(null)
                    }
                    "startTestLock" -> {
                        val minutes = call.argument<Number>("minutes")
                            ?.toInt() ?: 1
                        AppLockManager.startTestLock(this, minutes)
                        result.success(null)
                    }
                    "stopLock" -> {
                        AppLockManager.stopLock(this)
                        result.success(null)
                    }
                    "clearAll" -> {
                        // Delete-my-data (QA-C2): wipe native lock
                        // prefs, cancel both alarms, stop overlay.
                        result.success(AppLockManager.clearAll(this))
                    }
                    // Simplified flow parity with iOS (the Android
                    // overlay normally carries these buttons).
                    "prayed" -> {
                        AppLockManager.bypass(this, "prayed")
                        result.success(null)
                    }
                    "emergencyOpen" -> {
                        AppLockManager.bypass(this, "emergency")
                        result.success(null)
                    }
                    "remindLater" -> {
                        AppLockManager.snooze(this)
                        result.success(null)
                    }
                    "pendingLockScreen" ->
                        result.success(AppLockManager.consumePendingFlow(this))
                    "returnToPreviousApp" -> {
                        moveTaskToBack(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // Phase 9: Dart already wrote the payload to
        // FlutterSharedPreferences; just ask launchers to redraw
        // now instead of waiting for the 30-minute update period.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WIDGET_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update", "clear" -> {
                        BasePrayerWidgetProvider.requestUpdate(this)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
