package com.masjedy.app.timechange;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

import androidx.annotation.Keep;
import androidx.work.Constraints;
import androidx.work.Data;
import androidx.work.ExistingWorkPolicy;
import androidx.work.NetworkType;
import androidx.work.OneTimeWorkRequest;
import androidx.work.WorkManager;

import dev.fluttercommunity.workmanager.BackgroundWorker;

/**
 * Enqueues the existing WorkManager prayer-notification reschedule
 * when the device clock or timezone changes.
 *
 * Why this exists: prayer alarms are absolute instants scheduled
 * through flutter_local_notifications (AlarmManager.setAlarmClock).
 * After travel (TIMEZONE_CHANGED) or a clock correction (TIME_SET)
 * with the app closed, the pre-scheduled horizon keeps firing at
 * the old instants. flutter_local_notifications 21's
 * ScheduledNotificationBootReceiver ignores both actions (verified
 * in its source: it handles only BOOT_COMPLETED /
 * MY_PACKAGE_REPLACED / QUICKBOOT), so recovery previously waited
 * for the next app open or the 6-hourly WorkManager maintenance.
 *
 * This receiver contains NO scheduling logic. It enqueues exactly
 * the one-off unique work that Dart's
 * BackgroundRescheduleService.registerTasks() registers — same
 * unique name, same task name, same worker class, same input-data
 * shape the workmanager plugin itself builds — so the existing
 * rescheduleCallbackDispatcher / _rescheduleAll() path (permission
 * gate, onboarding/delete-my-data gate, travel re-fix, horizon
 * rebuild) runs unchanged. Consequences of sharing the unique
 * name, all intended:
 *   - REPLACE coalesces a TIME_SET + TIMEZONE_CHANGED pair (and
 *     repeated automatic-timezone flips while travelling) into a
 *     single run, and supersedes a still-pending or already-running
 *     one-off that started under the old clock/timezone.
 *   - cancelTasks() (delete-my-data) cancels receiver-enqueued
 *     work too; and even if a run slips through, the Dart-side
 *     onboarding gate refuses to schedule after a wipe.
 *   - The periodic 6-hour maintenance (different unique name) is
 *     untouched and remains the backstop.
 *
 * CONTRACT: UNIQUE_NAME / TASK_NAME below must stay identical to
 * BackgroundRescheduleService.oneOffUniqueName / oneOffTaskName in
 * lib/core/services/background_reschedule_service.dart.
 * test/timezone_receiver_contract_test.dart pins both sides.
 *
 * Manifest/exported: declared with android:exported="false". Both
 * actions are protected system broadcasts (only the system can
 * send them; other apps cannot spoof them) and are on Android's
 * implicit-broadcast exemption list, so a manifest receiver still
 * receives them on API 26+ with the app closed, and the system
 * delivers its own broadcasts to exported=false receivers —
 * exported=false only blocks other apps. Android 12+ requires the
 * explicit exported attribute when an intent-filter is present.
 *
 * Prerequisites / honest limits:
 *   - The Dart callback handle must exist: Workmanager().initialize
 *     (main.dart) stores it on app open, so the app must have been
 *     opened at least once since install. Before that, the worker
 *     fails to resolve the callback and the periodic/app-open paths
 *     are the recovery — same limit as the Dart-registered one-off.
 *   - Force-stopped apps receive no broadcasts and run no
 *     WorkManager until next opened (platform rule, no workaround).
 *   - WorkManager is inexact: in Doze or under aggressive OEM
 *     battery management the run can be deferred; until it runs,
 *     the old horizon keeps firing. This receiver narrows the
 *     travel/clock-change window from up to ~6 hours to "as soon as
 *     WorkManager runs", it does not make it instant or exact.
 *   - Build: the app module needs androidx.work on its compile
 *     classpath. workmanager_android declares it as
 *     `implementation` (not `api`), so it is present at runtime
 *     but NOT visible when compiling this file. Add to
 *     android/app/build.gradle(.kts) dependencies, matching the
 *     plugin's version (2.11.2 for workmanager_android 0.9.2):
 *         implementation "androidx.work:work-runtime:2.11.2"
 *     BackgroundWorker itself needs no extra dependency: it is a
 *     class of the workmanager_android plugin project, which the
 *     app module already depends on.
 *   - NOT yet verified on a real device. Checklist:
 *     docs/timezone-receiver-device-test-plan.md.
 *
 * The package is deliberately self-contained (the isolated tree
 * this was written in has no app namespace/gradle files to match);
 * moving the class into the app's own package only requires
 * updating the fully-qualified name in AndroidManifest.xml.
 */
@Keep
public class TimeChangeReceiver extends BroadcastReceiver {

  private static final String TAG = "TimeChangeReceiver";

  // Must match BackgroundRescheduleService.oneOffUniqueName /
  // oneOffTaskName (see class doc). Pinned by
  // test/timezone_receiver_contract_test.dart.
  static final String UNIQUE_NAME = "prayerNotificationReschedule";
  static final String TASK_NAME = "prayerNotificationReschedule";

  @Override
  public void onReceive(Context context, Intent intent) {
    String action = intent == null ? null : intent.getAction();
    // ACTION_TIME_CHANGED's value is "android.intent.action.TIME_SET";
    // there is no ACTION_TIME_SET constant.
    if (!Intent.ACTION_TIME_CHANGED.equals(action)
        && !Intent.ACTION_TIMEZONE_CHANGED.equals(action)) {
      return;
    }
    try {
      // Same request the workmanager plugin builds for Dart's
      // registerOneOffTask(uniqueName, taskName, constraints:
      // networkType notRequired), minus the 1-minute initial delay
      // Dart uses at registration time: after a clock/timezone
      // change the horizon is already wrong, so run as soon as
      // WorkManager allows. No payload: Dart registers none, and
      // the dispatcher ignores inputData.
      OneTimeWorkRequest request =
          new OneTimeWorkRequest.Builder(BackgroundWorker.class)
              .setInputData(
                  new Data.Builder()
                      .putString(BackgroundWorker.DART_TASK_KEY, TASK_NAME)
                      .build())
              .setConstraints(
                  new Constraints.Builder()
                      .setRequiredNetworkType(NetworkType.NOT_REQUIRED)
                      .build())
              .build();
      WorkManager.getInstance(context.getApplicationContext())
          .enqueueUniqueWork(UNIQUE_NAME, ExistingWorkPolicy.REPLACE, request);
      Log.i(TAG, "Enqueued prayer reschedule after " + action);
    } catch (Exception e) {
      // Never crash the process over a time change. If enqueueing
      // fails (e.g. WorkManager not initialized), recovery falls
      // back to app open / the 6-hourly maintenance, as before.
      Log.e(TAG, "Failed to enqueue prayer reschedule after " + action, e);
    }
  }
}
