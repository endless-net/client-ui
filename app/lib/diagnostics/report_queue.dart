import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// One writer per OS user. The adapter must protect the bytes at rest and
/// atomically replace the previous value before completing the write.
abstract interface class PrivateReportQueueStorage {
  Future<String?> read(int maxBytes);
  Future<void> replace(String contents);
}

enum ReportAttemptOutcome { accepted, retryable, unknown, rejected }

typedef ReportDelivery = ({ReportAttemptOutcome outcome, String? number});
typedef QueuedReportStatus = ({
  String id,
  DateTime expiresAt,
  bool sending,
  ReportAttemptOutcome? outcome,
  String? number,
});

typedef ReportAttempt = ({
  String id,
  int number,
  DateTime expiresAt,
  Uint8List key,
  Uint8List snapshot,
});

class ReportQueue {
  ReportQueue(this._storage, {this.origin, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const capacity = 3;
  static const maxSnapshotBytes = 256 * 1024;
  static const maxAttempts = 5;
  static const _maxOutcomes = 6;
  static const lifetime = Duration(hours: 24);
  static const attemptTimeout = Duration(seconds: 15);
  static const _maxStoredBytes = 1100 * 1024;
  final PrivateReportQueueStorage _storage;
  final String? origin;
  final DateTime Function() _clock;
  final _random = Random.secure();
  var _busy = false;
  (String, int)? _active;

  /// This operation is called only after the user separately confirms queuing
  /// the exact bytes corresponding to the report shown in the preview.
  Future<String> enqueue(
    Uint8List confirmedSnapshot, {
    Uint8List? submissionKey,
  }) {
    if (confirmedSnapshot.isEmpty ||
        confirmedSnapshot.length > maxSnapshotBytes ||
        (submissionKey != null && submissionKey.length != 32)) {
      throw ArgumentError('invalid report size');
    }
    final snapshot = base64Encode(confirmedSnapshot);
    return _change((records, now) {
      final key = base64UrlEncode(
        submissionKey ?? List<int>.generate(32, (_) => _random.nextInt(256)),
      );
      for (final entry in records.entries) {
        if (entry.value.key == key && entry.value.snapshot == snapshot) {
          return entry.key;
        }
      }
      if (records.values.where((item) => item.outcome == null).length >=
          capacity) {
        throw StateError('report queue is full');
      }
      final id = base64UrlEncode(
        List<int>.generate(16, (_) => _random.nextInt(256)),
      );
      records[id] = _QueuedReport(
        key: key,
        snapshot: snapshot,
        expires: now.add(lifetime),
        nextAttempt: now,
      );
      return id;
    });
  }

  Future<bool> cancel(String id) => _change((records, _) {
    if (_active?.$1 == id) return false;
    return records.remove(id) != null;
  });

  Future<List<QueuedReportStatus>> statuses() => _change(
    (records, _) => [
      for (final entry in records.entries)
        (
          id: entry.key,
          expiresAt: entry.value.expires,
          sending: _active?.$1 == entry.key,
          outcome: entry.value.outcome,
          number: entry.value.receipt,
        ),
    ],
  );

  /// Persist the attempt budget before handing bytes to the network layer.
  /// The transport must use the earlier of [attemptTimeout] and the expiry
  /// deadline, and finish this attempt once.
  Future<ReportAttempt?> beginAttempt() async {
    final attempt = await _change<ReportAttempt?>(
      (records, now) {
        if (_active != null) return null;
        for (final entry in records.entries) {
          final item = entry.value;
          if (item.outcome != null ||
              item.attempts >= maxAttempts ||
              now.isBefore(item.nextAttempt)) {
            continue;
          }
          item.attempts++;
          item.nextAttempt = now.add(
            attemptTimeout + Duration(seconds: 15 << (item.attempts - 1)),
          );
          return (
            id: entry.key,
            number: item.attempts,
            expiresAt: item.expires,
            key: base64Url.decode(item.key).asUnmodifiableView(),
            snapshot: base64Decode(item.snapshot).asUnmodifiableView(),
          );
        }
        return null;
      },
      afterWrite: (attempt) {
        if (attempt != null) _active = (attempt.id, attempt.number);
      },
    );
    return attempt;
  }

  Future<bool> complete(
    ReportAttempt attempt,
    ReportAttemptOutcome outcome, {
    String? receipt,
  }) => _change(
    (records, _) {
      if (_active != (attempt.id, attempt.number)) {
        return false;
      }
      final item = records[attempt.id];
      if (item != null &&
          (outcome == ReportAttemptOutcome.accepted ||
              outcome == ReportAttemptOutcome.rejected ||
              item.attempts == maxAttempts)) {
        item.finish(
          outcome == ReportAttemptOutcome.retryable
              ? ReportAttemptOutcome.unknown
              : outcome,
          receipt,
        );
      }
      return true;
    },
    afterWrite: (matched) {
      if (matched) _active = null;
    },
  );

  Future<T> _change<T>(
    T Function(Map<String, _QueuedReport>, DateTime) update, {
    void Function(T)? afterWrite,
  }) async {
    if (_busy) throw StateError('report queue is busy');
    _busy = true;
    try {
      final saved = await _storage.read(_maxStoredBytes);
      final now = _clock().toUtc();
      final records = _decode(saved, now);
      final result = update(records, now);
      final outcomes = records.entries
          .where((entry) => entry.value.outcome != null)
          .map((entry) => entry.key)
          .toList();
      for (final id in outcomes.take(max(0, outcomes.length - _maxOutcomes))) {
        records.remove(id);
      }
      final encoded = jsonEncode({
        'version': 1,
        if (origin != null) 'origin': origin,
        'reports': records.map((key, item) => MapEntry(key, item.toJson())),
      });
      if (saved != encoded) await _storage.replace(encoded);
      afterWrite?.call(result);
      return result;
    } finally {
      _busy = false;
    }
  }

  Map<String, _QueuedReport> _decode(String? encoded, DateTime now) {
    if (encoded == null) return {};
    if (encoded.length > _maxStoredBytes) throw const FormatException();
    final parsed = jsonDecode(encoded);
    if (parsed is! Map<String, Object?> || parsed['version'] != 1) {
      throw const FormatException();
    }
    if (parsed['origin'] != origin) return {};
    final reports = parsed['reports'];
    if (reports is! Map<String, Object?> ||
        reports.length > capacity + _maxOutcomes) {
      throw const FormatException();
    }
    final result = <String, _QueuedReport>{};
    for (final entry in reports.entries) {
      final data = entry.value;
      if (entry.key.length != 24 ||
          base64Url.decode(entry.key).length != 16 ||
          data is! Map<String, Object?>) {
        throw const FormatException();
      }
      final key = data['key'];
      final snapshot = data['snapshot'];
      final attempts = data['attempts'];
      final expires = _time(data['expires']);
      final nextAttempt = _time(data['nextAttempt']);
      final outcomeName = data['outcome'];
      final outcome = switch (outcomeName) {
        'accepted' => ReportAttemptOutcome.accepted,
        'rejected' => ReportAttemptOutcome.rejected,
        'unknown' => ReportAttemptOutcome.unknown,
        null => null,
        _ => throw const FormatException(),
      };
      final receipt = data['receipt'];
      if (key is! String ||
          snapshot is! String ||
          (outcome == null
              ? key.length != 44 ||
                    base64Url.decode(key).length != 32 ||
                    snapshot.isEmpty ||
                    base64Decode(snapshot).length > maxSnapshotBytes
              : key.isNotEmpty || snapshot.isNotEmpty) ||
          (receipt != null &&
              (outcome != ReportAttemptOutcome.accepted ||
                  receipt is! String ||
                  !RegExp(r'^[A-Za-z0-9-]{1,80}$').hasMatch(receipt))) ||
          attempts is! int ||
          attempts < 0 ||
          attempts > maxAttempts ||
          expires.isAfter(now.add(lifetime))) {
        throw const FormatException();
      }
      if (now.isBefore(expires)) {
        final item = _QueuedReport(
          key: key,
          snapshot: snapshot,
          attempts: attempts,
          expires: expires,
          nextAttempt: nextAttempt,
        );
        if (outcome != null) {
          item.finish(outcome, receipt as String?);
        } else if (attempts == maxAttempts &&
            _active?.$1 != entry.key &&
            !now.isBefore(nextAttempt)) {
          item.finish(ReportAttemptOutcome.unknown, null);
        }
        result[entry.key] = item;
      }
    }
    return result;
  }

  static DateTime _time(Object? value) {
    if (value is! String) throw const FormatException();
    return DateTime.parse(value).toUtc();
  }
}

class _QueuedReport {
  _QueuedReport({
    required this.key,
    required this.snapshot,
    required this.expires,
    required this.nextAttempt,
    this.attempts = 0,
  });

  String key;
  String snapshot;
  final DateTime expires;
  DateTime nextAttempt;
  int attempts;
  ReportAttemptOutcome? outcome;
  String? receipt;

  void finish(ReportAttemptOutcome result, String? number) {
    outcome = result;
    receipt = number;
    key = '';
    snapshot = '';
  }

  Map<String, Object> toJson() => {
    'key': key,
    'snapshot': snapshot,
    'expires': expires.toIso8601String(),
    'nextAttempt': nextAttempt.toIso8601String(),
    'attempts': attempts,
    if (outcome != null) 'outcome': outcome!.name,
    'receipt': ?receipt,
  };
}
