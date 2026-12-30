import 'dart:async';

import 'package:flutter/foundation.dart';

import '../platform/hs_brief.dart';

/// Today's copy of Health Supreme's brief, held above the list so scrolling
/// and tab changes do not read it again. Refreshed by the caller on start and
/// resume, and by itself at local midnight.
class HealthBrief extends ChangeNotifier {
  HealthBrief(this._reader, this._now) {
    _atMidnight();
  }

  final HsBriefReader _reader;
  final DateTime Function() _now;
  Timer? _midnight;
  HsBrief? _brief;
  int _asked = 0;
  bool _disposed = false;

  /// Staleness is judged when it is shown, not only when it was read.
  HsBrief? get brief {
    final b = _brief;
    return b == null || hsBriefStale(b, _now()) ? null : b;
  }

  Future<void> refresh() async {
    final turn = ++_asked;
    final b = await _reader.read();
    // Only the newest read counts.
    if (_disposed || turn != _asked) return;
    _brief = b;
    notifyListeners();
  }

  /// The day turns: yesterday's score becomes a dash without waiting for a
  /// new reply.
  void _atMidnight() {
    _midnight?.cancel();
    final n = _now().toLocal();
    _midnight = Timer(DateTime(n.year, n.month, n.day + 1).difference(n), () {
      notifyListeners();
      unawaited(refresh());
      _atMidnight();
    });
  }

  /// Back in the app: the clock may have jumped past the timer's midnight.
  void resumed() {
    _atMidnight();
    notifyListeners();
    unawaited(refresh());
  }

  @override
  void dispose() {
    _disposed = true;
    _midnight?.cancel();
    super.dispose();
  }
}
