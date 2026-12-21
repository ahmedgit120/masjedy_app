class TimeFormatHelper {
  /// Formats a strict `HH:mm` (00-23:00-59) string. Anything else is
  /// returned unchanged rather than mangled into a fake time.
  static String format(String hhmm, bool use24Hour) {
    final parts = hhmm.trim().split(':');
    if (parts.length != 2) return hhmm;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return hhmm;
    }
    final mm = m.toString().padLeft(2, '0');
    if (use24Hour) return '${h.toString().padLeft(2, '0')}:$mm';
    final period = h < 12 ? 'AM' : 'PM';
    final h12 = h == 0 ? 12 : (h > 12 ? h - 12 : h);
    return '$h12:$mm $period';
  }
}
