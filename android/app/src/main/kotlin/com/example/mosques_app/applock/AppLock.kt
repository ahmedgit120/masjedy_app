package com.example.mosques_app.applock

import android.app.AlarmManager
import android.app.AppOpsManager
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
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.KeyEvent
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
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
    private const val KEY_THEME = "theme"
    private const val KEY_PRAYER_TIMES = "prayer_times"
    private const val KEY_ACTIVE_START = "active_start_ms"
    private const val KEY_BYPASS_WINDOW_START = "bypass_window_start_ms"
    private const val KEY_INCLUDED = "included_prayers"
    private const val KEY_DURATION = "duration_minutes"
    private const val ALARM_START_ID = 7101
    private const val ALARM_STOP_ID = 7102

    /**
     * Packages that must never lock even if previously selected
     * (QA-C15): the user must always reach system Settings to
     * revoke permissions/stop the lock, and System UI / the
     * dialer are safety surfaces. Masjedy itself is excluded by
     * package-name comparison at enforcement time.
     */
    val NEVER_LOCK = setOf(
        "com.android.settings",
        "com.android.systemui",
    )
    val THEMES = setOf(
        "classic", "lines", "horizon", "dua", "tasbih", "today",
        "mihrab", "midnight", "andalus",
    )

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun hasUsageAccess(context: Context): Boolean {
        // QA-C15: inferring the grant from "queryUsageStats
        // returned rows in the last minute" false-negatives on a
        // freshly granted / idle device (no usage rows yet), so
        // the settings screen kept saying "not granted". Ask
        // AppOps directly — that is the grant itself.
        val appOps = context.getSystemService(Context.APP_OPS_SERVICE)
            as AppOpsManager
        val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            appOps.unsafeCheckOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        } else {
            @Suppress("DEPRECATION")
            appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                android.os.Process.myUid(),
                context.packageName,
            )
        }
        if (mode == AppOpsManager.MODE_ALLOWED) return true
        // Some OEM builds report MODE_DEFAULT for this op even
        // when granted; fall back to the query probe over a wide
        // window (not one minute) before saying no.
        if (mode != AppOpsManager.MODE_DEFAULT) return false
        val usm = context.getSystemService(Context.USAGE_STATS_SERVICE)
            as UsageStatsManager
        val now = System.currentTimeMillis()
        val stats = usm.queryUsageStats(
            UsageStatsManager.INTERVAL_DAILY, now - 24 * 60 * 60_000L, now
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
                    app.packageName !in NEVER_LOCK &&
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
     * Sync contract (QA-C4/C6, mirrored on iOS):
     * - [windowsProvided] false = settings-only sync: keep the
     *   stored windows but rebuild them from the new
     *   duration/included prayers, then re-arm. Never silently
     *   disarm, never keep stale durations.
     * - [windowsProvided] true = replace the stored set (empty
     *   disarms schedules, keeps enabled flag + selection).
     * - Windows arrive for ALL five prayers; filtering by
     *   [includedPrayers] happens here so re-including a prayer
     *   in settings takes effect immediately.
     * - Sync never clears a prayed/remind/emergency bypass for
     *   the window it belongs to (see [startLock]).
     * - enabled=false cancels both alarms and stops the overlay
     *   service (QA-C5) but keeps selection/settings.
     */
    fun sync(
        context: Context,
        enabled: Boolean,
        packages: List<String>,
        windows: List<Map<String, Any>>,
        theme: String = "classic",
        prayerTimes: Map<String, String> = emptyMap(),
        includedPrayers: List<String> = emptyList(),
        durationMinutes: Int = 15,
        windowsProvided: Boolean = true,
    ) {
        val editor = prefs(context).edit()
        editor.putBoolean(KEY_ENABLED, enabled)
        editor.putString(KEY_THEME, if (theme in THEMES) theme else "classic")
        editor.putInt(KEY_DURATION, durationMinutes)
        if (includedPrayers.isNotEmpty()) {
            editor.putString(KEY_INCLUDED, JSONArray(includedPrayers).toString())
        }
        if (prayerTimes.isNotEmpty()) {
            editor.putString(KEY_PRAYER_TIMES, JSONObject(prayerTimes).toString())
        }
        editor.putString(KEY_PACKAGES, JSONArray(packages).toString())
        if (windowsProvided) {
            editor.putString(KEY_WINDOWS, JSONArray(windows.map {
                JSONObject(it)
            }).toString())
        }
        editor.apply()
        reschedule(context)
    }

    private fun includedPrayers(context: Context): Set<String> {
        val raw = prefs(context).getString(KEY_INCLUDED, null)
            ?: return setOf("fajr", "dhuhr", "asr", "maghrib", "isha")
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { array.getString(it) }.toSet()
        } catch (_: Exception) {
            setOf("fajr", "dhuhr", "asr", "maghrib", "isha")
        }
    }

    /**
     * Stored windows rebuilt from current settings: filtered to
     * included prayers, ends recomputed as start+duration, then
     * overlap-capped at the next start (QA-C14 — a 60-minute
     * Maghrib window must not run into Isha). This is what makes
     * a settings-only sync apply duration/prayer changes at once
     * instead of keeping stale windows (QA-C6).
     */
    private fun effectiveWindows(context: Context): List<JSONObject> {
        val included = includedPrayers(context)
        val durationMs =
            prefs(context).getInt(KEY_DURATION, 15).coerceIn(1, 120) * 60_000L
        val raw = storedWindows(context)
            .filter { it.optString("prayer") in included }
            .sortedBy { it.optLong("startMs") }
        val result = mutableListOf<JSONObject>()
        for ((index, window) in raw.withIndex()) {
            val start = window.optLong("startMs")
            var end = start + durationMs
            val nextStart = raw.getOrNull(index + 1)?.optLong("startMs")
            if (nextStart != null && end > nextStart) end = nextStart
            if (end <= start) continue
            result.add(JSONObject().apply {
                put("prayer", window.optString("prayer"))
                put("startMs", start)
                put("endMs", end)
            })
        }
        return result
    }

    fun selectedPackages(context: Context): Set<String> {
        return try {
            val raw = prefs(context).getString(KEY_PACKAGES, "[]") ?: "[]"
            val array = JSONArray(raw)
            (0 until array.length()).map { array.getString(it) }.toSet()
        } catch (_: Exception) {
            // Corrupt prefs must never crash the receiver/service.
            emptySet()
        }
    }

    private fun storedWindows(context: Context): List<JSONObject> {
        return try {
            val raw = prefs(context).getString(KEY_WINDOWS, "[]") ?: "[]"
            val array = JSONArray(raw)
            (0 until array.length()).map { array.getJSONObject(it) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    fun reschedule(context: Context) {
        val now = System.currentTimeMillis()
        if (!prefs(context).getBoolean(KEY_ENABLED, false)) {
            // QA-C5: disabling must cancel the armed start alarm,
            // not just stop the service — otherwise the lock
            // still fires at the next prayer after turning OFF.
            cancelAlarm(context, ALARM_START_ID, AppLockReceiver.ACTION_START)
            stopLock(context)
            return
        }
        var nextStart: JSONObject? = null
        for (window in effectiveWindows(context)) {
            val start = window.optLong("startMs")
            val end = window.optLong("endMs")
            when {
                now in start until end -> {
                    // Re-entering the current window on a sync /
                    // boot / time change: preserve a prayed /
                    // remind / emergency bypass for THIS window
                    // (QA-C4 — sync used to wipe it and relock
                    // instantly).
                    startLock(
                        context, end, window.optString("prayer"), start,
                        preserveBypass = true,
                    )
                    return
                }
                start > now && (nextStart == null ||
                    start < nextStart.optLong("startMs")) -> nextStart = window
            }
        }
        // The active window was excluded/removed/shrunk past
        // now by this sync: lift the lock instead of letting the
        // service run to the old end. Identified by window start
        // so a test lock (not a stored window) is untouched.
        if (isLockActive(context) &&
            storedWindows(context).any {
                it.optLong("startMs") == activeStartMs(context)
            }
        ) {
            stopLock(context)
        }
        if (nextStart != null) {
            armAlarm(
                context,
                nextStart.optLong("startMs"),
                AppLockReceiver.ACTION_START,
                nextStart.optLong("endMs"),
                nextStart.optString("prayer"),
                nextStart.optLong("startMs"),
            )
        } else {
            // No future window: a previously armed start alarm is
            // stale (windows replaced/emptied) and must not fire.
            cancelAlarm(context, ALARM_START_ID, AppLockReceiver.ACTION_START)
        }
    }

    fun startTestLock(context: Context, minutes: Int) {
        val now = System.currentTimeMillis()
        val end = now + minutes.coerceIn(1, 60) * 60_000L
        startLock(context, end, "asr", now)
    }

    fun startLock(
        context: Context,
        endMs: Long,
        prayer: String,
        startMs: Long = System.currentTimeMillis(),
        preserveBypass: Boolean = false,
    ) {
        val editor = prefs(context).edit()
            .putLong(KEY_ACTIVE_END, endMs)
            .putLong(KEY_ACTIVE_START, startMs)
            .putString(KEY_ACTIVE_PRAYER, prayer)
        // QA-C4: a sync re-entering the same window (identified
        // by its start instant, so duration changes still match)
        // must not wipe a prayed/remind/emergency bypass. A
        // genuinely new window (alarm/test) clears it. Legacy
        // bypasses without a recorded window start are preserved
        // while still in the future (upgrade safety).
        val bypassUntil = prefs(context).getLong(KEY_BYPASS_UNTIL, 0L)
        val bypassWindow =
            prefs(context).getLong(KEY_BYPASS_WINDOW_START, 0L)
        val keepBypass = preserveBypass &&
            bypassUntil > System.currentTimeMillis() &&
            (bypassWindow == 0L || bypassWindow == startMs)
        if (!keepBypass) {
            editor.remove(KEY_BYPASS_UNTIL)
            editor.remove(KEY_BYPASS_WINDOW_START)
        }
        editor.apply()
        armAlarm(context, endMs, AppLockReceiver.ACTION_STOP, endMs, prayer, startMs)
        val intent = Intent(context, AppLockService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.startForegroundService(intent)
        } else {
            context.startService(intent)
        }
    }

    fun stopLock(context: Context) {
        prefs(context).edit()
            .remove(KEY_ACTIVE_END)
            .remove(KEY_ACTIVE_START)
            .remove(KEY_ACTIVE_PRAYER)
            .remove(KEY_BYPASS_UNTIL)
            .remove(KEY_BYPASS_WINDOW_START)
            .apply()
        // The stop alarm for the window just ended is spent;
        // cancel it so it cannot fire into a later window. The
        // start alarm is NOT touched here (next prayer stays
        // armed); disable/clear cancel it explicitly.
        cancelAlarm(context, ALARM_STOP_ID, AppLockReceiver.ACTION_STOP)
        context.stopService(Intent(context, AppLockService::class.java))
    }

    /**
     * Delete-my-data native clear (QA-C2): wipe every lock pref
     * (selection, windows, bypass, theme, prayer times), cancel
     * both alarms, stop the overlay service. Nothing about the
     * lock survives the wipe.
     */
    fun clearAll(context: Context) {
        cancelAlarm(context, ALARM_START_ID, AppLockReceiver.ACTION_START)
        cancelAlarm(context, ALARM_STOP_ID, AppLockReceiver.ACTION_STOP)
        context.stopService(Intent(context, AppLockService::class.java))
        prefs(context).edit().clear().apply()
    }

    fun isEnabled(context: Context): Boolean =
        prefs(context).getBoolean(KEY_ENABLED, false)

    private fun cancelAlarm(context: Context, requestCode: Int, action: String) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, AppLockReceiver::class.java).apply {
            this.action = action
        }
        // PendingIntent identity ignores extras, so this matches
        // the armed alarm for the same action/request code.
        val pending = PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pending != null) {
            am.cancel(pending)
            pending.cancel()
        }
    }

    fun activeEndMs(context: Context): Long =
        prefs(context).getLong(KEY_ACTIVE_END, 0L)

    fun activePrayer(context: Context): String =
        prefs(context).getString(KEY_ACTIVE_PRAYER, "") ?: ""

    fun activeStartMs(context: Context): Long =
        prefs(context).getLong(KEY_ACTIVE_START, 0L)

    fun theme(context: Context): String =
        prefs(context).getString(KEY_THEME, "classic") ?: "classic"

    fun prayerTimes(context: Context): Map<String, String> {
        val raw = prefs(context).getString(KEY_PRAYER_TIMES, "{}") ?: "{}"
        val json = JSONObject(raw)
        return listOf("fajr", "dhuhr", "asr", "maghrib", "isha")
            .associateWith { json.optString(it, "--:--") }
    }

    /** "Remind me later": snooze the overlay for five minutes. */
    fun snooze(context: Context) {
        val until = minOf(
            activeEndMs(context),
            System.currentTimeMillis() + 5 * 60_000L,
        )
        prefs(context).edit()
            .putLong(KEY_BYPASS_UNTIL, until)
            .putLong(KEY_BYPASS_WINDOW_START, activeStartMs(context))
            .apply()
    }

    /** Emergency bypass: lifts the overlay until this window ends. */
    fun bypass(context: Context) {
        prefs(context).edit()
            .putLong(KEY_BYPASS_UNTIL, activeEndMs(context))
            .putLong(KEY_BYPASS_WINDOW_START, activeStartMs(context))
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
        startMs: Long = 0L,
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val intent = Intent(context, AppLockReceiver::class.java).apply {
            this.action = action
            putExtra("endMs", endMs)
            putExtra("prayer", prayer)
            putExtra("startMs", startMs)
        }
        val pending = PendingIntent.getBroadcast(
            context,
            if (action == AppLockReceiver.ACTION_START) ALARM_START_ID else ALARM_STOP_ID,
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
            ACTION_START -> {
                // QA-C2/C5: never lock when disabled — a leftover
                // alarm (disable/delete race, old build) must not
                // resurrect the lock. Also ignore stale alarms
                // whose window already ended.
                val endMs = intent.getLongExtra("endMs", 0L)
                if (!AppLockManager.isEnabled(context) ||
                    endMs <= System.currentTimeMillis()
                ) {
                    return
                }
                AppLockManager.startLock(
                    context,
                    endMs,
                    intent.getStringExtra("prayer") ?: "",
                    intent.getLongExtra("startMs", System.currentTimeMillis()),
                )
            }
            ACTION_STOP -> {
                AppLockManager.stopLock(context)
                // Arm the next prayer window.
                AppLockManager.reschedule(context)
            }
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_MY_PACKAGE_REPLACED ->
                AppLockManager.reschedule(context)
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
                foreground !in AppLockManager.NEVER_LOCK &&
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

    private var lastForeground: String? = null
    private var lastForegroundTime = 0L
    private var firstForegroundQuery = true

    private fun foregroundPackage(): String? {
        val usm = getSystemService(Context.USAGE_STATS_SERVICE)
            as UsageStatsManager
        val now = System.currentTimeMillis()
        // First poll looks back two hours so a lock that starts
        // while the user is already inside a chosen app still
        // catches it; later polls use a short window and keep the
        // last known foreground app between events.
        val lookback = if (firstForegroundQuery) 2 * 60 * 60_000L else 10_000L
        firstForegroundQuery = false
        val events = usm.queryEvents(now - lookback, now)
        val event = UsageEvents.Event()
        var latest: String? = null
        var latestTime = 0L
        var pausedPackage: String? = null
        var pausedTime = 0L
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            when (event.eventType) {
                UsageEvents.Event.ACTIVITY_RESUMED ->
                    if (event.timeStamp >= latestTime) {
                        latest = event.packageName
                        latestTime = event.timeStamp
                    }
                UsageEvents.Event.ACTIVITY_PAUSED ->
                    if (event.timeStamp >= pausedTime) {
                        pausedPackage = event.packageName
                        pausedTime = event.timeStamp
                    }
            }
        }
        if (latest != null) {
            lastForeground = latest
            lastForegroundTime = latestTime
        }
        // QA-C15 stale foreground: if the app we think is in
        // front has since paused and nothing resumed after it
        // (home press with a missed launcher event, process
        // death, screen-off), stop treating it as foreground —
        // otherwise the overlay sticks over the home screen.
        // A later ACTIVITY_RESUMED re-establishes foreground on
        // the next poll.
        if (pausedPackage != null &&
            pausedPackage == lastForeground &&
            pausedTime > lastForegroundTime
        ) {
            lastForeground = null
        }
        return lastForeground
    }

    private var overlayTheme: String? = null
    private var progressBar: ProgressBar? = null
    private var tasbihCount = 0
    private var tasbihIndex = 0
    private var duaIndex = 0
    private var ringView: RingView? = null
    private var counterLabel: TextView? = null

    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).toInt()

    private fun arabic(): Boolean = Locale.getDefault().language == "ar"

    private fun prayerName(prayer: String): String {
        val ar = mapOf(
            "fajr" to "الفجر", "dhuhr" to "الظهر", "asr" to "العصر",
            "maghrib" to "المغرب", "isha" to "العشاء",
        )
        val en = mapOf(
            "fajr" to "Fajr", "dhuhr" to "Dhuhr", "asr" to "Asr",
            "maghrib" to "Maghrib", "isha" to "Isha",
        )
        return (if (arabic()) ar else en)[prayer]
            ?: if (arabic()) "وقت الصلاة" else "Prayer time"
    }

    private fun label(
        text: String,
        size: Float,
        color: String,
        bold: Boolean = false,
        gravity: Int = Gravity.CENTER,
    ): TextView = TextView(this).apply {
        this.text = text
        setTextColor(Color.parseColor(color))
        textSize = size
        this.gravity = gravity
        if (bold) setTypeface(typeface, Typeface.BOLD)
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        )
    }

    private fun rounded(color: String, radiusDp: Int): GradientDrawable =
        GradientDrawable().apply {
            setColor(Color.parseColor(color))
            cornerRadius = dp(radiusDp).toFloat()
        }

    private fun actionButton(
        text: String,
        background: String,
        foreground: String,
        onClick: () -> Unit,
    ): Button = Button(this).apply {
        this.text = text
        isAllCaps = false
        textSize = 17f
        setTypeface(typeface, Typeface.BOLD)
        setTextColor(Color.parseColor(foreground))
        this.background = rounded(background, 18)
        // Minimum height, not fixed: large system font must
        // grow the button instead of clipping its label (QA-C11).
        minHeight = dp(58)
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply { topMargin = dp(10) }
        setOnClickListener { onClick() }
    }

    private fun remainingText(endMs: Long): String {
        val totalSeconds =
            ((endMs - System.currentTimeMillis()) / 1000L).coerceAtLeast(0)
        val minutes = totalSeconds / 60
        val seconds = totalSeconds % 60
        val clock = "%d:%02d".format(minutes, seconds)
        return if (arabic()) "يُفتح بعد $clock" else "Unlocks in $clock"
    }

    private fun updateProgress(endMs: Long) {
        remainingLabel?.text = remainingText(endMs)
        val start = AppLockManager.activeStartMs(this)
        val total = (endMs - start).coerceAtLeast(1)
        val elapsed = (System.currentTimeMillis() - start).coerceIn(0, total)
        progressBar?.progress = (elapsed * 1000 / total).toInt()
        ringView?.setProgress(elapsed.toFloat() / total.toFloat())
        val totalSeconds =
            ((endMs - System.currentTimeMillis()) / 1000L).coerceAtLeast(0)
        counterLabel?.text =
            "%d:%02d".format(totalSeconds / 60, totalSeconds % 60)
    }

    private fun nextPrayer(prayer: String): String {
        val order = listOf("fajr", "dhuhr", "asr", "maghrib", "isha")
        val index = order.indexOf(prayer)
        return order[(index + 1).mod(order.size)]
    }

    private fun showOverlay(endMs: Long) {
        if (!AppLockManager.canOverlay(this)) return
        val theme = AppLockManager.theme(this)
        if (overlay != null && overlayTheme == theme) {
            updateProgress(endMs)
            return
        }
        if (overlay != null) hideOverlay()
        overlayTheme = theme
        val prayer = AppLockManager.activePrayer(this)
        val classic = theme == "classic" || theme == "midnight"
        val andalus = theme == "andalus"
        val isV5 = theme in setOf("mihrab", "midnight", "andalus")

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(24), dp(36), dp(24), dp(24))
            background = if (andalus) {
                GradientDrawable().apply {
                    setColor(Color.parseColor("#F7EFD8"))
                }
            } else if (classic) {
                GradientDrawable().apply { setColor(Color.BLACK) }
            } else if (theme == "mihrab") {
                GradientDrawable().apply {
                    setColor(Color.parseColor("#07182B"))
                }
            } else {
                GradientDrawable(
                    GradientDrawable.Orientation.TOP_BOTTOM,
                    intArrayOf(
                        Color.parseColor("#0B2B33"),
                        Color.parseColor("#06181F"),
                    ),
                )
            }
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }
        root.addView(label(
            if (arabic()) "مسجدي" else "Masjedy", 19f,
            if (andalus) "#123A4A" else "#FFFFFF", bold = true,
        ))
        if (classic || theme == "lines" || theme == "horizon") {
            root.addView(label(
                if (arabic()) "حان وقت الصلاة" else "It's time to pray",
                17f, "#B9C6D2",
            ).apply { setPadding(0, dp(28), 0, 0) })
        } else {
            root.addView(View(this).apply {
                layoutParams = LinearLayout.LayoutParams(1, dp(28))
            })
        }
        root.addView(label(
            prayerName(prayer), 52f,
            if (andalus) "#123A4A" else "#FFFFFF", bold = true,
        ))
        remainingLabel = label("", 16f, "#8FE3D4")
        if (isV5) remainingLabel?.visibility = View.GONE
        root.addView(remainingLabel)

        val body = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }
        when (theme) {
            "lines" -> {
                body.addView(MosqueView(this, lines = true).apply {
                    layoutParams = LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, dp(260),
                    )
                })
                body.addView(progressSection())
            }
            "horizon" -> {
                body.addView(MosqueView(this, lines = false).apply {
                    layoutParams = LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, dp(260),
                    )
                })
                body.addView(progressSection())
            }
            "dua" -> body.addView(duaSection())
            "tasbih" -> body.addView(tasbihSection())
            "today" -> body.addView(todaySection(prayer))
            "mihrab" -> body.addView(mihrabSection(endMs))
            "midnight" -> body.addView(midnightSection(prayer))
            "andalus" -> body.addView(andalusSection(prayer, endMs))
            else -> {
                body.addView(label("☾", 64f, "#D9A441"))
                body.addView(View(this).apply {
                    layoutParams = LinearLayout.LayoutParams(1, dp(28))
                })
                body.addView(progressSection(thick = true))
            }
        }
        // QA-C11: the theme body scrolls; header, both buttons
        // and the emergency text stay pinned and reachable in
        // landscape, on small heights, and at large font scales.
        // Previously the whole non-scrollable column pushed the
        // emergency exit off-screen.
        val bodyScroll = ScrollView(this).apply {
            isFillViewport = true
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f,
            ).apply { topMargin = dp(18); bottomMargin = dp(18) }
            addView(body)
        }
        root.addView(bodyScroll)
        root.addView(actionButton(
            if (arabic()) "صليت الحمد لله" else "I've prayed, Alhamdulillah",
            when (theme) {
                "mihrab" -> "#D9A441"
                "midnight" -> "#FFFFFF"
                else -> "#15917B"
            },
            if (theme == "mihrab" || theme == "midnight") {
                "#000000"
            } else {
                "#FFFFFF"
            },
        ) {
            // Simplified flow (Ahmed, 2026-12-26): prayed lifts
            // this window's lock and opens MASJEDY — not the app
            // that was locked. The user then leaves Masjedy and
            // opens whichever app they want themselves. No
            // extra on-time/late/success steps.
            AppLockManager.bypass(this)
            hideOverlay()
            openMasjedy()
        })
        root.addView(actionButton(
            if (arabic()) "ذكّرني بعد 5 دقائق" else "Remind me in 5 minutes",
            when (theme) {
                "andalus" -> "#E7DCC0"
                "midnight" -> "#23282E"
                else -> "#123A42"
            },
            when (theme) {
                "andalus" -> "#123A4A"
                "midnight" -> "#FFFFFF"
                else -> "#8FE3D4"
            },
        ) {
            // Remind later: the locked app opens for 5 minutes,
            // then the tick re-shows this same overlay (the
            // bypass expires) and the same choice repeats.
            AppLockManager.snooze(this)
            hideOverlay()
        })
        // Emergency open is present on EVERY theme, clear and red,
        // below the other buttons with spacing — but as plain
        // TEXT with an on-press handler, NOT a button like the
        // two above it (Ahmed, 2026-12-26): no background, no
        // border, padding only widens the tap target.
        root.addView(View(this).apply {
            layoutParams = LinearLayout.LayoutParams(1, dp(10))
        })
        root.addView(label(
            if (arabic()) "فتح للطوارئ" else "Emergency open",
            17f, "#E05252", bold = true,
        ).apply {
            setPadding(dp(24), dp(12), dp(24), dp(12))
            isClickable = true
            isFocusable = true
            contentDescription =
                if (arabic()) "فتح للطوارئ" else "Emergency open"
            setOnClickListener {
                AppLockManager.bypass(this@AppLockService)
                hideOverlay()
            }
        })
        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
            } else {
                @Suppress("DEPRECATION")
                WindowManager.LayoutParams.TYPE_PHONE
            },
            // QA-C11/C20: NOT FLAG_NOT_FOCUSABLE — that blocked
            // TalkBack focus entirely, so low-vision users could
            // not reach any control including emergency. The
            // window takes key focus; BACK is consumed below so
            // it cannot dismiss the lock.
            0,
            PixelFormat.TRANSLUCENT,
        )
        root.isFocusable = true
        root.isFocusableInTouchMode = true
        root.setOnKeyListener { _, keyCode, _ ->
            // Consume BACK (and MENU) so the lock cannot be
            // dismissed by key; prayed/remind/emergency are the
            // exits. Other keys pass through.
            keyCode == KeyEvent.KEYCODE_BACK ||
                keyCode == KeyEvent.KEYCODE_MENU
        }
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        wm.addView(root, params)
        root.requestFocus()
        overlay = root
        overlayRoot = root
        updateProgress(endMs)
    }

    private var overlayRoot: View? = null

    private fun progressSection(thick: Boolean = false): LinearLayout {
        // The remaining-time label carries the accessible value;
        // the bar itself is decorative for TalkBack (QA-C20).
        val section = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }
        progressBar = ProgressBar(
            this, null, android.R.attr.progressBarStyleHorizontal,
        ).apply {
            importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO
            max = 1000
            progressDrawable = GradientDrawable(
                GradientDrawable.Orientation.LEFT_RIGHT,
                intArrayOf(
                    Color.parseColor("#D9A441"),
                    Color.parseColor("#D9A441"),
                ),
            ).apply { cornerRadius = dp(99).toFloat() }
            background = rounded("#33424A", 99)
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(if (thick) 10 else 5),
            )
        }
        section.addView(progressBar)
        return section
    }

    private data class Dua(
        val arabicText: String,
        val transliteration: String,
        val translation: String,
        val source: String,
    )

    private val duas = listOf(
        Dua(
            "اللَّهُمَّ أَصْلِحْ لِي دِينِي الَّذِي هُوَ عِصْمَةُ أَمْرِي",
            "Allahumma aslih li dini-lladhi huwa 'ismatu amri",
            "O Allah, set right for me my religion, which is the " +
                "safeguard of my affairs.",
            "Sahih Muslim",
        ),
        Dua(
            "اللَّهُمَّ إِنِّي أَسْأَلُكَ عِلْمًا نَافِعًا، وَرِزْقًا طَيِّبًا، " +
                "وَعَمَلًا مُتَقَبَّلًا",
            "Allahumma inni as'aluka 'ilman nafi'an, wa rizqan " +
                "tayyiban, wa 'amalan mutaqabbalan",
            "O Allah, I ask You for beneficial knowledge, good " +
                "provision, and accepted deeds.",
            "Ibn Majah",
        ),
        Dua(
            "رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَفِي الْآخِرَةِ حَسَنَةً " +
                "وَقِنَا عَذَابَ النَّارِ",
            "Rabbana atina fid-dunya hasanah, wa fil-akhirati " +
                "hasanah, wa qina 'adhaban-nar",
            "Our Lord, give us good in this world and good in the " +
                "Hereafter, and shield us from the punishment of the Fire.",
            "Qur'an 2:201",
        ),
    )

    private fun duaSection(): LinearLayout {
        val section = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        val dua = duas[duaIndex % duas.size]
        section.addView(label(
            if (arabic()) "—  دعاء اليوم  —" else "—  Du'a for today  —",
            16f, "#D9A441",
        ))
        section.addView(label(dua.arabicText, 30f, "#FFFFFF").apply {
            setPadding(0, dp(22), 0, dp(14))
            setLineSpacing(0f, 1.7f)
        })
        section.addView(label(dua.transliteration, 15f, "#D9A441"))
        section.addView(label(dua.translation, 16f, "#FFFFFF").apply {
            setPadding(0, dp(10), 0, dp(12))
        })
        section.addView(label(dua.source, 14f, "#8A9BA3"))
        section.addView(actionButton(
            if (arabic()) "التالي ←" else "Next →",
            "#00000000", "#8FE3D4",
        ) {
            duaIndex++
            // Rebuild the overlay with the next dua.
            val end = AppLockManager.activeEndMs(this)
            hideOverlay()
            showOverlay(end)
        })
        return section
    }

    private val adhkar = listOf(
        "أَسْتَغْفِرُ الله" to "Astaghfirullah",
        "سُبْحَانَ الله" to "SubhanAllah",
        "الْحَمْدُ لِلَّه" to "Alhamdulillah",
        "اللهُ أَكْبَر" to "Allahu Akbar",
    )

    private fun tasbihSection(): LinearLayout {
        val section = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        val dhikr = adhkar[tasbihIndex % adhkar.size]
        section.addView(label(dhikr.first, 34f, "#FFFFFF"))
        section.addView(label(dhikr.second, 16f, "#D9A441"))
        val counter = label("$tasbihCount\n/ 3", 56f, "#FFFFFF", bold = true)
        counter.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setStroke(dp(2), Color.parseColor("#527A82"))
            setColor(Color.parseColor("#0E2E36"))
        }
        counter.layoutParams = LinearLayout.LayoutParams(dp(240), dp(240))
            .apply { topMargin = dp(18); bottomMargin = dp(18) }
        counter.gravity = Gravity.CENTER
        counter.isClickable = true
        counter.isFocusable = true
        counter.contentDescription =
            if (arabic()) "اضغط للعدّ" else "Tap to count"
        counter.setOnClickListener {
            tasbihCount++
            if (tasbihCount >= 3) {
                tasbihCount = 0
                tasbihIndex = (tasbihIndex + 1) % adhkar.size
                val end = AppLockManager.activeEndMs(this)
                hideOverlay()
                showOverlay(end)
            } else {
                counter.text = "$tasbihCount\n/ 3"
            }
        }
        section.addView(counter)
        section.addView(label(
            adhkar.joinToString("   ") { it.second }, 13f, "#B9C6D2",
        ))
        section.addView(label(
            if (arabic()) "اضغط للعدّ" else "Tap to count",
            15f, "#FFFFFF",
        ).apply { setPadding(0, dp(8), 0, 0) })
        return section
    }

    private fun todaySection(activePrayer: String): LinearLayout {
        val section = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
        }
        val times = AppLockManager.prayerTimes(this)
        val icons = mapOf(
            "fajr" to "★", "dhuhr" to "☀", "asr" to "☁",
            "maghrib" to "☀", "isha" to "☾",
        )
        for ((prayer, time) in times) {
            val active = prayer == activePrayer
            val row = LinearLayout(this).apply {
                orientation = LinearLayout.HORIZONTAL
                gravity = Gravity.CENTER_VERTICAL
                setPadding(dp(18), dp(14), dp(18), dp(14))
                if (active) background = rounded("#123F3A", 16)
                layoutParams = LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                ).apply { bottomMargin = dp(8) }
            }
            row.addView(label(
                icons[prayer] ?: "•", 20f,
                if (active) "#8FE3D4" else "#D9A441",
            ).apply {
                layoutParams = LinearLayout.LayoutParams(dp(40),
                    ViewGroup.LayoutParams.WRAP_CONTENT)
            })
            row.addView(label(
                prayerName(prayer), 18f,
                if (active) "#8FE3D4" else "#FFFFFF",
                gravity = Gravity.START,
            ).apply {
                layoutParams = LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f,
                )
            })
            row.addView(label(
                time, 18f, if (active) "#8FE3D4" else "#FFFFFF",
                bold = active, gravity = Gravity.END,
            ).apply {
                layoutParams = LinearLayout.LayoutParams(dp(80),
                    ViewGroup.LayoutParams.WRAP_CONTENT)
            })
            section.addView(row)
        }
        return section
    }


    private fun pill(endMs: Long, dark: Boolean): TextView {
        val view = label(remainingText(endMs), 16f,
            if (dark) "#FFFFFF" else "#FFFFFF")
        view.background = GradientDrawable().apply {
            cornerRadius = dp(99).toFloat()
            if (dark) {
                setColor(Color.parseColor("#123A4A"))
            } else {
                setColor(Color.TRANSPARENT)
                setStroke(dp(1), Color.parseColor("#D9A441"))
            }
        }
        view.setPadding(dp(20), dp(9), dp(20), dp(9))
        view.layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply { gravity = Gravity.CENTER_HORIZONTAL }
        remainingLabel = view
        return view
    }

    private fun mihrabSection(endMs: Long): LinearLayout {
        val section = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(22), dp(18), dp(22), dp(14))
            background = GradientDrawable().apply {
                setColor(Color.TRANSPARENT)
                setStroke(dp(2), Color.parseColor("#D9A441"))
                cornerRadii = floatArrayOf(
                    dp(170).toFloat(), dp(170).toFloat(),
                    dp(170).toFloat(), dp(170).toFloat(),
                    dp(8).toFloat(), dp(8).toFloat(),
                    dp(8).toFloat(), dp(8).toFloat(),
                )
            }
        }
        section.addView(label("★", 56f, "#D9A441"))
        section.addView(pill(endMs, dark = false).apply {
            (layoutParams as LinearLayout.LayoutParams).topMargin = dp(14)
        })
        section.addView(progressSection(thick = true).apply {
            (layoutParams as LinearLayout.LayoutParams).topMargin = dp(20)
        })
        section.addView(label(
            "﴿ إِنَّ الصَّلَاةَ كَانَتْ عَلَى الْمُؤْمِنِينَ " +
                "كِتَابًا مَّوْقُوتًا ﴾",
            24f, "#F3E3B3",
        ).apply {
            setPadding(0, dp(20), 0, dp(8))
            setLineSpacing(0f, 1.7f)
        })
        section.addView(label(
            if (arabic()) "النساء · 103" else "An-Nisa · 103",
            14f, "#8A9BA3",
        ))
        return section
    }

    private fun midnightSection(prayer: String): LinearLayout {
        val section = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        section.addView(label(
            if (arabic()) {
                "وقت الصلاة الآن · اترك الهاتف وصلِّ على مهل"
            } else {
                "Prayer time now · leave the phone and pray in peace"
            },
            16f, "#8A9BA3",
        ))
        val frame = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(290), dp(290))
                .apply {
                    gravity = Gravity.CENTER_HORIZONTAL
                    topMargin = dp(18)
                    bottomMargin = dp(18)
                }
        }
        ringView = RingView(this)
        frame.addView(ringView, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
        ))
        val center = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        counterLabel = label("", 58f, "#FFFFFF", bold = true)
        center.addView(counterLabel)
        center.addView(label(
            if (arabic()) "حتى تُفتح التطبيقات" else "until apps unlock",
            16f, "#8A9BA3",
        ))
        frame.addView(center, FrameLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.MATCH_PARENT,
            Gravity.CENTER,
        ))
        section.addView(frame)
        val next = nextPrayer(prayer)
        val time = AppLockManager.prayerTimes(this)[next] ?: "--:--"
        section.addView(label(
            if (arabic()) {
                "الصلاة التالية · ${prayerName(next)} $time"
            } else {
                "Next prayer · ${prayerName(next)} $time"
            },
            17f, "#FFFFFF",
        ))
        section.addView(label("«أرحنا بها يا بلال»", 17f, "#D9A441").apply {
            setPadding(0, dp(8), 0, 0)
        })
        return section
    }

    private fun andalusSection(prayer: String, endMs: Long): LinearLayout {
        val section = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
        }
        section.addView(label("★   ★   ★   ★   ★   ★", 20f, "#B8860B"))
        val emblem = label("☾", 52f, "#F7EFD8")
        emblem.background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.parseColor("#123A4A"))
            setStroke(dp(2), Color.parseColor("#D9A441"))
        }
        emblem.layoutParams = LinearLayout.LayoutParams(dp(104), dp(104))
            .apply {
                gravity = Gravity.CENTER_HORIZONTAL
                topMargin = dp(10)
                bottomMargin = dp(16)
            }
        emblem.gravity = Gravity.CENTER
        section.addView(emblem)
        val card = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(dp(18), dp(18), dp(18), dp(18))
            background = GradientDrawable().apply {
                setColor(Color.WHITE)
                cornerRadius = dp(18).toFloat()
                setStroke(dp(1), Color.parseColor("#D9A441"))
            }
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }
        card.addView(label(
            if (arabic()) "دعاء اليوم" else "Du'a of the day",
            15f, "#B8860B", bold = true,
        ))
        card.addView(label(
            "اللَّهُمَّ أَعِنِّي عَلَى ذِكْرِكَ وَشُكْرِكَ " +
                "وَحُسْنِ عِبَادَتِكَ",
            24f, "#123A4A",
        ).apply {
            setPadding(0, dp(8), 0, 0)
            setLineSpacing(0f, 1.7f)
        })
        section.addView(card)
        section.addView(pill(endMs, dark = true).apply {
            (layoutParams as LinearLayout.LayoutParams).topMargin = dp(16)
        })
        section.addView(progressSection(thick = true).apply {
            (layoutParams as LinearLayout.LayoutParams).topMargin = dp(16)
        })
        val next = nextPrayer(prayer)
        val time = AppLockManager.prayerTimes(this)[next] ?: "--:--"
        section.addView(label(
            if (arabic()) {
                "الصلاة التالية · ${prayerName(next)} $time"
            } else {
                "Next prayer · ${prayerName(next)} $time"
            },
            15f, "#5A6B72",
        ).apply { setPadding(0, dp(10), 0, 0) })
        return section
    }

    private fun openMasjedy() {
        try {
            val intent = packageManager.getLaunchIntentForPackage(packageName)
                ?.apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP,
                    )
                }
            if (intent != null) startActivity(intent)
        } catch (_: Exception) {
            // Lock is already lifted; landing back in the locked
            // app is the graceful fallback.
        }
    }

    private fun hideOverlay() {
        val root = overlayRoot
        overlay = null
        overlayRoot = null
        overlayTheme = null
        remainingLabel = null
        progressBar = null
        ringView = null
        counterLabel = null
        if (root == null) return
        try {
            (getSystemService(Context.WINDOW_SERVICE) as WindowManager)
                .removeView(root)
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
                if (arabic) "قفل التطبيقات وقت الصلاة"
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

/** Native canvas mosque illustration for the Lines/Horizon themes. */
class MosqueView(context: Context, private val lines: Boolean) : View(context) {
    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val w = width.toFloat()
        val h = height.toFloat()
        if (w == 0f || h == 0f) return
        if (!lines) {
            val sky = Paint().apply {
                shader = LinearGradient(
                    0f, 0f, 0f, h,
                    intArrayOf(
                        Color.parseColor("#0B2B33"),
                        Color.parseColor("#2A6B74"),
                        Color.parseColor("#D9B77C"),
                    ),
                    null, Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, w, h, sky)
            canvas.drawCircle(
                w * 0.30f, h * 0.58f, w * 0.11f,
                Paint().apply { color = Color.parseColor("#FFE3A3") },
            )
        }
        val paint = Paint().apply {
            color = Color.parseColor(if (lines) "#8FE3D4" else "#071D24")
            style = if (lines) Paint.Style.STROKE else Paint.Style.FILL
            strokeWidth = maxOf(2f, w * 0.006f)
            isAntiAlias = true
        }
        val baseY = h * 0.82f
        canvas.drawRect(w * 0.18f, h * 0.62f, w * 0.82f, baseY, paint)
        val dome = Path().apply {
            moveTo(w * 0.34f, h * 0.62f)
            quadTo(w * 0.38f, h * 0.34f, w * 0.50f, h * 0.28f)
            quadTo(w * 0.62f, h * 0.34f, w * 0.66f, h * 0.62f)
            close()
        }
        canvas.drawPath(dome, paint)
        for (x in listOf(0.24f, 0.76f)) {
            val tower = Path().apply {
                moveTo(w * (x - 0.025f), baseY)
                lineTo(w * (x - 0.025f), h * 0.38f)
                lineTo(w * x, h * 0.27f)
                lineTo(w * (x + 0.025f), h * 0.38f)
                lineTo(w * (x + 0.025f), baseY)
                close()
            }
            canvas.drawPath(tower, paint)
        }
        if (lines) {
            for (i in 0 until 7) {
                val x = w * (0.27f + i * 0.075f)
                canvas.drawArc(
                    RectF(x, h * 0.68f, x + w * 0.045f, h * 0.82f),
                    180f, 180f, false, paint,
                )
                canvas.drawLine(x, h * 0.75f, x, baseY, paint)
                canvas.drawLine(x + w * 0.045f, h * 0.75f,
                    x + w * 0.045f, baseY, paint)
            }
            canvas.drawLine(w * 0.08f, baseY, w * 0.92f, baseY, paint)
        } else {
            canvas.drawRect(
                0f, baseY, w, h,
                Paint().apply { color = Color.parseColor("#0A3038") },
            )
            val arch = Paint().apply {
                color = Color.parseColor("#FFD98A")
                isAntiAlias = true
            }
            for (i in 0 until 7) {
                val x = w * (0.27f + i * 0.075f)
                canvas.drawRoundRect(
                    RectF(x, h * 0.68f, x + w * 0.04f, h * 0.82f),
                    w * 0.02f, w * 0.02f, arch,
                )
            }
        }
    }
}

/** Native countdown ring for the Midnight Calm theme. */
class RingView(context: Context) : View(context) {
    private var fraction = 0f

    fun setProgress(value: Float) {
        fraction = value.coerceIn(0f, 1f)
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val cx = width / 2f
        val cy = height / 2f
        val radius = minOf(width, height) * 0.44f
        val rect = RectF(cx - radius, cy - radius, cx + radius, cy + radius)
        canvas.drawCircle(cx, cy, radius, Paint().apply {
            color = Color.parseColor("#33424A")
            style = Paint.Style.STROKE
            strokeWidth = 3f
            isAntiAlias = true
        })
        canvas.drawArc(rect, -90f, 360f * fraction, false, Paint().apply {
            color = Color.parseColor("#D9A441")
            style = Paint.Style.STROKE
            strokeWidth = 6f
            strokeCap = Paint.Cap.ROUND
            isAntiAlias = true
        })
        val angle = Math.toRadians((-90f + 360f * fraction).toDouble())
        canvas.drawCircle(
            cx + (kotlin.math.cos(angle) * radius).toFloat(),
            cy + (kotlin.math.sin(angle) * radius).toFloat(),
            8f,
            Paint().apply {
                color = Color.parseColor("#D9A441")
                isAntiAlias = true
            },
        )
        val tick = Paint().apply {
            color = Color.parseColor("#5A6B72")
            strokeWidth = 2f
        }
        for (i in 0 until 60) {
            val a = Math.toRadians(i * 6.0)
            val inner = radius + 10f
            val outer = radius + if (i % 5 == 0) 22f else 16f
            canvas.drawLine(
                cx + (kotlin.math.cos(a) * inner).toFloat(),
                cy + (kotlin.math.sin(a) * inner).toFloat(),
                cx + (kotlin.math.cos(a) * outer).toFloat(),
                cy + (kotlin.math.sin(a) * outer).toFloat(),
                tick,
            )
        }
    }
}
