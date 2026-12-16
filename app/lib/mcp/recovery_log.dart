import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../diagnostics/trace_id.dart';
import 'protocol.dart' show Json;

enum RecoveryEvent {
  readFailed,
  openingFailed,
  scheduled,
  reconnecting,
  recovered,
  uiStarted,
  uiStopped,
  previousUiExitUnconfirmed,
  connecting,
  connected,
  disconnected,
  connectRequested,
  disconnectRequested,
}

enum RecoveryStage {
  runtimeInfo,
  status,
  configuration,
  channel,
  storage,
  initialization,
  cleanup,
}

enum RecoveryCause {
  timeout,
  rpc,
  runtimeMismatch,
  missingMetadata,
  wrongInstance,
  invalidRevision,
  staleRevision,
  wrongProfile,
  unknown,
  authentication,
  unavailable,
  io,
  capacity,
  closed,
  configuration,
  invalid,
  missing,
  untrusted,
  busy,
  componentUnavailable,
  unsupportedPlatform,
}

typedef RecoveryRecord = ({
  DateTime time,
  RecoveryEvent event,
  RecoveryStage? stage,
  RecoveryCause? cause,
  int? rpcCode,
  int? delaySeconds,
  String? traceId,
});

final class RecoveryLog {
  RecoveryLog({this.onFailure, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final void Function(String, Object)? onFailure;
  final DateTime Function() _clock;
  static const _capacity = 256;
  static const _slotBytes = 512;
  static const reportHistoryWindow = Duration(hours: 24);
  final _entries = ListQueue<Json>();
  final _pending = ListQueue<RecoveryRecord>();
  final _stored = <int, DateTime>{};
  Timer? _expiryTimer;
  bool _expiryRequested = false;
  RandomAccessFile? _file;
  Future<void>? _opening;
  Future<void>? _writing;
  Future<void>? _closing;
  void Function()? _release;
  int _sequence = 0;
  bool _historyGap = false;
  bool storageUnavailable = false;
  bool _closed = false;
  bool _uiSessionStarted = false;
  bool get historyGap =>
      _historyGap || (_entries.isNotEmpty && _entries.first['sequence'] != 1);

  Future<void> open(Future<(File, void Function())> Function() acquire) =>
      _opening ??= _open(acquire).whenComplete(() {
        _opening = null;
        while (_pending.isNotEmpty) {
          _append(_pending.removeFirst());
        }
        _write();
      });

  Future<void> _open(Future<(File, void Function())> Function() acquire) async {
    var operation = 'recovery.acquire';
    try {
      final (path, release) = await acquire();
      _release = release;
      operation = 'recovery.open';
      final file = await path.open(mode: FileMode.append);
      _file = file;
      operation = 'recovery.lock';
      await file.lock(FileLock.exclusive);
      operation = 'recovery.length';
      final length = await file.length();
      if (length > _capacity * _slotBytes) throw const FormatException();
      operation = 'recovery.seek';
      await file.setPosition(0);
      final slots = <Json>[];
      final cutoff = _clock().toUtc().subtract(reportHistoryWindow);
      operation = 'recovery.read';
      final data = Uint8List(length);
      var read = 0;
      while (read < length) {
        final count = await file.readInto(data, read);
        if (count == 0) break;
        read += count;
      }
      if (read < length) _historyGap = true;
      for (var pos = 0; pos < read; pos += _slotBytes) {
        final bytes = Uint8List.sublistView(
          data,
          pos,
          (pos + _slotBytes).clamp(0, read),
        );
        final end = bytes.indexOf(0);
        if (bytes.length == _slotBytes && bytes.every((byte) => byte == 0)) {
          continue;
        }
        try {
          if (bytes.length != _slotBytes || end < 1) {
            throw const FormatException();
          }
          final entry = _decode(utf8.decode(bytes.sublist(0, end)), pos);
          final time = _entryTime(entry);
          final sequence = entry['sequence'] as int;
          if (sequence > _sequence) _sequence = sequence;
          _stored[pos] = time;
          if (!time.isBefore(cutoff)) slots.add(entry);
        } catch (error) {
          onFailure?.call('recovery.decode', error);
          _historyGap = true;
        }
      }
      slots.sort(
        (a, b) => (a['sequence'] as int).compareTo(b['sequence'] as int),
      );
      _entries.addAll(slots);
      _written = _sequence;
      operation = 'recovery.expire';
      if (await _pruneDisk(file, cutoff)) await file.flush();
    } catch (error) {
      onFailure?.call(operation, error);
      storageUnavailable = true;
      await _releaseStorage();
    }
  }

  /// Call after opening storage so a marker from this launch cannot be
  /// mistaken for a prior process. An absent stop does not prove a crash.
  bool startUiSession() {
    if (_closed || _uiSessionStarted) return false;
    _uiSessionStarted = true;
    var previousExitUnconfirmed = false;
    final cutoff = _clock().toUtc().subtract(reportHistoryWindow);
    for (final entry in _entries.toList().reversed) {
      final event = entry['event'];
      if (event != RecoveryEvent.uiStarted.name &&
          event != RecoveryEvent.uiStopped.name) {
        continue;
      }
      if (event == RecoveryEvent.uiStarted.name &&
          !_entryTime(entry).isBefore(cutoff)) {
        record(RecoveryEvent.previousUiExitUnconfirmed);
        previousExitUnconfirmed = true;
      }
      break;
    }
    record(RecoveryEvent.uiStarted);
    return previousExitUnconfirmed;
  }

  void stopUiSession() {
    if (!_uiSessionStarted) return;
    _uiSessionStarted = false;
    record(RecoveryEvent.uiStopped);
  }

  /// The report reads the typed recovery journal, not the general UI log.
  Future<({List<RecoveryRecord> records, bool incomplete})> forReport(
    DateTime end,
  ) async {
    await _opening;
    _pruneMemory();
    final start = end.subtract(reportHistoryWindow);
    return (
      records: List<RecoveryRecord>.unmodifiable([
        for (final entry in _entries)
          if (_recordFromEntry(entry) case final record
              when !record.time.isBefore(start) && !record.time.isAfter(end))
            record,
      ]),
      incomplete: historyGap || storageUnavailable || _file == null,
    );
  }

  void record(
    RecoveryEvent event, {
    RecoveryStage? stage,
    RecoveryCause? cause,
    int? rpcCode,
    int? delaySeconds,
    String? traceId,
  }) {
    if (_closed) return;
    final record = (
      time: _clock().toUtc(),
      event: event,
      stage: stage,
      cause: cause,
      rpcCode: rpcCode,
      delaySeconds: delaySeconds,
      traceId: diagnosticTraceId(traceId),
    );
    if (_opening != null) {
      if (_pending.length == _capacity) {
        _historyGap = true;
        _pending.removeFirst();
      }
      _pending.addLast(record);
      return;
    }
    _append(record);
    _write();
  }

  void _append(RecoveryRecord record) {
    _pruneMemory();
    if (_entries.length == _capacity) {
      _entries.removeFirst();
      _historyGap = true;
    }
    _entries.addLast(_entry(++_sequence, record));
  }

  int _written = 0;

  void _write() {
    if (_file == null || _writing != null || storageUnavailable) {
      return;
    }
    if (_written >= _sequence && !_expiryRequested) {
      _scheduleExpiry();
      return;
    }
    _writing = _flush(_file!).whenComplete(() {
      _writing = null;
      _write();
    });
  }

  Future<void> _flush(RandomAccessFile file) async {
    var operation = "recovery.encode";
    try {
      while (_written < _sequence || _expiryRequested) {
        _expiryRequested = false;
        final entries = _entries
            .where((entry) => (entry['sequence'] as int) > _written)
            .toList();
        final positions = [
          for (final entry in entries) _position(entry['sequence'] as int),
        ];
        for (final (start, end) in _runs(positions)) {
          operation = 'recovery.encode';
          final buffer = Uint8List((end - start) * _slotBytes);
          for (var i = start; i < end; i++) {
            final bytes = utf8.encode(jsonEncode(entries[i]));
            if (bytes.length > _slotBytes) throw const FormatException();
            buffer.setAll((i - start) * _slotBytes, bytes);
          }
          operation = 'recovery.seek';
          await file.setPosition(positions[start]);
          operation = 'recovery.write';
          await file.writeFrom(buffer);
          for (var i = start; i < end; i++) {
            _stored[positions[i]] = _entryTime(entries[i]);
          }
          _written = entries[end - 1]['sequence'] as int;
        }
        // All pending entries can have expired in memory while waiting to write.
        if (entries.isEmpty) _written = _sequence;
        operation = 'recovery.expire';
        final cutoff = _clock().toUtc().subtract(reportHistoryWindow);
        await _pruneDisk(file, cutoff);
        _pruneMemory();
        operation = 'recovery.flush';
        await file.flush();
      }
    } catch (error) {
      onFailure?.call(operation, error);
      storageUnavailable = true;
    }
  }

  void _pruneMemory() {
    final cutoff = _clock().toUtc().subtract(reportHistoryWindow);
    final length = _entries.length;
    _entries.removeWhere((entry) => _entryTime(entry).isBefore(cutoff));
    if (_entries.length != length) _historyGap = true;
  }

  Future<bool> _pruneDisk(RandomAccessFile file, DateTime cutoff) async {
    final expired = _stored.entries
        .where((slot) => slot.value.isBefore(cutoff))
        .map((slot) => slot.key)
        .toList();
    if (expired.isEmpty) return false;
    expired.sort();
    for (final (start, end) in _runs(expired)) {
      await file.setPosition(expired[start]);
      await file.writeFrom(Uint8List((end - start) * _slotBytes));
      for (var i = start; i < end; i++) {
        _stored.remove(expired[i]);
      }
    }
    _historyGap = true;
    return true;
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    if (_closed || _stored.isEmpty) return;
    final oldest = _stored.values.reduce((a, b) => a.isBefore(b) ? a : b);
    final remaining = oldest.add(reportHistoryWindow).difference(_clock());
    _expiryTimer = Timer(
      remaining.isNegative
          ? Duration.zero
          : remaining + const Duration(milliseconds: 1),
      () {
        _expiryRequested = true;
        _write();
      },
    );
  }

  static DateTime _entryTime(Json entry) =>
      DateTime.parse(entry['time'] as String).toUtc();

  List<Json> snapshot() {
    _pruneMemory();
    return List.unmodifiable(_entries);
  }

  Json read(int after, int limit) {
    _pruneMemory();
    final entries = _entries
        .where((e) => (e['sequence'] as int) > after)
        .take(limit)
        .toList(growable: false);
    final next = entries.isEmpty ? after : entries.last['sequence'] as int;
    return {
      'entries': entries,
      'nextCursor': next,
      'hasMore':
          _entries.isNotEmpty && next < (_entries.last['sequence'] as int),
      'historyGap':
          (_historyGap && after == 0) ||
          (_entries.isNotEmpty &&
              after < (_entries.first['sequence'] as int) - 1) ||
          (entries.isNotEmpty && next - after != entries.length),
      'cursorAhead': after > _sequence,
      'storageUnavailable': storageUnavailable,
    };
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    _closed = true;
    _expiryTimer?.cancel();
    await _opening;
    while (_writing != null) {
      await _writing;
    }
    await _releaseStorage();
  }

  Future<void> _releaseStorage() async {
    try {
      await _file?.close();
    } catch (error) {
      onFailure?.call('recovery.close', error);
      storageUnavailable = true;
    } finally {
      _file = null;
      try {
        _release?.call();
      } catch (error) {
        onFailure?.call('recovery.release', error);
        storageUnavailable = true;
      }
      _release = null;
    }
  }

  // Split at wraparound and gaps so a write never touches unrelated slots.
  static Iterable<(int, int)> _runs(List<int> positions) sync* {
    var start = 0;
    for (var i = 1; i <= positions.length; i++) {
      if (i == positions.length ||
          positions[i] != positions[i - 1] + _slotBytes) {
        yield (start, i);
        start = i;
      }
    }
  }

  static int _position(int sequence) =>
      ((sequence - 1) % _capacity) * _slotBytes;

  Json _decode(String text, int position) {
    final entry = jsonDecode(text) as Json;
    final sequence = entry['sequence'] as int;
    if (sequence <= 0 ||
        sequence > 9007199254740991 ||
        _position(sequence) != position) {
      throw const FormatException();
    }
    return _entry(sequence, _recordFromEntry(entry));
  }

  RecoveryRecord _recordFromEntry(Json entry) {
    final state = entry['state'] as Json;
    final stage = state['stage'] as String?;
    final cause = state['cause'] as String?;
    final rpcCode = state['rpcCode'] as int?;
    final delay = state['delaySeconds'] as int?;
    if ((rpcCode != null && (rpcCode < 0 || rpcCode > 16)) ||
        (delay != null && (delay < 1 || delay > 30))) {
      throw const FormatException();
    }
    return (
      time: DateTime.parse(entry['time'] as String).toUtc(),
      event: RecoveryEvent.values.byName(entry['event'] as String),
      stage: stage == null ? null : RecoveryStage.values.byName(stage),
      cause: cause == null ? null : RecoveryCause.values.byName(cause),
      rpcCode: rpcCode,
      delaySeconds: delay,
      traceId: diagnosticTraceId(state['traceId']),
    );
  }

  Json _entry(int sequence, RecoveryRecord record) => {
    'sequence': sequence,
    'time': record.time.toIso8601String(),
    'component': 'localClientRecovery',
    'event': record.event.name,
    'state': {
      'stage': ?record.stage?.name,
      'cause': ?record.cause?.name,
      'rpcCode': ?record.rpcCode,
      'delaySeconds': ?record.delaySeconds,
      'traceId': ?record.traceId,
    },
  };
}
