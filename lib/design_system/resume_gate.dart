/// Gates resume-triggered refetches by elapsed time.
///
/// App-resume handlers should not refetch everything on every brief
/// backgrounding (notification shade, app switcher peek). Owners keep one
/// gate per refresh scope: call [shouldRefresh] on resume and
/// [markRefreshed] when a refresh actually starts (including manual or
/// first loads, so a resume right after one is also skipped).
class SadaResumeGate {
  SadaResumeGate({this.minInterval = const Duration(seconds: 30)});

  final Duration minInterval;
  DateTime? _lastRefresh;

  /// Test seam: widget tests run on fake time, [DateTime.now] does not.
  static DateTime Function() clock = DateTime.now;

  bool shouldRefresh([DateTime? now]) {
    final last = _lastRefresh;
    if (last == null) return true;
    return (now ?? clock()).difference(last) >= minInterval;
  }

  void markRefreshed([DateTime? now]) => _lastRefresh = now ?? clock();
}
