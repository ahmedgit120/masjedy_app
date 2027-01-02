/// Pure countdown computation for the home prayer card.
///
/// [now] MUST be the wall-clock time at the prayer location (see
/// TimezoneResolver.nowAt), never the device time: with a manually
/// picked city in another timezone, device time would highlight the
/// wrong prayer and count down to the wrong target.
class PrayerCountdownSnapshot {
  final int currentIndex;
  final int nextIndex;
  final Duration remaining;

  /// Time elapsed since the current prayer began (Ahmed 2027-01-02:
  /// Home shows «مضى من الوقت» only).
  final Duration elapsed;

  const PrayerCountdownSnapshot({
    required this.currentIndex,
    required this.nextIndex,
    required this.remaining,
    this.elapsed = Duration.zero,
  });
}

/// [times] are "HH:mm" clock times in prayer order (Fajr..Isha) at the
/// prayer location. Isha may cross midnight at high latitudes
/// (e.g. 00:30, i.e. before Fajr on the clock); it is normalised to
/// the following night so 23:00 still counts down to it and 00:10 is
/// still Maghrib's period, not Isha's.
PrayerCountdownSnapshot computePrayerCountdown({
  required List<String> times,
  required DateTime now,
}) {
  int mins(String t) {
    final parts = t.split(':');
    if (parts.length < 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  const day = 24 * 60;
  // Unwrap post-midnight entries (Maghrib and/or Isha at high
  // latitudes) onto the following night.
  final starts = <int>[];
  for (final t in times) {
    var v = mins(t);
    // Equal adjacent minutes (polar) stay; only earlier unwraps.
    while (starts.isNotEmpty && v < starts.last) {
      v += day;
    }
    starts.add(v);
  }

  var nowMin = now.hour * 60 + now.minute;
  // Before Fajr we are still in last night's period (Isha, or Maghrib
  // when Isha itself is after midnight).
  if (nowMin < starts.first) nowMin += day;

  var current = starts.length - 1;
  for (var i = 0; i < starts.length; i++) {
    if (nowMin >= starts[i]) current = i;
  }
  // nowMin beyond every start (normal Isha, after midnight) keeps
  // current = Isha; nowMin before a post-midnight Isha but after
  // Maghrib keeps current = Maghrib. Both fall out of the loop.
  final next = (current + 1) % starts.length;
  var nextStart = starts[next];
  if (nextStart <= nowMin) nextStart += day;

  final nowSec = nowMin * 60 + now.second;
  var diffSec = nextStart * 60 - nowSec;
  if (diffSec < 0) diffSec = 0;
  var elapsedSec = nowSec - starts[current] * 60;
  if (elapsedSec < 0) elapsedSec = 0;
  return PrayerCountdownSnapshot(
    currentIndex: current,
    nextIndex: next,
    remaining: Duration(seconds: diffSec),
    elapsed: Duration(seconds: elapsedSec),
  );
}
