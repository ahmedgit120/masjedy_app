package com.example.mosques_app.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import com.example.mosques_app.MainActivity
import com.example.mosques_app.R

/**
 * Phase 9 Android home-screen widgets.
 *
 * Refresh model (honest limits): Dart republishes the payload on
 * every schedule/reschedule and, in the foreground, broadcasts an
 * update through MainActivity's home_widget channel. From the
 * background isolate there is no channel, so the launcher redraws
 * on updatePeriodMillis (30 min, the platform minimum). Between
 * redraws the countdown is a Chronometer and ticks every second;
 * the next-prayer name/time can lag at most one update period
 * after a prayer passes if the app was never opened — the
 * chronometer reaching zero is the visible cue, and opening the
 * app (or the next maintenance reschedule + period) corrects it.
 */
abstract class BasePrayerWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, buildViews(context))
        }
    }

    protected abstract fun buildViews(context: Context): RemoteViews

    protected fun openAppIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    companion object {
        /** Foreground immediate redraw, called from MainActivity's
         *  home_widget channel after Dart publishes/clears. */
        fun requestUpdate(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            for (cls in listOf(
                NextPrayerWidgetProvider::class.java,
                PrayerTimesWidgetProvider::class.java,
            )) {
                val ids = manager.getAppWidgetIds(ComponentName(context, cls))
                if (ids.isEmpty()) continue
                val intent = Intent(context, cls).apply {
                    action = AppWidgetManager.ACTION_APPWIDGET_UPDATE
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids)
                }
                context.sendBroadcast(intent)
            }
        }
    }
}

/** Small widget: next prayer name, its time, live countdown. */
class NextPrayerWidgetProvider : BasePrayerWidgetProvider() {
    override fun buildViews(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_next_prayer)
        views.setOnClickPendingIntent(R.id.widget_root, openAppIntent(context))
        val payload = PrayerWidgetData.load(context)
        val now = System.currentTimeMillis()
        val next = payload?.next(now)
        if (payload == null || next == null) {
            views.setTextViewText(
                R.id.widget_next_label,
                PrayerWidgetData.emptyLabel(payload?.isArabic ?: false),
            )
            views.setViewVisibility(R.id.widget_next_name, View.GONE)
            views.setViewVisibility(R.id.widget_next_time, View.GONE)
            views.setViewVisibility(R.id.widget_countdown, View.GONE)
            return views
        }
        views.setViewVisibility(R.id.widget_next_name, View.VISIBLE)
        views.setViewVisibility(R.id.widget_next_time, View.VISIBLE)
        views.setViewVisibility(R.id.widget_countdown, View.VISIBLE)
        views.setTextViewText(
            R.id.widget_next_label,
            if (payload.isTomorrow(next.epochMs, now)) {
                PrayerWidgetData.nextLabel(payload.isArabic) + " · " +
                    PrayerWidgetData.tomorrowLabel(payload.isArabic)
            } else {
                PrayerWidgetData.nextLabel(payload.isArabic)
            },
        )
        views.setTextViewText(
            R.id.widget_next_name,
            PrayerWidgetData.localizedName(next.name, payload.isArabic),
        )
        views.setTextViewText(
            R.id.widget_next_time,
            PrayerWidgetData.formatTime(next.epochMs, payload),
        )
        val base = SystemClock.elapsedRealtime() + (next.epochMs - now)
        views.setChronometer(R.id.widget_countdown, base, null, true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            views.setChronometerCountDown(R.id.widget_countdown, true)
        }
        return views
    }
}

/** Medium widget: today's six times, next one highlighted gold. */
class PrayerTimesWidgetProvider : BasePrayerWidgetProvider() {
    private val rowIds = listOf(
        R.id.widget_row_0, R.id.widget_row_1, R.id.widget_row_2,
        R.id.widget_row_3, R.id.widget_row_4, R.id.widget_row_5,
    )
    private val nameIds = listOf(
        R.id.widget_name_0, R.id.widget_name_1, R.id.widget_name_2,
        R.id.widget_name_3, R.id.widget_name_4, R.id.widget_name_5,
    )
    private val timeIds = listOf(
        R.id.widget_time_0, R.id.widget_time_1, R.id.widget_time_2,
        R.id.widget_time_3, R.id.widget_time_4, R.id.widget_time_5,
    )

    override fun buildViews(context: Context): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_prayer_times)
        views.setOnClickPendingIntent(R.id.widget_root, openAppIntent(context))
        val payload = PrayerWidgetData.load(context)
        val now = System.currentTimeMillis()
        val day = payload?.currentDay(now)
        if (payload == null || day == null) {
            views.setTextViewText(
                R.id.widget_title,
                PrayerWidgetData.emptyLabel(payload?.isArabic ?: false),
            )
            for (row in rowIds) views.setViewVisibility(row, View.GONE)
            return views
        }
        val next = payload.next(now)
        val title = if (payload.isArabic) "مواقيت الصلاة" else "Prayer times"
        views.setTextViewText(
            R.id.widget_title,
            // After Isha currentDay rolls to tomorrow: say so.
            if (day.isNotEmpty() && payload.isTomorrow(day.first().epochMs, now)) {
                title + " · " + PrayerWidgetData.tomorrowLabel(payload.isArabic)
            } else {
                title
            },
        )
        for (i in rowIds.indices) {
            val prayer = day.getOrNull(i)
            if (prayer == null) {
                views.setViewVisibility(rowIds[i], View.GONE)
                continue
            }
            views.setViewVisibility(rowIds[i], View.VISIBLE)
            val isNext = next != null && prayer.epochMs == next.epochMs &&
                prayer.name == next.name
            val color = if (isNext) 0xFFD4AF52.toInt() else 0xFFE4E0D6.toInt()
            views.setTextViewText(
                nameIds[i],
                PrayerWidgetData.localizedName(prayer.name, payload.isArabic),
            )
            views.setTextViewText(
                timeIds[i],
                PrayerWidgetData.formatTime(prayer.epochMs, payload),
            )
            views.setTextColor(nameIds[i], color)
            views.setTextColor(timeIds[i], color)
        }
        return views
    }
}
