package com.example.mosques_app.widgets

import android.content.Context
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Phase 9: reads the payload Dart publishes on every prayer
 * schedule (lib/core/services/home_widget_service.dart) directly
 * from shared_preferences' on-disk file. No coordinates are in the
 * payload — only prayer instants, the place's IANA timezone and the
 * app language.
 */
data class WidgetPrayer(val name: String, val epochMs: Long)

data class WidgetPayload(
    val language: String,
    val timezone: String,
    val days: List<List<WidgetPrayer>>,
) {
    val flat: List<WidgetPrayer> get() = days.flatten().sortedBy { it.epochMs }

    fun next(nowMs: Long): WidgetPrayer? = flat.firstOrNull { it.epochMs > nowMs }

    /** Today's row set: the day containing [nowMs], else the first
     *  future day, else null (payload exhausted -> stale state). */
    fun currentDay(nowMs: Long): List<WidgetPrayer>? {
        for (day in days) {
            if (day.isNotEmpty() && day.last().epochMs > nowMs) return day
        }
        return null
    }

    val isArabic: Boolean get() = language == "ar"

    /** True when [epochMs] is on a later calendar day than
     *  [nowMs] at the prayer place (payload timezone): after Isha
     *  the next Fajr / rolled table are tomorrow's and must be
     *  labelled, not shown as today's. */
    fun isTomorrow(epochMs: Long, nowMs: Long): Boolean {
        val tz = if (timezone.isNotEmpty()) TimeZone.getTimeZone(timezone)
            else TimeZone.getDefault()
        fun dayStart(ms: Long): Long {
            val c = Calendar.getInstance(tz)
            c.timeInMillis = ms
            c.set(Calendar.HOUR_OF_DAY, 0); c.set(Calendar.MINUTE, 0)
            c.set(Calendar.SECOND, 0); c.set(Calendar.MILLISECOND, 0)
            return c.timeInMillis
        }
        return dayStart(epochMs) > dayStart(nowMs)
    }
}

object PrayerWidgetData {
    // shared_preferences Android storage: file "FlutterSharedPreferences",
    // every key prefixed "flutter.".
    private const val PREFS_FILE = "FlutterSharedPreferences"
    private const val PAYLOAD_KEY = "flutter.widget_payload_v1"

    fun load(context: Context): WidgetPayload? {
        return try {
            val raw = context
                .getSharedPreferences(PREFS_FILE, Context.MODE_PRIVATE)
                .getString(PAYLOAD_KEY, null) ?: return null
            parse(raw)
        } catch (_: Exception) {
            null
        }
    }

    fun parse(raw: String): WidgetPayload? {
        return try {
            val root = JSONObject(raw)
            if (root.optInt("v") != 1) return null
            val daysJson = root.optJSONArray("days") ?: return null
            val days = mutableListOf<List<WidgetPrayer>>()
            for (i in 0 until daysJson.length()) {
                val prayersJson = daysJson.getJSONObject(i).optJSONArray("prayers")
                    ?: return null
                val day = mutableListOf<WidgetPrayer>()
                for (j in 0 until prayersJson.length()) {
                    val p = prayersJson.getJSONObject(j)
                    day.add(WidgetPrayer(p.getString("name"), p.getLong("epochMs")))
                }
                if (day.isNotEmpty()) days.add(day)
            }
            if (days.isEmpty()) return null
            WidgetPayload(
                language = if (root.optString("language") == "ar") "ar" else "en",
                timezone = root.optString("timezone"),
                days = days,
            )
        } catch (_: Exception) {
            null
        }
    }

    fun localizedName(name: String, arabic: Boolean): String {
        if (!arabic) return name
        return when (name) {
            "Fajr" -> "الفجر"
            "Sunrise" -> "الشروق"
            "Dhuhr" -> "الظهر"
            "Asr" -> "العصر"
            "Maghrib" -> "المغرب"
            "Isha" -> "العشاء"
            else -> name
        }
    }

    fun nextLabel(arabic: Boolean): String = if (arabic) "الصلاة التالية" else "Next prayer"

    fun tomorrowLabel(arabic: Boolean): String = if (arabic) "غدًا" else "Tomorrow"

    fun emptyLabel(arabic: Boolean): String =
        if (arabic) "افتح مسجدي لتحديث المواقيت" else "Open Masjedy to update prayer times"

    /** Wall-clock time at the prayer place (payload timezone), so a
     *  manually picked city shows its own times, like the app. */
    fun formatTime(epochMs: Long, payload: WidgetPayload): String {
        val locale = if (payload.isArabic) Locale("ar") else Locale.ENGLISH
        val fmt = SimpleDateFormat("h:mm a", locale)
        if (payload.timezone.isNotEmpty()) {
            fmt.timeZone = TimeZone.getTimeZone(payload.timezone)
        }
        return fmt.format(Date(epochMs))
    }
}
