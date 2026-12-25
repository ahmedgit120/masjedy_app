package com.example.mosques_app.applock

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.example.mosques_app.MainActivity
import org.json.JSONArray
import org.json.JSONObject
import java.util.Locale

/**
 * Prayer-time app locking (Android engine).
 *
 * The user chooses which installed apps lock; everything else
 * stays usable. During a lock window a foreground service polls
 * UsageStats for the foreground app and, if it is one the user
 * chose, shows a full-screen overlay. Masjedy itself, the dialer
 * and system UI are never locked. No content is ever read and the
 * selection never leaves the device.
 */
object AppLockManager {
    private const val PREFS = "masjedy_app_lock"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_PACKAGES = "packages"
    private const val KEY_WINDOWS = "windows"
    private const val KEY_ACTIVE_END = "active_end_ms"
    private const val KEY_ACTIVE_PRAYER = "active_prayer"
    private const val KEY_BYPASS_UNTIL = "bypass_until_ms"

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun hasUsageAccess(context: Context): Boolean {
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE)
            as UsageStatsManager
        val now = System.currentTimeMillis()
        // queryUsageStats returns empty without the grant.
        val stats = usm.queryUsageStats(
            UsageStatsManager.INTERVAL_DAILY, now - 60_000, now
        )
        return !stats.isNullOrEmpty()
    }

    fun canOverlay(context: Context): Boolean =
        Settings.canDrawOverlays(context)

    fun isLockActive(context: Context): Boolean =
        prefs(context).getLong(KEY_ACTIVE_END, 0L) > System.currentTimeMillis()

    /** All launchable installed apps except Masjedy and the dialer. */
    fun listApps(context: Context): List<Map<String, Any>> {
        val pm = context.packageManager
        val dialer = Intent(Intent.ACTION_DIAL).resolveActivity(pm)?.packageName
        val apps = pm.getInstalledApplications(0)
            .filter { app ->
                app.packageName != context.packageName &&
                    app.packageName != dialer &&
                    pm.getLaunchIntentForPackage(app.packageName) != null
            }
            .map { app ->
                mapOf<String, Any>(
                    "packageName" to app.packageName,
                    "label" to pm.getApplicationLabel(app).toString(),
                    "isSystem" to
                        (app.flags and ApplicationInfo.FLAG_SYSTEM != 0),
                )
            }
            .sortedBy { (it["label"] as String).lowercase() }
        return apps
    }

    /**
     * Stores settings + upcoming windows and (re)arms start/stop
     * alarms. A window already in progress starts immediately.
     */
    fun sync(
        context: Context,
        enabled: Boolean,
        packages: List<String>,
        windows: List<Map<String, Any>>,
    ) {
        val editor = prefs(context).edit()
        editor.putBoolean(KEY_ENABLED, enabled)
        editor.putString(KEY_PACKAGES, JSONArray(packages).toString())
        // Keep the stored windows when Dart syncs settings-only
        // (empty list from the settings screen); prayer-time sync
        // replaces them.
        if (windows.isNotEmpty() || !enabled) {
            editor.putString(KEY_WINDOWS, JSONArray(windows.map {
                JSONObject(it)
            }).toString())
        }
        editor.apply()
        reschedule(context)
    }

    fun selectedPackages(context: Context): Set<String> {
        val raw = prefs(context).getString(KEY_PACKAGES, "[]") ?: "[]"
        val array = JSONArray(raw)
        return (0 until array.length()).map { array.getString(it) }.toSet()
    }

    private fun storedWindows(context: Context): List<JSONObject> {
        val raw = prefs(context).getString(KEY_WINDOWS, "[]") ?: "[]"
        val array = JSONArray(raw)
        return (0 until array.length()).map { array.getJSONObject(it) }
    }

    fun reschedule(context: Context) {
        val now = System.currentTimeMillis()
        if (!prefs(context).getBoolean(KEY_ENABLED, false)) {
            stopLock(context)
            return
        }
        var nextStart: JSONObject? = null
        for (window in storedWindows(context)) {
            val start = window.optLong("startMs")
            val end = window.optLong("endMs")
            when {
                now in start until end -> {
                    startLock(context, end, window.optString("prayer"))
                    return
                }
                start > now && (nextStart == null ||
                    start < nextStart.optLong("startMs")) -> nextStart = window
            }
        }
        if (nextStart != null) {
            armAlarm(
                context,
                nextStart.optLong("startMs"),
                AppLockReceiver.ACTION_START,
                nextStart.optLong("endMs"),
                nextStart.optString("prayer"),
            )
        }
    }

    fun startTestLock(context: Context, minutes: Int) {
        val end = System.currentTimeMillis() + minutes.coerceIn(1, 60) * 60_000L
        startLock(context, end, "test")
    }

    fun startLock(context: Context, endMs: Long, prayer: String) {
        prefs(context).edit()
            .putLong(KEY_ACTIVE_END, endMs)
            .putString(KEY_ACTIVE_PRAYER, prayer)
            .remove(KEY_BYPASS_UNTIL)
            .apply()
        armAlarm(context, endMs, AppLockReceiver.ACTION_STOP, endMs, prayer)
        val intent = Intent(context, AppLockService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }

    fun stopLock(context: Context) {
        prefs(context).edit().remove(KEY_ACTIVE_END).apply()
        context.stopService(Intent(context, AppLockService::class.java))
    }

    fun activeEndMs(context: Context): Long =
        prefs(context).getLong(KEY_ACTIVE_END, 0L)

    fun activePrayer(context: Context): String =
        prefs(context).getString(KEY_ACTIVE_PRAYER, "") ?: ""

    /** Emergency bypass: lifts the overlay until this window ends. */
    fun bypass(context: Context) {
        prefs(context).edit()
            .putLong(KEY_BYPASS_UNTIL, activeEndMs(context))
            .apply()
    }

    fun isBypassed(context: Context): Boolean =
        prefs(context).getLong(KEY_BYPASS_UNTIL, 0L) >
            System.currentTimeMillis()

    private fun armAlarm(
        context: Context,
        atMs: Long,
        action: String,
        endMs: Long,
        prayer: String,
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, AppLockReceiver::class.java).apply {
            this.action = action
            putExtra("endMs", endMs)
            putExtra("prayer", prayer)
        }
        val pending = PendingIntent.getBroadcast(
            context,
            if (action == AppLockReceiver.ACTION_START) 7101 else 7102,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val canExact = Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
            am.canScheduleExactAlarms()
        if (canExact) {
            am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
        } else {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
        }
    }
}

class AppLockReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_START = "com.example.mosques_app.APP_LOCK_START"
        const val ACTION_STOP = "com.example.mosques_app.APP_LOCK_STOP"
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_START -> AppLockManager.startLock(
                context,
                intent.getLongExtra("endMs", 0L),
                intent.getStringExtra("prayer") ?: "",
            )
            ACTION_STOP -> {
                AppLockManager.stopLock(context)
                // Arm the next prayer window.
                AppLockManager.reschedule(context)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED -> AppLockManager.reschedule(context)
        }
    }
}

/**
 * Foreground service that runs only during a lock window. Polls
 * the foreground app ~every 800ms; shows the lock overlay when a
 * user-chosen app comes to the front, hides it otherwise.
 */
class AppLockService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private var overlay: LinearLayout? = null
    private var remainingLabel: TextView? = null

    private val tick = object : Runnable {
        override fun run() {
            val end = AppLockManager.activeEndMs(this@AppLockService)
            if (end <= System.currentTimeMillis()) {
                hideOverlay()
                stopSelf()
                AppLockManager.reschedule(this@AppLockService)
                return
            }
            val foreground = foregroundPackage()
            val shouldLock = !AppLockManager.isBypassed(this@AppLockService) &&
                foreground != null &&
                foreground != packageName &&
                foreground in AppLockManager.selectedPackages(this@AppLockService)
            if (shouldLock) showOverlay(end) else hideOverlay()
            handler.postDelayed(this, 800)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(NOTIFICATION_ID, buildNotification())
        handler.removeCallbacks(tick)
        handler.post(tick)
        return START_STICKY
    }

    override fun onDestroy() {
        handler.removeCallbacks(tick)
        hideOverlay()
        super.onDestroy()
    }

    private fun foregroundPackage(): String? {
        val usm = getSystemService(Context.USAGE_STATS_SERVICE)
            as UsageStatsManager
        val now = System.currentTimeMillis()
        val events = usm.queryEvents(now - 10_000, now)
        val event = UsageEvents.Event()
        var latest: String? = null
        var latestTime = 0L
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            if (event.eventType == UsageEvents.Event.ACTIVITY_RESUMED &&
                event.timeStamp >= latestTime
            ) {
                latest = event.packageName
                latestTime = event.timeStamp
            }
        }
        return latest
    }

    private fun showOverlay(endMs: Long) {
        if (!AppLockManager.canOverlay(this)) return
        val remainingMin =
            ((endMs - System.currentTimeMillis()) / 60_000L).coerceAtLeast(0)
        if (overlay != null) {
            remainingLabel?.text = remainingText(remainingMin)
            return
        }
        val arabic = Locale.getDefault().language == "ar"
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#0B1D2E"))
            setPadding(64, 64, 64, 64)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }
        val title = TextView(this).apply {
            text = if (arabic) "وقت الصلاة" else "Prayer time"
            setTextColor(Color.parseColor("#D9A441"))
            textSize = 32f
            gravity = Gravity.CENTER
        }
        val body = TextView(this).apply {
            text = if (arabic) {
                "التطبيق ده مقفول لحد ما تخلص صلاتك. تقبل الله منك."
            } else {
                "This app is locked until you finish your prayer. " +
                    "May Allah accept it from you."
            }
            setTextColor(Color.WHITE)
            textSize = 17f
            gravity = Gravity.CENTER
            setPadding(0, 32, 0, 16)
        }
        remainingLabel = TextView(this).apply {
            text = remainingText(remainingMin)
            setTextColor(Color.parseColor("#B9C6D2"))
            textSize = 15f
            gravity = Gravity.CENTER
            setPadding(0, 0, 0, 48)
        }
        val openMasjedy = Button(this).apply {
            text = if (arabic) "افتح مسجدي" else "Open Masjedy"
            setOnClickListener {
                hideOverlay()
                startActivity(
                    Intent(this@AppLockService, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            }
        }
        val bypass = Button(this).apply {
            text = if (arabic) "فتح للطوارئ" else "Emergency open"
            setOnClickListener {
                AppLockManager.bypass(this@AppLockService)
                hideOverlay()
            }
        }
        root.addView(title)
        root.addView(body)
        root.addView(remainingLabel)
        root.addView(openMasjedy)
        root.addView(bypass)

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            },
            WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
            PixelFormat.TRANSLUCENT,
        )
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        wm.addView(root, params)
        overlay = root
    }

    private fun remainingText(minutes: Long): String =
        if (Locale.getDefault().language == "ar") {
            "يُفتح بعد $minutes دقيقة"
        } else {
            "Unlocks in $minutes min"
        }

    private fun hideOverlay() {
        val view = overlay ?: return
        overlay = null
        remainingLabel = null
        try {
            (getSystemService(Context.WINDOW_SERVICE) as WindowManager)
                .removeView(view)
        } catch (_: Exception) {
            // Already detached.
        }
    }

    private fun buildNotification(): Notification {
        val channelId = "app_lock"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            nm.createNotificationChannel(
                NotificationChannel(
                    channelId,
                    "Prayer-time app lock",
                    NotificationManager.IMPORTANCE_LOW,
                )
            )
        }
        val arabic = Locale.getDefault().language == "ar"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, channelId)
        } else {
            @Suppress("DEPRECATION") Notification.Builder(this)
        }
        return builder
            .setSmallIcon(android.R.drawable.ic_lock_lock)
            .setContentTitle(
                if (arabic) "قفل المشتتات وقت الصلاة"
                else "Prayer-time app lock"
            )
            .setContentText(
                if (arabic) "التطبيقات المختارة مقفولة لحد نهاية الصلاة"
                else "Your chosen apps are locked until the prayer ends"
            )
            .setOngoing(true)
            .build()
    }

    companion object {
        private const val NOTIFICATION_ID = 7103
    }
}
