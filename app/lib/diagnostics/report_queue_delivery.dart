import 'dart:async';

import 'package:flutter/foundation.dart';

import 'report_queue.dart';

class ReportQueueDelivery {
  ReportQueueDelivery(
    this._queue,
    this._submit,
    this._closeStorage, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    unawaited(_tick());
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      unawaited(_tick());
    });
  }

  final ReportQueue _queue;
  final Future<ReportDelivery> Function(Uint8List, Uint8List, Duration) _submit;
  final Future<void> Function() _closeStorage;
  final DateTime Function() _clock;
  final status = ValueNotifier<List<QueuedReportStatus>>([]);
  final unavailable = ValueNotifier(false);
  late final Timer _timer;
  Future<void> _storageOperation = Future.value();
  Future<void>? _attempt;
  Future<void>? _closing;
  bool _closed = false;

  Future<void> enqueue(Uint8List snapshot, Uint8List key) =>
      _serialize(() async {
        if (_closed || unavailable.value) throw StateError('queue unavailable');
        await _queue.enqueue(snapshot, submissionKey: key);
        await _refresh();
      });

  Future<bool> cancel(String id) => _serialize(() async {
    if (_closed || unavailable.value) return false;
    final removed = await _queue.cancel(id);
    await _refresh();
    return removed;
  });

  Future<T> _serialize<T>(Future<T> Function() operation) {
    final next = _storageOperation.then((_) => operation());
    _storageOperation = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _refresh() async {
    final rows = await _queue.statuses();
    if (!_closed) status.value = rows;
  }

  Future<void> _tick() async {
    if (_closed || unavailable.value || _attempt != null) return;
    final running = _deliver();
    _attempt = running;
    try {
      await running;
    } finally {
      _attempt = null;
    }
  }

  Future<void> _deliver() async {
    try {
      final attempt = await _serialize(() async {
        if (_closed) return null;
        final next = await _queue.beginAttempt();
        await _refresh();
        return next;
      });
      if (attempt == null || _closed) return;
      final remaining = attempt.expiresAt.difference(_clock());
      final timeout = remaining < ReportQueue.attemptTimeout
          ? remaining
          : ReportQueue.attemptTimeout;
      var delivery = (
        outcome: ReportAttemptOutcome.unknown,
        number: null as String?,
      );
      if (timeout > Duration.zero) {
        try {
          delivery = await _submit(attempt.snapshot, attempt.key, timeout);
        } on Exception {
          // A lost response keeps the original key and the retry budget.
        }
      }
      await _serialize(() async {
        await _queue.complete(
          attempt,
          delivery.outcome,
          receipt: delivery.number,
        );
        await _refresh();
      });
    } catch (_) {
      if (!_closed) unavailable.value = true;
    }
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    _timer.cancel();
    try {
      await _attempt;
      await _storageOperation;
      await _closeStorage();
    } finally {
      status.dispose();
      unavailable.dispose();
    }
  }
}
