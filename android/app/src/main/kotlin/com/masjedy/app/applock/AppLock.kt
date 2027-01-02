package com.masjedy.app.applock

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
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.PixelFormat
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.provider.Settings
import android.telecom.TelecomManager
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.KeyEvent
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.masjedy.app.MainActivity
import com.masjedy.app.R
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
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
    private const val KEY_BYPASS_KIND = "bypass_kind"
    private const val KEY_TEST_ACTIVE = "test_active"
    private const val KEY_SAVED_END = "saved_active_end_ms"
    private const val KEY_SAVED_START = "saved_active_start_ms"
    private const val KEY_SAVED_PRAYER = "saved_active_prayer"
    private const val KEY_SAVED_BYPASS_UNTIL = "saved_bypass_until_ms"
    private const val KEY_SAVED_BYPASS_WINDOW = "saved_bypass_window_start_ms"
    private const val KEY_SAVED_BYPASS_KIND = "saved_bypass_kind"
    private const val KEY_LAST_ERROR = "last_error"
    private const val KEY_PENDING_FLOW = "pending_flow_screen"
    private const val KEY_LANGUAGE = "language"
    private const val ALARM_START_ID = 7101
    private const val ALARM_STOP_ID = 7102
    private const val ALARM_RELOCK_ID = 7103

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
        // Well-known dialer/settings packages (B5): the dynamic
        // queries below only find handlers the OEM exposes, and
        // resolveActivity only the default — a non-default
        // dialer/settings app must still never lock.
        "com.android.dialer",
        "com.google.android.dialer",
        "com.samsung.android.dialer",
        "com.samsung.android.incallui",
        "com.android.server.telecom",
        "com.android.phone",
    )

    private var neverLockCache: Set<String>? = null
    private var neverLockCacheAtMs = 0L

    /**
     * NEVER_LOCK plus the device's actual safety surfaces,
     * resolved dynamically (Phase 2 select-all made these
     * reachable): every HOME/launcher app (locking it loops
     * shield -> Close -> home -> shield), the Settings app
     * (OEM package names differ from com.android.settings),
     * and the default dialer (emergency calls). Cached for
     * 30s so the 800ms poll does not hammer PackageManager,
     * but a launcher/dialer change is picked up quickly.
     * Used both to hide them from the picker and to refuse
     * enforcement if an older selection contains them.
     */
    fun neverLockPackages(context: Context): Set<String> {
        val now = System.currentTimeMillis()
        neverLockCache?.let {
            if (now - neverLockCacheAtMs < 30_000L) return it
        }
        val pm = context.packageManager
        val packages = NEVER_LOCK.toMutableSet()
        try {
            val home = Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_HOME)
            pm.queryIntentActivities(home, 0).forEach {
                packages += it.activityInfo.packageName
            }
        } catch (_: Exception) { /* static set still applies */ }
        // B5 broader: EVERY handler, not only the resolved
        // default — all Settings surfaces and all dialers
        // (dial, call-button, tel: VIEW, default-dialer role).
        val safetyIntents = listOf(
            Intent(Settings.ACTION_SETTINGS),
            Intent(Settings.ACTION_APPLICATION_SETTINGS),
            Intent(Intent.ACTION_DIAL),
            Intent(Intent.ACTION_CALL_BUTTON),
            Intent(Intent.ACTION_VIEW, android.net.Uri.parse("tel:")),
        )
        for (intent in safetyIntents) {
            try {
                pm.queryIntentActivities(intent, 0).forEach {
                    packages += it.activityInfo.packageName
                }
                intent.resolveActivity(pm)?.packageName?.let {
                    packages += it
                }
            } catch (_: Exception) { /* static set still applies */ }
        }
        try {
            val telecom = context.getSystemService(
                Context.TELECOM_SERVICE
            ) as? TelecomManager
            telecom?.defaultDialerPackage?.let { packages += it }
        } catch (_: Exception) { /* ignore */ }
        neverLockCache = packages
        neverLockCacheAtMs = now
        return packages
    }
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

    fun canExactAlarm(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val am = context.getSystemService(Context.ALARM_SERVICE)
            as AlarmManager
        return am.canScheduleExactAlarms()
    }

    fun lastError(context: Context): String? =
        prefs(context).getString(KEY_LAST_ERROR, null)

    fun setLastError(context: Context, code: String?) {
        val editor = prefs(context).edit()
        if (code == null) editor.remove(KEY_LAST_ERROR)
        else editor.putString(KEY_LAST_ERROR, code)
        editor.apply()
    }

    /** A recovered subsystem must not keep reporting its old
     *  failure in status until the next sync. */
    fun clearLastErrorIf(context: Context, vararg codes: String) {
        if (lastError(context) in codes) setLastError(context, null)
    }

    fun isPrayerIncluded(context: Context, prayer: String): Boolean =
        prayer in includedPrayers(context)

    fun hasTestFlag(context: Context): Boolean =
        prefs(context).getBoolean(KEY_TEST_ACTIVE, false)

    fun isTestActive(context: Context): Boolean =
        prefs(context).getBoolean(KEY_TEST_ACTIVE, false) &&
            isLockActive(context)

    /**
     * Fallback when the overlay/FGS cannot start: a plain
     * notification so the failure is visible instead of silent.
     * Best-effort; never throws into a receiver.
     */
    fun notifyLockFailure(context: Context, code: String) {
        try {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE)
                as NotificationManager
            val channelId = "app_lock"
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                nm.createNotificationChannel(
                    NotificationChannel(
                        channelId, "Prayer-time app lock",
                        NotificationManager.IMPORTANCE_DEFAULT,
                    )
                )
            }
            val arabic = isArabic(context)
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, channelId)
            } else {
                @Suppress("DEPRECATION") Notification.Builder(context)
            }
            nm.notify(
                7104,
                builder
                    .setSmallIcon(android.R.drawable.ic_lock_lock)
                    .setContentTitle(
                        if (arabic) "قفل التطبيقات وقت الصلاة"
                        else "Prayer-time app lock"
                    )
                    .setContentText(
                        if (arabic) {
                            "مقدرناش نبدأ القفل. افتح مسجدي وراجع الأذونات."
                        } else {
                            "The lock could not start. Open Masjedy " +
                                "and check its permissions."
                        }
                    )
                    .setAutoCancel(true)
                    .build(),
            )
        } catch (_: Exception) {
            // Status lastError still carries the failure.
        }
    }

    fun isLockActive(context: Context): Boolean =
        prefs(context).getLong(KEY_ACTIVE_END, 0L) > System.currentTimeMillis()

    /** All launchable installed apps except Masjedy and the dialer. */
    fun listApps(context: Context): List<Map<String, Any>> {
        // Whole call guarded: it runs on a background thread
        // whose only job is to answer the Dart future — an
        // escaping exception would leave the picker spinning
        // forever instead of showing its empty state.
        return try {
            listAppsInner(context)
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun listAppsInner(
        context: Context,
    ): List<Map<String, Any>> {
        val pm = context.packageManager
        val neverLock = neverLockPackages(context)
        val apps = pm.getInstalledApplications(0)
            .filter { app ->
                app.packageName != context.packageName &&
                    app.packageName !in neverLock &&
                    pm.getLaunchIntentForPackage(app.packageName) != null
            }
            .map { app ->
                val entry = mutableMapOf<String, Any>(
                    "packageName" to app.packageName,
                    "label" to pm.getApplicationLabel(app).toString(),
                    "isSystem" to
                        (app.flags and ApplicationInfo.FLAG_SYSTEM != 0),
                )
                // Phase 2: real app icon for the picker (96px PNG).
                try {
                    // mutate(): never resize a drawable instance
                    // PackageManager may hand out again elsewhere.
                    val drawable = pm.getApplicationIcon(app).mutate()
                    val bitmap = Bitmap.createBitmap(
                        96, 96, Bitmap.Config.ARGB_8888
                    )
                    try {
                        val canvas = Canvas(bitmap)
                        drawable.setBounds(0, 0, 96, 96)
                        drawable.draw(canvas)
                        val out = ByteArrayOutputStream()
                        bitmap.compress(
                            Bitmap.CompressFormat.PNG, 100, out
                        )
                        entry["icon"] = out.toByteArray()
                    } finally {
                        bitmap.recycle()
                    }
                } catch (_: Exception) { /* fallback icon in UI */ }
                entry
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
        includedPrayersProvided: Boolean = true,
        prayerTimesProvided: Boolean = false,
        language: String? = null,
    ): Boolean {
        val editor = prefs(context).edit()
        // App language from Dart (parity 2026-12-29): the shield
        // must speak Masjedy's chosen language, not the system's,
        // or shield (AR) and rich screen (EN) disagree.
        if (language == "ar" || language == "en") {
            editor.putString(KEY_LANGUAGE, language)
        }
        editor.putBoolean(KEY_ENABLED, enabled)
        editor.putString(KEY_THEME, if (theme in THEMES) theme else "classic")
        editor.putInt(KEY_DURATION, durationMinutes)
        // Empty included prayers PERSIST as empty (= lock
        // nothing). Treating empty as absent kept the previous
        // set and locked prayers the user deselected (Critical).
        if (includedPrayersProvided) {
            editor.putString(KEY_INCLUDED, JSONArray(includedPrayers).toString())
        }
        // Same for display times: provided-empty clears stale
        // times; not-provided (settings-only) keeps the last set.
        if (prayerTimesProvided) {
            editor.putString(KEY_PRAYER_TIMES, JSONObject(prayerTimes).toString())
        }
        editor.remove(KEY_LAST_ERROR)
        // B5: never store never-lock (dialer/settings/launcher/
        // own) or ghost (uninstalled / no launcher entry)
        // packages — they inflated the selected count and a
        // legacy selection could lock a safety surface.
        val neverLock = neverLockPackages(context)
        val filteredPackages = packages.distinct().filter { pkg ->
            pkg != context.packageName && pkg !in neverLock &&
                try {
                    context.packageManager
                        .getLaunchIntentForPackage(pkg) != null
                } catch (_: Exception) {
                    false
                }
        }
        editor.putString(
            KEY_PACKAGES, JSONArray(filteredPackages).toString()
        )
        if (windowsProvided) {
            editor.putString(KEY_WINDOWS, JSONArray(windows.map {
                JSONObject(it)
            }).toString())
        }
        editor.apply()
        reschedule(context)
        return true
    }

    private fun includedPrayers(context: Context): Set<String> {
        val raw = prefs(context).getString(KEY_INCLUDED, null)
            ?: return setOf("fajr", "dhuhr", "asr", "maghrib", "isha")
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { array.getString(it) }.toSet()
        } catch (_: Exception) {
            // Corrupt value fails safe: lock nothing rather than
            // suddenly locking every prayer.
            emptySet()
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
        val stored = try {
            val raw = prefs(context).getString(KEY_PACKAGES, "[]") ?: "[]"
            val array = JSONArray(raw)
            (0 until array.length()).map { array.getString(it) }.toSet()
        } catch (_: Exception) {
            // Corrupt prefs must never crash the receiver/service.
            emptySet()
        }
        // B5: legacy selections may still hold never-lock/own
        // packages; enforcement and counts must exclude them
        // even before the next sync rewrites the stored set.
        val neverLock = neverLockPackages(context)
        return stored.filter {
            it != context.packageName && it !in neverLock
        }.toSet()
    }

    /** Honest selected count (B5): installed, launchable,
     *  never-lock-filtered — ghosts do not count. */
    fun selectedCount(context: Context): Int =
        selectedPackages(context).count { pkg ->
            try {
                context.packageManager
                    .getLaunchIntentForPackage(pkg) != null
            } catch (_: Exception) {
                false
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
            // Disable also ends any test lock and drops its
            // snapshot: nothing may restore after OFF.
            cancelAlarm(context, ALARM_START_ID, AppLockReceiver.ACTION_START)
            clearSnapshot(context)
            prefs(context).edit().remove(KEY_TEST_ACTIVE).apply()
            stopLock(context)
            return
        }
        if (prefs(context).getBoolean(KEY_TEST_ACTIVE, false) &&
            !isLockActive(context)
        ) {
            // Test expired without its stop alarm/tick landing
            // (process death): restore/reschedule via stopLock
            // instead of treating the snapshot as a real window.
            stopLock(context)
            return
        }
        val windows = effectiveWindows(context)
        var nextStart: JSONObject? = null
        var current: JSONObject? = null
        for (window in windows) {
            val start = window.optLong("startMs")
            val end = window.optLong("endMs")
            when {
                now in start until end -> current = window
                start > now && (nextStart == null ||
                    start < nextStart.optLong("startMs")) -> nextStart = window
            }
        }
        if (isTestActive(context)) {
            // Test isolation: a sync during a test lock updates
            // the snapshot of the real window (duration/prayer
            // changes, window ending, next window starting) but
            // never kills, overwrites or strands the test. The
            // test's own stop alarm stays armed; when the test
            // ends, stopLock restores the snapshot and this
            // reschedule arms whatever follows. No start alarm is
            // armed meanwhile, so a real window cannot interrupt
            // the test — it becomes the snapshot instead.
            cancelAlarm(context, ALARM_START_ID, AppLockReceiver.ACTION_START)
            if (current != null) {
                snapshotWindow(
                    context,
                    current.optLong("endMs"),
                    current.optString("prayer"),
                    current.optLong("startMs"),
                    keepSavedBypass = true,
                )
            } else {
                clearSnapshot(context)
            }
            return
        }
        if (current != null) {
            // Re-entering the current window on a sync / boot /
            // time change: preserve a prayed / remind / emergency
            // bypass for THIS window (QA-C4), extending a
            // full-window bypass if the duration grew.
            startLock(
                context, current.optLong("endMs"),
                current.optString("prayer"), current.optLong("startMs"),
                preserveBypass = true,
            )
            return
        }
        // No current effective window: an active REAL lock was
        // excluded/removed/shrunk past now by this sync (incl.
        // deselect-all, where stored windows may also have been
        // replaced with empty) — lift it instead of running to
        // the old end. Test locks returned above.
        if (isLockActive(context)) {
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

    /** Snapshot of the real window a test lock is covering. */
    private fun snapshotWindow(
        context: Context,
        endMs: Long,
        prayer: String,
        startMs: Long,
        keepSavedBypass: Boolean = false,
    ) {
        val editor = prefs(context).edit()
            .putLong(KEY_SAVED_END, endMs)
            .putLong(KEY_SAVED_START, startMs)
            .putString(KEY_SAVED_PRAYER, prayer)
        val sameWindow =
            prefs(context).getLong(KEY_SAVED_START, 0L) == startMs &&
                prefs(context).getLong(KEY_SAVED_END, 0L) > 0L
        if (!keepSavedBypass || !sameWindow) {
            // New/different window: no saved bypass belongs to it
            // (startTestLock copies the live bypass explicitly
            // after snapshotting the active window).
            editor.remove(KEY_SAVED_BYPASS_UNTIL)
            editor.remove(KEY_SAVED_BYPASS_WINDOW)
            editor.remove(KEY_SAVED_BYPASS_KIND)
        } else {
            val kind = prefs(context).getString(KEY_SAVED_BYPASS_KIND, null)
            val until = prefs(context).getLong(KEY_SAVED_BYPASS_UNTIL, 0L)
            if (until > System.currentTimeMillis()) {
                editor.putLong(
                    KEY_SAVED_BYPASS_UNTIL,
                    if (kind == "prayed" || kind == "emergency") {
                        endMs
                    } else {
                        minOf(until, endMs)
                    },
                )
            }
        }
        editor.apply()
    }

    private fun clearSnapshot(context: Context) {
        prefs(context).edit()
            .remove(KEY_SAVED_END)
            .remove(KEY_SAVED_START)
            .remove(KEY_SAVED_PRAYER)
            .remove(KEY_SAVED_BYPASS_UNTIL)
            .remove(KEY_SAVED_BYPASS_WINDOW)
            .remove(KEY_SAVED_BYPASS_KIND)
            .apply()
    }

    fun startTestLock(context: Context, minutes: Int): Boolean {
        // B3: refuse honestly when the test cannot show —
        // starting state the user can never see, then claiming
        // success, is the silent no-op QA-C17 removed.
        if (!hasUsageAccess(context) || !canOverlay(context)) {
            setLastError(
                context,
                if (!canOverlay(context)) "overlay_failed"
                else "service_failed",
            )
            return false
        }
        val now = System.currentTimeMillis()
        val end = now + minutes.coerceIn(1, 60) * 60_000L
        if (isTestActive(context)) {
            // Restarting a test keeps the original snapshot.
            startLock(context, end, "test", activeStartMs(context))
            return isTestActive(context)
        }
        if (isLockActive(context)) {
            // Snapshot the real window + its bypass so the test
            // cannot corrupt them (audit High): the test runs
            // with a neutral label and no bypass, and stopLock
            // restores the real window when the test ends.
            val savedBypassUntil =
                prefs(context).getLong(KEY_BYPASS_UNTIL, 0L)
            val savedBypassWindow =
                prefs(context).getLong(KEY_BYPASS_WINDOW_START, 0L)
            val savedBypassKind =
                prefs(context).getString(KEY_BYPASS_KIND, null)
            snapshotWindow(
                context, activeEndMs(context), activePrayer(context),
                activeStartMs(context),
            )
            prefs(context).edit()
                .putLong(KEY_SAVED_BYPASS_UNTIL, savedBypassUntil)
                .putLong(KEY_SAVED_BYPASS_WINDOW, savedBypassWindow)
                .putString(KEY_SAVED_BYPASS_KIND, savedBypassKind)
                .apply()
        } else {
            clearSnapshot(context)
        }
        prefs(context).edit().putBoolean(KEY_TEST_ACTIVE, true).apply()
        startLock(context, end, "test", now)
        return isTestActive(context)
    }

    /**
     * Start-alarm entry point. The alarm extras are only a hint:
     * an alarm can fire late (Doze/OEM deferral, inexact fallback),
     * be a duplicate of a window already entered via sync/boot, or
     * be stale after windows were replaced, shrunk, deselected or
     * re-timed. Trusting the extras re-locked the user after
     * "prayed" (startLock cleared the bypass) and could resurrect
     * a removed window at its old end. Verify against the
     * EFFECTIVE windows first: lock only a window that is current
     * now, for this prayer and this start instant, using the
     * effective end; anything else just reschedules the chain
     * (which lifts a no-longer-effective active lock and arms the
     * next real window). A verified re-entry of the window the
     * user already bypassed preserves that bypass.
     */
    fun handleStartAlarm(
        context: Context,
        prayer: String,
        startMs: Long,
    ) {
        // QA-C2/C5: never lock when disabled — a leftover alarm
        // (disable/delete race, old build) must not resurrect it.
        if (!isEnabled(context)) return
        if (isTestActive(context)) {
            // Real window starting during a test: it becomes the
            // snapshot, test keeps running.
            reschedule(context)
            return
        }
        val now = System.currentTimeMillis()
        val window = effectiveWindows(context).firstOrNull { w ->
            w.optString("prayer") == prayer &&
                (startMs == 0L || w.optLong("startMs") == startMs) &&
                now >= w.optLong("startMs") &&
                now < w.optLong("endMs")
        }
        if (window == null) {
            // Delayed alarm whose window already ended, a stale
            // alarm for a deselected/removed/shrunk/re-timed
            // window, or an early alarm after a clock change:
            // do NOT lock from the extras and do NOT just return
            // (that killed the chain) — reschedule from the
            // stored windows.
            reschedule(context)
            return
        }
        val windowStart = window.optLong("startMs")
        val bypassWindow =
            prefs(context).getLong(KEY_BYPASS_WINDOW_START, 0L)
        val alreadyEntered =
            activeStartMs(context) == windowStart &&
                activeEndMs(context) > now
        startLock(
            context,
            window.optLong("endMs"),
            prayer,
            windowStart,
            preserveBypass = alreadyEntered ||
                bypassWindow == windowStart,
        )
    }

    fun startLock(
        context: Context,
        endMs: Long,
        prayer: String,
        startMs: Long = System.currentTimeMillis(),
        preserveBypass: Boolean = false,
    ) {
        val now = System.currentTimeMillis()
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
        val bypassKind = prefs(context).getString(KEY_BYPASS_KIND, null)
        val keepBypass = preserveBypass &&
            bypassUntil > now &&
            (bypassWindow == 0L || bypassWindow == startMs)
        if (keepBypass) {
            // Duration change mid-window: a prayed/emergency
            // bypass covers the WHOLE window, so it extends to
            // the new end (previously the lock relocked at the
            // old end after the user already prayed). A remind
            // bypass keeps its 5 minutes, capped at the new end.
            editor.putLong(
                KEY_BYPASS_UNTIL,
                if (bypassKind == "prayed" || bypassKind == "emergency") {
                    endMs
                } else {
                    minOf(bypassUntil, endMs)
                },
            )
            editor.putLong(KEY_BYPASS_WINDOW_START, startMs)
        } else {
            editor.remove(KEY_BYPASS_UNTIL)
            editor.remove(KEY_BYPASS_WINDOW_START)
            editor.remove(KEY_BYPASS_KIND)
        }
        editor.apply()
        armAlarm(context, endMs, AppLockReceiver.ACTION_STOP, endMs, prayer, startMs)
        startOverlayService(context)
    }

    /**
     * Starts the overlay foreground service, catching the
     * Android 12+ background-start restrictions instead of
     * crashing the receiver/boot path. Failure is recorded in
     * status (lastError) and surfaced as a fallback
     * notification; the stop alarm + stored window remain, so
     * a later sync/boot can retry.
     */
    fun startOverlayService(context: Context): Boolean {
        val intent = Intent(context, AppLockService::class.java)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
            clearLastErrorIf(context, "fgs_start_failed")
            true
        } catch (e: Exception) {
            // ForegroundServiceStartNotAllowedException (API 31+,
            // an IllegalStateException), SecurityException, OEM
            // background-start blocks.
            setLastError(context, "fgs_start_failed")
            notifyLockFailure(context, "fgs_start_failed")
            false
        }
    }

    fun stopLock(context: Context) {
        val wasTest = prefs(context).getBoolean(KEY_TEST_ACTIVE, false)
        prefs(context).edit()
            .remove(KEY_ACTIVE_END)
            .remove(KEY_ACTIVE_START)
            .remove(KEY_ACTIVE_PRAYER)
            .remove(KEY_BYPASS_UNTIL)
            .remove(KEY_BYPASS_WINDOW_START)
            .remove(KEY_BYPASS_KIND)
            .remove(KEY_TEST_ACTIVE)
            .apply()
        // The stop alarm for the window just ended is spent;
        // cancel it so it cannot fire into a later window. The
        // start alarm is NOT touched here (next prayer stays
        // armed); disable/clear cancel it explicitly.
        cancelAlarm(context, ALARM_STOP_ID, AppLockReceiver.ACTION_STOP)
        cancelAlarm(context, ALARM_RELOCK_ID, AppLockReceiver.ACTION_RELOCK)
        if (wasTest) {
            // Restore the real window the test was covering, if
            // it is still running and the lock is still enabled;
            // otherwise re-arm from the stored windows so the
            // chain continues after the test.
            val savedEnd = prefs(context).getLong(KEY_SAVED_END, 0L)
            val savedStart = prefs(context).getLong(KEY_SAVED_START, 0L)
            val savedPrayer =
                prefs(context).getString(KEY_SAVED_PRAYER, "") ?: ""
            val savedBypassUntil =
                prefs(context).getLong(KEY_SAVED_BYPASS_UNTIL, 0L)
            val savedBypassKind =
                prefs(context).getString(KEY_SAVED_BYPASS_KIND, null)
            clearSnapshot(context)
            if (isEnabled(context) &&
                savedEnd > System.currentTimeMillis() &&
                includedPrayers(context).contains(savedPrayer)
            ) {
                startLock(context, savedEnd, savedPrayer, savedStart)
                if (savedBypassUntil > System.currentTimeMillis()) {
                    prefs(context).edit()
                        .putLong(
                            KEY_BYPASS_UNTIL,
                            if (savedBypassKind == "prayed" ||
                                savedBypassKind == "emergency"
                            ) {
                                savedEnd
                            } else {
                                minOf(savedBypassUntil, savedEnd)
                            },
                        )
                        .putLong(KEY_BYPASS_WINDOW_START, savedStart)
                        .putString(KEY_BYPASS_KIND, savedBypassKind)
                        .apply()
                }
            } else if (isEnabled(context)) {
                reschedule(context)
            }
            return
        }
        try {
            context.stopService(Intent(context, AppLockService::class.java))
        } catch (_: Exception) {
            // Service already gone; prefs/alarms are authoritative.
        }
    }

    /**
     * Delete-my-data native clear (QA-C2): wipe every lock pref
     * (selection, windows, bypass, test snapshot, theme, prayer
     * times), cancel both alarms, stop the overlay service.
     * Nothing about the lock survives the wipe. commit() (not
     * apply()) so the wipe is durable before we report success.
     */
    fun clearAll(context: Context): Boolean {
        cancelAlarm(context, ALARM_START_ID, AppLockReceiver.ACTION_START)
        cancelAlarm(context, ALARM_STOP_ID, AppLockReceiver.ACTION_STOP)
        cancelAlarm(context, ALARM_RELOCK_ID, AppLockReceiver.ACTION_RELOCK)
        try {
            context.stopService(Intent(context, AppLockService::class.java))
        } catch (_: Exception) {
        }
        return prefs(context).edit().clear().commit()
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

    /** Rich-screen handoff (Ahmed 2026-12-27: actual must match
     * preview exactly): native overlay blocks instantly, then
     * Masjedy opens showing the SAME Flutter widget as preview. */
    fun markPendingFlow(context: Context) {
        prefs(context).edit().putBoolean(KEY_PENDING_FLOW, true).apply()
    }
    fun consumePendingFlow(context: Context): Map<String, Any?>? {
        val p = prefs(context)
        if (!p.getBoolean(KEY_PENDING_FLOW, false)) return null
        p.edit().putBoolean(KEY_PENDING_FLOW, false).apply()
        val end = activeEndMs(context)
        if (end <= System.currentTimeMillis() || isBypassed(context)) return null
        return mapOf(
            "theme" to theme(context),
            "prayer" to activePrayer(context).ifEmpty { "test" },
            "remainingSeconds" to ((end - System.currentTimeMillis()) / 1000L).toInt(),
            "windowStartEpoch" to activeStartMs(context) / 1000.0,
            "windowEndEpoch" to end / 1000.0,
            "prayerTimes" to prayerTimes(context),
        )
    }

    /** True when Masjedy's own language is Arabic.
     * easy_localization's saved locale in
     * FlutterSharedPreferences first (always current, even
     * before the next sync), then the synced value, then
     * system. */
    fun isArabic(context: Context): Boolean {
        val saved = context.getSharedPreferences(
            "FlutterSharedPreferences", Context.MODE_PRIVATE,
        ).getString("flutter.locale", null)
        if (saved != null) return saved.startsWith("ar")
        prefs(context).getString(KEY_LANGUAGE, null)?.let {
            return it == "ar"
        }
        return Locale.getDefault().language == "ar"
    }

    fun theme(context: Context): String =
        prefs(context).getString(KEY_THEME, "classic") ?: "classic"

    fun prayerTimes(context: Context): Map<String, String> {
        val raw = prefs(context).getString(KEY_PRAYER_TIMES, "{}") ?: "{}"
        val json = JSONObject(raw)
        return listOf("fajr", "dhuhr", "asr", "maghrib", "isha")
            .associateWith { json.optString(it, "--:--") }
    }

    /**
     * Freshness gate for prayed/remind/emergency: the action is
     * valid only for a window that is active NOW. A stale tap /
     * queued channel call after the window ended (or before the
     * next began) must not write a bypass that then clears the
     * NEXT window's lock.
     */
    private fun activeWindowFresh(context: Context): Boolean {
        val now = System.currentTimeMillis()
        return activeEndMs(context) > now &&
            activeStartMs(context) <= now &&
            (isEnabled(context) || isTestActive(context))
    }

    /**
     * "Remind me later": snooze the overlay for five minutes,
     * then relock. Real windows cap the snooze at the window
     * end (no relock past the prayer). A TEST lock is only one
     * minute, so capping there made relock impossible — the
     * device test on 2026-12-26 waited 6+ minutes and the lock
     * never returned because the test had already ended. In a
     * test, extend the test end to one minute past the snooze
     * so the relock is actually demonstrated, and re-arm the
     * stop alarm for the new end.
     *
     * A dedicated relock alarm is armed at the snooze expiry in
     * both cases: the service tick relocks while the foreground
     * service lives, but if the OEM kills it during the five
     * minutes nothing would ever re-show the overlay.
     */
    fun snooze(context: Context): Boolean {
        if (!activeWindowFresh(context)) return false
        val now = System.currentTimeMillis()
        val snoozeUntil = now + 5 * 60_000L
        val until: Long
        if (isTestActive(context)) {
            until = snoozeUntil
            val newEnd = until + 60_000L
            prefs(context).edit().putLong(KEY_ACTIVE_END, newEnd).apply()
            armAlarm(
                context, newEnd, AppLockReceiver.ACTION_STOP,
                newEnd, "test", activeStartMs(context),
            )
        } else {
            until = minOf(activeEndMs(context), snoozeUntil)
        }
        prefs(context).edit()
            .putLong(KEY_BYPASS_UNTIL, until)
            .putLong(KEY_BYPASS_WINDOW_START, activeStartMs(context))
            .putString(KEY_BYPASS_KIND, "remind")
            .apply()
        if (until < activeEndMs(context)) {
            armAlarm(
                context, until, AppLockReceiver.ACTION_RELOCK,
                activeEndMs(context), activePrayer(context),
                activeStartMs(context),
            )
        }
        return true
    }

    /**
     * Relock-alarm entry point: the remind snooze expired.
     * Re-show the overlay if this window is still live and the
     * bypass really expired; a stale alarm (newer snooze,
     * prayed/emergency, window ended, disabled) does nothing
     * except reschedule the chain when the window is over.
     */
    fun handleRelockAlarm(context: Context) {
        if (!isEnabled(context) && !isTestActive(context)) return
        val now = System.currentTimeMillis()
        if (activeEndMs(context) <= now) {
            reschedule(context)
            return
        }
        if (isBypassed(context)) return
        startOverlayService(context)
    }

    /**
     * Full-window bypass (prayed / emergency): lifts the overlay
     * until this window ends. [kind] is recorded so a duration
     * extension extends this bypass to the new end instead of
     * relocking at the old one.
     */
    fun bypass(context: Context, kind: String = "emergency"): Boolean {
        if (!activeWindowFresh(context)) return false
        cancelAlarm(context, ALARM_RELOCK_ID, AppLockReceiver.ACTION_RELOCK)
        prefs(context).edit()
            .putLong(KEY_BYPASS_UNTIL, activeEndMs(context))
            .putLong(KEY_BYPASS_WINDOW_START, activeStartMs(context))
            .putString(
                KEY_BYPASS_KIND,
                if (kind == "prayed") "prayed" else "emergency",
            )
            .apply()
        return true
    }

    fun isBypassed(context: Context): Boolean {
        val until = prefs(context).getLong(KEY_BYPASS_UNTIL, 0L)
        if (until <= System.currentTimeMillis()) return false
        // The bypass belongs to one window only: a bypass left
        // from a previous window never unlocks the current one.
        // Legacy bypasses without a window start (0) are honored
        // only while their own end is still ahead (upgrade path,
        // bounded by until).
        val window = prefs(context).getLong(KEY_BYPASS_WINDOW_START, 0L)
        return window == 0L || window == activeStartMs(context)
    }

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
            when (action) {
                AppLockReceiver.ACTION_START -> ALARM_START_ID
                AppLockReceiver.ACTION_RELOCK -> ALARM_RELOCK_ID
                else -> ALARM_STOP_ID
            },
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        if (canExactAlarm(context)) {
            try {
                am.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP, atMs, pending,
                )
                clearLastErrorIf(
                    context, "alarm_failed", "exact_alarm_denied",
                )
                return
            } catch (e: Exception) {
                // Exact-alarm grant revoked between check and arm
                // (SecurityException): fall through to inexact
                // and surface it instead of crashing/silence.
                setLastError(context, "exact_alarm_denied")
            }
        } else {
            // Inexact fallback may fire minutes late; that is
            // surfaced in status, never silent.
            setLastError(context, "exact_alarm_denied")
        }
        try {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, atMs, pending)
        } catch (e: Exception) {
            setLastError(context, "alarm_failed")
            notifyLockFailure(context, "alarm_failed")
        }
    }
}

class AppLockReceiver : BroadcastReceiver() {
    companion object {
        const val ACTION_START = "com.masjedy.app.APP_LOCK_START"
        const val ACTION_STOP = "com.masjedy.app.APP_LOCK_STOP"
        const val ACTION_RELOCK = "com.masjedy.app.APP_LOCK_RELOCK"
    }

    override fun onReceive(context: Context, intent: Intent) {
        try {
            when (intent.action) {
                ACTION_START -> {
                    // Extras are a hint only; the manager verifies
                    // the alarm against the effective windows
                    // before locking or touching any bypass.
                    AppLockManager.handleStartAlarm(
                        context,
                        intent.getStringExtra("prayer") ?: "",
                        intent.getLongExtra("startMs", 0L),
                    )
                }
                ACTION_STOP -> {
                    val endMs = intent.getLongExtra("endMs", 0L)
                    val activeEnd = AppLockManager.activeEndMs(context)
                    if (activeEnd > System.currentTimeMillis() &&
                        endMs in 1 until activeEnd
                    ) {
                        // Stale stop from before a duration
                        // extension: the window now ends later.
                        AppLockManager.reschedule(context)
                        return
                    }
                    val wasTest = AppLockManager.isTestActive(context) ||
                        AppLockManager.hasTestFlag(context)
                    AppLockManager.stopLock(context)
                    // Arm the next prayer window (stopLock already
                    // rescheduled/restored after a test).
                    if (!wasTest) AppLockManager.reschedule(context)
                }
                ACTION_RELOCK -> AppLockManager.handleRelockAlarm(context)
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED,
                Intent.ACTION_MY_PACKAGE_REPLACED ->
                    AppLockManager.reschedule(context)
            }
        } catch (e: Exception) {
            // A receiver crash loses the whole chain; record and
            // surface instead. FGS/overlay starts already catch
            // their own failures inside AppLockManager.
            AppLockManager.setLastError(context, "receiver_failed")
            AppLockManager.notifyLockFailure(context, "receiver_failed")
            // One recovery pass so a transient receiver failure
            // does not kill the whole chain until the next sync:
            // reschedule re-enters a current window or arms the
            // next one. Its own failures are contained here.
            try {
                AppLockManager.reschedule(context)
            } catch (_: Exception) {
                // Status already carries receiver_failed.
            }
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

    private val tick = object : Runnable {
        override fun run() {
            try {
                tickOnce()
            } catch (e: Exception) {
                // A polling failure (usage access revoked
                // mid-window, OEM UsageStats quirk) must not kill
                // the handler chain and strand the overlay/window:
                // record + notify once, keep polling while the
                // window is live; the stop alarm still ends it.
                if (AppLockManager.lastError(this@AppLockService) !=
                    "service_failed"
                ) {
                    AppLockManager.setLastError(
                        this@AppLockService, "service_failed",
                    )
                    AppLockManager.notifyLockFailure(
                        this@AppLockService, "service_failed",
                    )
                }
                if (AppLockManager.activeEndMs(this@AppLockService) >
                    System.currentTimeMillis()
                ) {
                    handler.postDelayed(this, 800)
                } else {
                    hideOverlay()
                    stopSelf()
                }
            }
        }

        private fun tickOnce() {
            val end = AppLockManager.activeEndMs(this@AppLockService)
            if (end <= System.currentTimeMillis()) {
                hideOverlay()
                val wasTest = AppLockManager.hasTestFlag(this@AppLockService)
                // stopLock restores a test's snapshot / reschedules
                // after a test; a plain window end reschedules here.
                AppLockManager.stopLock(this@AppLockService)
                if (!AppLockManager.isLockActive(this@AppLockService)) {
                    stopSelf()
                    if (!wasTest) {
                        AppLockManager.reschedule(this@AppLockService)
                    }
                }
                return
            }
            val foreground = foregroundPackage()
            val shouldLock = !AppLockManager.isBypassed(this@AppLockService) &&
                foreground != null &&
                foreground != packageName &&
                foreground !in
                    AppLockManager.neverLockPackages(this@AppLockService) &&
                foreground in AppLockManager.selectedPackages(this@AppLockService)
            // Remind-later relock fix (Ahmed, Phase 2): a package
            // closed via shield «Close» must not stay suppressed
            // through a remind snooze. While bypassed, clear the
            // suppression so expiry re-shows the shield even if
            // the user stayed in that same app the whole snooze.
            if (AppLockManager.isBypassed(this@AppLockService)) {
                closedPackage = null
            } else if (foreground != closedPackage ||
                System.currentTimeMillis() > closedPackageUntilMs
            ) {
                // Time-boxed suppression: Close only needs a
                // grace period for the home transition. Without
                // an expiry, a fast reopen (< one 800ms poll,
                // launcher never observed) or a failed home
                // intent left that app usable for the whole
                // window — a lock bypass via the Close button.
                closedPackage = null
            }
            if (shouldLock && foreground != closedPackage) {
                // Midnight shield first (Ahmed, 2026-12-27):
                // «دخول» opens Masjedy's rich themed screen,
                // «إغلاق» goes home. Never auto-open Masjedy.
                showOverlay(end)
            } else {
                hideOverlay()
            }
            AppLockManager.clearLastErrorIf(
                this@AppLockService, "service_failed",
            )
            handler.postDelayed(this, 800)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            startForeground(NOTIFICATION_ID, buildNotification())
        } catch (e: Exception) {
            // FGS type/permission restrictions (Android 14+):
            // record + notify + stop instead of crashing.
            AppLockManager.setLastError(this, "fgs_start_failed")
            AppLockManager.notifyLockFailure(this, "fgs_start_failed")
            stopSelf()
            return START_NOT_STICKY
        }
        AppLockManager.clearLastErrorIf(this, "fgs_start_failed")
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
    private var lastUsageCheckMs = 0L
    private var usageAccessGranted = true

    private fun foregroundPackage(): String? {
        // B4: usage access revoked mid-window makes queryEvents
        // return empty, and the retained lastForeground then
        // stuck the overlay over whatever the user opened.
        // Revoked = foreground unknown, never stale.
        // Throttled: hasUsageAccess can fall back to a usage
        // query on MODE_DEFAULT OEM builds; 5s is prompt enough
        // to hide a stale overlay after revocation.
        val nowMs = System.currentTimeMillis()
        if (nowMs - lastUsageCheckMs >= 5_000L) {
            lastUsageCheckMs = nowMs
            usageAccessGranted = AppLockManager.hasUsageAccess(this)
        }
        if (!usageAccessGranted) {
            lastForeground = null
            lastForegroundTime = 0L
            return null
        }
        val usm = getSystemService(Context.USAGE_STATS_SERVICE)
            as UsageStatsManager
        val now = System.currentTimeMillis()
        // First poll looks back two hours so a lock that starts
        // while the user is already inside a chosen app still
        // catches it; later polls use a short window and keep the
        // last known foreground app between events.
        val lookback = if (firstForegroundQuery) 2 * 60 * 60_000L else 10_000L
        firstForegroundQuery = false
        val events = try {
            usm.queryEvents(now - lookback, now)
        } catch (_: Exception) {
            // B4: a failed query is unknown, not the stale app.
            firstForegroundQuery = true
            lastForeground = null
            lastForegroundTime = 0L
            return null
        }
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
        } else if (lookback > 10_000L) {
            // B4: first (2h) query with no resumed app at all is
            // unknown — do not invent a foreground app. Later
            // short-window polls legitimately see no transition
            // while the user stays in one app, so they retain.
            lastForeground = null
            lastForegroundTime = 0L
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

    private var closedPackage: String? = null
    private var closedPackageUntilMs = 0L
    private fun dp(value: Int): Int =
        (value * resources.displayMetrics.density).toInt()

    private fun arabic(): Boolean = AppLockManager.isArabic(this)

    private val lockTypeface: Typeface? by lazy {
        try {
            Typeface.createFromAsset(assets,
                "flutter_assets/assets/fonts/IBMPlexSansArabic-Regular.ttf")
        } catch (_: Exception) { null }
    }
    private val lockTypefaceSemiBold: Typeface? by lazy {
        try {
            Typeface.createFromAsset(assets,
                "flutter_assets/assets/fonts/IBMPlexSansArabic-SemiBold.ttf")
        } catch (_: Exception) { null }
    }
    private val lockTypefaceBold: Typeface? by lazy {
        try {
            Typeface.createFromAsset(assets,
                "flutter_assets/assets/fonts/IBMPlexSansArabic-Bold.ttf")
        } catch (_: Exception) { null }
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
        typeface = if (bold) lockTypefaceBold ?: typeface
            else lockTypeface ?: typeface
        if (bold && lockTypefaceBold == null) {
            setTypeface(typeface, Typeface.BOLD)
        }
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
        radiusDp: Int = 18,
        minHeightDp: Int = 58,
        textSizeSp: Float = 17f,
        topMarginDp: Int = 10,
        semibold: Boolean = false,
        onClick: () -> Unit,
    ): Button = Button(this).apply {
        this.text = text
        isAllCaps = false
        textSize = textSizeSp
        typeface = (if (semibold) lockTypefaceSemiBold
            else lockTypefaceBold) ?: typeface
        setTextColor(Color.parseColor(foreground))
        this.background = rounded(background, radiusDp)
        // Minimum height, not fixed: large system font must
        // grow the button instead of clipping its label (QA-C11).
        minHeight = dp(minHeightDp)
        layoutParams = LinearLayout.LayoutParams(
            ViewGroup.LayoutParams.MATCH_PARENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
        ).apply { topMargin = dp(topMarginDp) }
        setOnClickListener { onClick() }
    }

    /**
     * Simple shield matching Apple's template (Ahmed,
     * 2027-01-02): solid background, app logo, title,
     * subtitle, filled Enter, plain-text Close — same as iOS.
     * «التطبيق مقفول من قبل تطبيق مسجدي / روح صلي
     * وتعال» (EN: "Locked by Masjedy / Go pray, then come
     * back"), no prayer name, no unlock countdown. «دخول /
     * Enter» opens Masjedy's rich themed lock screen (the exact
     * preview design); «إغلاق / Close» leaves to the home
     * screen and the shield returns next time the locked app is
     * opened. Prayed/remind/emergency live on the rich screen.
     */
    private fun showOverlay(endMs: Long) {
        if (!AppLockManager.canOverlay(this)) {
            if (AppLockManager.lastError(this) != "overlay_failed") {
                AppLockManager.setLastError(this, "overlay_failed")
                AppLockManager.notifyLockFailure(this, "overlay_failed")
            }
            return
        }
        if (overlay != null) return
        val arabic = arabic()

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(36), dp(24), dp(36), dp(28))
            setBackgroundColor(Color.parseColor("#071426"))
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(0, dp(72), 0, 0)
        }
        content.addView(FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(120), dp(120))
                .apply { gravity = Gravity.CENTER_HORIZONTAL }
            addView(ImageView(this@AppLockService).apply {
                // The exact logo asset the Flutter shield shows
                // (assets/images/slogo.png), not the adaptive
                // launcher icon: that renders as a small logo on
                // a sharp-cornered #0F1B33 square inside the
                // rounded box (parity fix 2026-12-29).
                try {
                    assets.open(
                        "flutter_assets/assets/images/slogo.png",
                    ).use { setImageBitmap(BitmapFactory.decodeStream(it)) }
                } catch (_: Exception) {
                    try {
                        setImageDrawable(
                            packageManager.getApplicationIcon(packageName),
                        )
                    } catch (_: Exception) {
                        setImageResource(R.drawable.notification_logo)
                    }
                }
                scaleType = ImageView.ScaleType.FIT_CENTER
                contentDescription = "Masjedy"
                layoutParams = FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT,
                )
            })
        })
        content.addView(label(
            if (arabic) "التطبيق مقفول من قبل تطبيق مسجدي"
            else "Locked by Masjedy",
            28f, "#FFFFFF", bold = true,
        ).apply {
            setPadding(0, dp(28), 0, 0)
            setLineSpacing(0f, 1.35f)
        })
        content.addView(label(
            if (arabic) "روح صلي وتعال"
            else "Go pray, then come back",
            17f, "#A9BDD3",
        ).apply { setPadding(0, dp(10), 0, 0) })
        // Small heights / large fonts scroll the content; the
        // Enter and Close buttons stay pinned and reachable.
        root.addView(ScrollView(this).apply {
            isFillViewport = true
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f,
            )
            addView(content)
        })
        root.addView(actionButton(
            if (arabic) "دخول" else "Enter",
            "#0E9488", "#FFFFFF", radiusDp = 28, minHeightDp = 56,
            textSizeSp = 18f, topMarginDp = 20,
        ) {
            // Enter: Masjedy opens on its rich themed screen.
            // If the launch is refused, stay on the shield
            // instead of dropping the user into the locked app.
            AppLockManager.markPendingFlow(this)
            try {
                startActivity(Intent(this, MainActivity::class.java).apply {
                    addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP,
                    )
                    putExtra("app_lock_flow", true)
                })
                hideOverlay()
            } catch (_: Exception) {
                // Shield stays up; Close still works.
            }
        })
        root.addView(actionButton(
            if (arabic) "إغلاق" else "Close",
            "#00000000", "#A9BDD3", radiusDp = 28, minHeightDp = 52,
            textSizeSp = 17f, topMarginDp = 6, semibold = true,
        ) {
            // Close: leave to home; the lock stays armed and
            // the shield returns on the next open of this app.
            closedPackage = foregroundPackage()
            closedPackageUntilMs = System.currentTimeMillis() + 2_500L
            hideOverlay()
            try {
                startActivity(Intent(Intent.ACTION_MAIN).apply {
                    addCategory(Intent.CATEGORY_HOME)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                })
            } catch (_: Exception) {
                // Suppression above still prevents an instant
                // re-show over the same app.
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
            // Focusable so TalkBack can reach Enter/Close;
            // BACK is consumed below (QA-C11/C20).
            0,
            PixelFormat.TRANSLUCENT,
        )
        // Match the Flutter shield's SafeArea: insets add to the
        // 24/28 padding instead of the logo sliding under the
        // status bar / gesture bar (parity fix 2026-12-29).
        root.setOnApplyWindowInsetsListener { view, insets ->
            val top: Int
            val bottom: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bars = insets.getInsets(
                    WindowInsets.Type.systemBars(),
                )
                top = bars.top
                bottom = bars.bottom
            } else {
                @Suppress("DEPRECATION")
                top = insets.systemWindowInsetTop
                @Suppress("DEPRECATION")
                bottom = insets.systemWindowInsetBottom
            }
            view.setPadding(dp(36), dp(24) + top, dp(36), dp(28) + bottom)
            insets
        }
        root.isFocusable = true
        root.isFocusableInTouchMode = true
        root.setOnKeyListener { _, keyCode, _ ->
            keyCode == KeyEvent.KEYCODE_BACK ||
                keyCode == KeyEvent.KEYCODE_MENU
        }
        val wm = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        try {
            wm.addView(root, params)
        } catch (e: Exception) {
            overlay = null
            overlayRoot = null
            if (AppLockManager.lastError(this) != "overlay_failed") {
                AppLockManager.setLastError(this, "overlay_failed")
                AppLockManager.notifyLockFailure(this, "overlay_failed")
            }
            return
        }
        root.requestFocus()
        AppLockManager.clearLastErrorIf(this, "overlay_failed")
        overlay = root
        overlayRoot = root
    }

    private var overlayRoot: View? = null

    private fun hideOverlay() {
        val root = overlayRoot
        overlay = null
        overlayRoot = null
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
        val arabic = arabic()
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
