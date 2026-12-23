/// Generation guard against async writes landing after delete-my-data.
///
/// Delete bumps the epoch before wiping. Long-running operations
/// capture the epoch when they start and re-check it before writing
/// or emitting; a result computed from pre-delete data must never
/// resurrect location/cache/notifications after the wipe.
class DataEpoch {
  DataEpoch._();

  static int _current = 0;

  static int get current => _current;

  static void bump() => _current++;

  static bool isCurrent(int epoch) => epoch == _current;
}
