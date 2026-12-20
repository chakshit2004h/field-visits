import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import 'visit_store.dart';

abstract interface class VisitTransport {
  Future<void> send(Visit visit);
}

class LocalVisitTransport implements VisitTransport {
  LocalVisitTransport(this.store, this.connectivity);

  final VisitStore store;
  final Connectivity connectivity;

  @override
  Future<void> send(Visit visit) async {
    final connections = await connectivity.checkConnectivity();
    if (connections.every(
      (connection) => connection == ConnectivityResult.none,
    )) {
      throw const _Offline();
    }
    await store.recordStubReceipt(visit);
  }
}

class _Offline implements Exception {
  const _Offline();
}

class VisitSync {
  VisitSync({
    required this.store,
    required this.transport,
    required this.onSynced,
    this.retryDelays = const [
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 16),
      Duration(seconds: 30),
    ],
  }) : assert(retryDelays.isNotEmpty);

  final VisitStore store;
  final VisitTransport transport;
  final VoidCallback onSynced;
  final List<Duration> retryDelays;

  Timer? _timer;
  Future<void>? _running;
  bool _runAgain = false;
  bool _active = true;
  int _delayIndex = 0;

  void setActive(bool active) {
    _active = active;
    _timer?.cancel();
    if (active) unawaited(retry());
  }

  Future<void> retry() {
    if (!_active) return Future.value();
    _timer?.cancel();
    _runAgain = true;
    return _running ??= _drain();
  }

  Future<void> _drain() async {
    var failed = false;
    try {
      while (_active && _runAgain) {
        _runAgain = false;
        failed = await _sendPending();
      }
    } finally {
      _running = null;
      if (!failed) _delayIndex = 0;
      if (failed && _active) {
        _timer = Timer(retryDelays[_delayIndex], retry);
        if (_delayIndex < retryDelays.length - 1) _delayIndex++;
      }
    }
  }

  Future<bool> _sendPending() async {
    final List<Visit> visits;
    try {
      visits = await store.pending();
    } on Exception {
      return true;
    }

    var failed = false;
    var changed = false;
    for (final visit in visits) {
      if (!_active) break;
      try {
        await transport.send(visit);
        await store.markSynced(visit.id);
        changed = true;
      } on Exception {
        failed = true;
      }
    }
    if (changed) onSynced();
    return failed;
  }
}
