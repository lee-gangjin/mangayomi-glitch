import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

class DownloadDispatcher {
  DownloadDispatcher({
    required this.load,
    required this.run,
    required this.allowed,
    required this.onError,
    this.limit = 4,
  }) : assert(limit > 0);

  final Future<List<int>> Function() load;
  final Future<void> Function(int) run;
  final Future<bool> Function() allowed;
  final void Function(Object, StackTrace) onError;
  final int limit;
  final _active = <int>{};
  final _attempted = <int>{};
  bool _pumping = false, _again = false, _closed = false;
  int get activeCount => _active.length;

  void retry(int id) {
    _attempted.remove(id);
    wake();
  }

  void close() => _closed = true;

  void wake({bool retry = false}) {
    if (_closed) return;
    if (retry) _attempted.clear();
    _again = true;
    if (!_pumping) unawaited(_pump());
  }

  Future<void> _pump() async {
    _pumping = true;
    try {
      do {
        _again = false;
        if (_closed || _active.length >= limit || !await allowed() || _closed) {
          break;
        }
        final ids = await load();
        if (_closed || !await allowed()) break;
        final remaining = ids.toSet();
        _attempted.removeWhere(
          (id) => !_active.contains(id) && !remaining.contains(id),
        );
        for (final id in ids) {
          if (_active.length >= limit) break;
          if (_active.contains(id) || !_attempted.add(id)) continue;
          _active.add(id);
          unawaited(_execute(id));
        }
      } while (_again);
    } catch (error, stack) {
      onError(error, stack);
    } finally {
      _pumping = false;
      if (_again) wake();
    }
  }

  Future<void> _execute(int id) async {
    try {
      await run(id);
    } catch (error, stack) {
      onError(error, stack);
    } finally {
      _active.remove(id);
      wake();
    }
  }
}

bool downloadNetworkReady(List<ConnectivityResult> network, bool wifiOnly) =>
    network.any((type) => type != ConnectivityResult.none) &&
    (!wifiOnly ||
        network.contains(ConnectivityResult.wifi) ||
        network.contains(ConnectivityResult.ethernet));
