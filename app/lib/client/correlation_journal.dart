import '../mcp/protocol.dart' show recordUiFailure;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import 'enrollment_client.dart';
import 'revocation_correlation.dart';
import 'session_login_correlation.dart';

// UI-owned correlation only. This is neither an API DTO nor a device-key store.
abstract interface class CorrelationJournalIO {
  Future<Uint8List> read(int maxBytes);
  Future<void> append(Uint8List bytes);
  Future<void> flush();
  Future<void> close();
}

enum CorrelationStoreProblem {
  inaccessible,
  busy,
  closed,
  corrupt,
  conflict,
  full,
}

final class CorrelationStoreFailure implements Exception {
  const CorrelationStoreFailure(this.problem);
  final CorrelationStoreProblem problem;
  @override
  String toString() => 'CorrelationStoreFailure(${problem.name})';
}

// Caller supplies an already exclusively locked handle for this store lifetime.
// The Windows factory owns that contract. Memory IO is used only by unit tests.
final class JournalCorrelationStore
    implements
        CorrelationStore,
        RevocationCorrelationStore,
        SessionLoginCorrelationStore {
  JournalCorrelationStore(this._io, {required this.maxBytes}) {
    if (maxBytes < 8192 || maxBytes > 16 * 1024 * 1024) {
      throw ArgumentError('correlation journal budget');
    }
  }

  final CorrelationJournalIO _io;
  final int maxBytes;

  @override
  Future<SessionLoginCorrelation?> readSessionLogin(
    String profile,
    String origin,
  ) => _run(() async {
    final rows = CorrelationJournal.sessionLoginRecords(
      await _storageIO('correlation.read', () => _io.read(maxBytes)),
    ).where((c) => c.profileId == profile && c.controlOrigin == origin);
    return rows.isEmpty ? null : rows.last;
  });

  @override
  Future<void> saveSessionLogin(SessionLoginCorrelation value) =>
      _run(() async {
        final existing = await _storageIO(
          'correlation.read',
          () => _io.read(maxBytes),
        );
        final frame = CorrelationJournal.appendSessionLogin(existing, value);
        if (existing.length + frame.length > maxBytes) {
          throw const CorrelationStoreFailure(CorrelationStoreProblem.full);
        }
        if (frame.isNotEmpty) {
          await _storageIO('correlation.append', () => _io.append(frame));
        }
        await _storageIO('correlation.flush', _io.flush);
      });
  Completer<void>? _active;
  bool _closing = false;
  Future<void>? _close;

  Future<T> _storageIO<T>(
    String operation,
    Future<T> Function() perform,
  ) async {
    try {
      return await perform();
    } catch (error) {
      recordUiFailure(operation, error);
      rethrow;
    }
  }

  Future<T> _run<T>(Future<T> Function() operation) async {
    if (_closing) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.closed);
    }
    if (_active != null) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.busy);
    }
    final active = Completer<void>();
    _active = active;
    try {
      return await operation();
    } on CorrelationStoreFailure {
      rethrow;
    } catch (_) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.inaccessible);
    } finally {
      _active = null;
      active.complete();
    }
  }

  @override
  Future<EnrollmentCorrelation?> read(String profileId, String controlOrigin) =>
      _run(() async {
        final rows = CorrelationJournal.decode(
          await _storageIO('correlation.read', () => _io.read(maxBytes)),
        );
        return rows[(profileId, controlOrigin)];
      });

  @override
  Future<void> save(EnrollmentCorrelation correlation) => _run(() async {
    final existing = await _storageIO(
      'correlation.read',
      () => _io.read(maxBytes),
    );
    final rows = CorrelationJournal.decode(existing);
    final frame = CorrelationJournal.append(existing, rows, correlation);
    if (existing.length + frame.length > maxBytes) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.full);
    }
    if (frame.isNotEmpty) {
      await _storageIO('correlation.append', () => _io.append(frame));
    }
    // Even exact replay must flush: a previous flush may have failed after write.
    await _storageIO('correlation.flush', _io.flush);
  });

  @override
  Future<void> replace(
    EnrollmentCorrelation previous,
    EnrollmentCorrelation next,
  ) => _run(() async {
    final existing = await _storageIO(
      'correlation.read',
      () => _io.read(maxBytes),
    );
    final rows = CorrelationJournal.decode(existing);
    final old = rows[(previous.profileId, previous.controlOrigin)];
    if (old == null ||
        !CorrelationJournal._immutableEqual(old, previous) ||
        old.recoveryDeadline != previous.recoveryDeadline ||
        next.profileId != previous.profileId ||
        next.controlOrigin != previous.controlOrigin ||
        next.requestId == previous.requestId ||
        next.recoveryDeadline != null) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.conflict);
    }
    rows.remove((previous.profileId, previous.controlOrigin));
    final frame = CorrelationJournal.append(
      existing,
      rows,
      next,
      predecessor: previous.requestId,
    );
    if (existing.length + frame.length > maxBytes) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.full);
    }
    await _storageIO('correlation.append', () => _io.append(frame));
    await _storageIO('correlation.flush', _io.flush);
  });

  Future<void> close() {
    _closing = true;
    return _close ??= () async {
      await _active?.future;
      try {
        await _storageIO('correlation.close', _io.close);
      } catch (_) {
        throw const CorrelationStoreFailure(
          CorrelationStoreProblem.inaccessible,
        );
      }
    }();
  }

  @override
  Future<RevocationCorrelation?> readRevocation(
    String profile,
    String origin,
  ) => _run(() async {
    final rows = CorrelationJournal.revocationRecords(
      await _storageIO('correlation.read', () => _io.read(maxBytes)),
    );
    final selected = rows.where(
      (c) => c.profileId == profile && c.controlOrigin == origin,
    );
    return selected.isEmpty ? null : selected.last;
  });

  @override
  Future<void> saveRevocation(RevocationCorrelation value) => _run(() async {
    final existing = await _storageIO(
      'correlation.read',
      () => _io.read(maxBytes),
    );
    final frame = CorrelationJournal.appendRevocation(existing, value);
    if (existing.length + frame.length > maxBytes) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.full);
    }
    if (frame.isNotEmpty) {
      await _storageIO('correlation.append', () => _io.append(frame));
    }
    await _storageIO('correlation.flush', _io.flush);
  });
}

final class CorrelationJournal {
  static const _magic = [69, 78, 85, 73, 48, 48, 51, 1]; // ENUI003, format 1.
  static Uint8List get initialBytes => Uint8List.fromList(_magic);
  static const _maxFrame = 8192;
  static const _headerBytes = 4;
  static const _hashBytes = 32;

  static Never _bad() =>
      throw const CorrelationStoreFailure(CorrelationStoreProblem.corrupt);

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static void _validate(EnrollmentCorrelation c) {
    final origin = Uri.tryParse(c.controlOrigin);
    if (c.profileId.isEmpty ||
        c.profileId.length > _maxFrame ||
        origin == null ||
        origin.scheme != 'https' ||
        origin.userInfo.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment ||
        origin.origin != c.controlOrigin ||
        c.controlOrigin.length > _maxFrame ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(c.requestId) ||
        c.hostname.trim().isEmpty ||
        c.hostname.length > _maxFrame ||
        (c.mode == api.EnrollmentMode.ENROLLMENT_MODE_UNSPECIFIED ||
            !api.EnrollmentMode.values.contains(c.mode)) ||
        (c.recoveryDeadline != null &&
            (c.recoveryDeadline!.microsecondsSinceEpoch <= 0))) {
      _bad();
    }
  }

  static bool _immutableEqual(
    EnrollmentCorrelation a,
    EnrollmentCorrelation b,
  ) =>
      a.profileId == b.profileId &&
      a.controlOrigin == b.controlOrigin &&
      a.requestId == b.requestId &&
      a.hostname == b.hostname &&
      a.mode == b.mode;

  static void _merge(
    Map<(String, String), EnrollmentCorrelation> rows,
    EnrollmentCorrelation c,
  ) {
    _validate(c);
    final key = (c.profileId, c.controlOrigin);
    final old = rows[key];
    if (old != null &&
        (!_immutableEqual(old, c) ||
            (old.recoveryDeadline != null &&
                (c.recoveryDeadline == null ||
                    c.recoveryDeadline!.isAfter(old.recoveryDeadline!))))) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.conflict);
    }
    rows[key] = c;
  }

  static Map<(String, String), EnrollmentCorrelation> decode(Uint8List data) {
    final rows = <(String, String), EnrollmentCorrelation>{};
    if (data.isEmpty) return rows;
    if (data.length < _magic.length ||
        !_same(data.sublist(0, _magic.length), _magic)) {
      _bad();
    }
    var pos = _magic.length;
    while (pos < data.length) {
      if (data.length - pos < _headerBytes) _bad();
      final length = ByteData.sublistView(data, pos, pos + 4).getUint32(0);
      if (length == 0 ||
          length > _maxFrame ||
          data.length - pos - 4 < length + _hashBytes) {
        _bad();
      }
      final end = pos + 4 + length;
      final expected = sha256.convert(data.sublist(pos, end)).bytes;
      if (!_same(data.sublist(end, end + _hashBytes), expected)) _bad();
      final body = Uint8List.sublistView(data, pos + 4, end);
      var offset = 0;
      String field() {
        if (body.length - offset < 2) _bad();
        final size = ByteData.sublistView(
          body,
          offset,
          offset + 2,
        ).getUint16(0);
        offset += 2;
        if (body.length - offset < size) _bad();
        final value = utf8.decode(body.sublist(offset, offset + size));
        offset += size;
        return value;
      }

      try {
        var profile = field();
        String? predecessor;
        if (profile == '@ENR003') {
          predecessor = field();
          profile = field();
        }
        if (profile == '@REV006') {
          RevocationCorrelation.decode(body.sublist(offset));
          pos = end + _hashBytes;
          continue;
        }
        if (profile == '@SES003') {
          SessionLoginCorrelation.decode(body.sublist(offset));
          pos = end + _hashBytes;
          continue;
        }
        final origin = field();
        final uuid = field();
        final hostname = field();
        if (body.length - offset != 12) _bad();
        final tail = ByteData.sublistView(body, offset);
        final mode = api.EnrollmentMode.valueOf(tail.getUint32(0));
        final deadline = tail.getInt64(4);
        if (mode == null || deadline < 0) _bad();
        if (predecessor != null) {
          final old = rows[(profile, origin)];
          if (old == null ||
              old.requestId != predecessor ||
              uuid == predecessor ||
              deadline != 0) {
            throw const CorrelationStoreFailure(
              CorrelationStoreProblem.conflict,
            );
          }
          rows.remove((profile, origin));
        }
        _merge(
          rows,
          EnrollmentCorrelation(
            profileId: profile,
            controlOrigin: origin,
            requestId: uuid,
            hostname: hostname,
            mode: mode,
            recoveryDeadline: deadline == 0
                ? null
                : DateTime.fromMicrosecondsSinceEpoch(deadline, isUtc: true),
          ),
        );
      } on CorrelationStoreFailure {
        rethrow;
      } catch (_) {
        _bad();
      }
      pos = end + _hashBytes;
    }
    return rows;
  }

  static Uint8List append(
    Uint8List existing,
    Map<(String, String), EnrollmentCorrelation> rows,
    EnrollmentCorrelation c, {
    String? predecessor,
  }) {
    final old = rows[(c.profileId, c.controlOrigin)];
    _merge(rows, c);
    if (old != null && old.recoveryDeadline == c.recoveryDeadline) {
      return Uint8List(0);
    }
    final body = BytesBuilder(copy: false);
    for (final field in [
      if (predecessor != null) ...['@ENR003', predecessor],
      c.profileId,
      c.controlOrigin,
      c.requestId,
      c.hostname,
    ]) {
      final bytes = utf8.encode(field);
      body.add((ByteData(2)..setUint16(0, bytes.length)).buffer.asUint8List());
      body.add(bytes);
    }
    body.add(
      (ByteData(12)
            ..setUint32(0, c.mode.value)
            ..setInt64(4, c.recoveryDeadline?.microsecondsSinceEpoch ?? 0))
          .buffer
          .asUint8List(),
    );
    final payload = body.takeBytes();
    if (payload.length > _maxFrame) _bad();
    final frame = BytesBuilder(copy: false)
      ..add((ByteData(4)..setUint32(0, payload.length)).buffer.asUint8List())
      ..add(payload);
    final bytes = frame.takeBytes();
    return (BytesBuilder(copy: false)
          ..add(existing.isEmpty ? _magic : const [])
          ..add(bytes)
          ..add(sha256.convert(bytes).bytes))
        .takeBytes();
  }

  static const _sessionMarker = [0, 7, 64, 83, 69, 83, 48, 48, 51];

  static List<SessionLoginCorrelation> sessionLoginRecords(Uint8List data) {
    decode(data);
    final result = <SessionLoginCorrelation>[];
    var pos = data.isEmpty ? 0 : _magic.length;
    while (pos < data.length) {
      final length = ByteData.sublistView(data, pos, pos + 4).getUint32(0);
      final body = Uint8List.sublistView(data, pos + 4, pos + 4 + length);
      if (body.length >= _sessionMarker.length &&
          _same(body.sublist(0, _sessionMarker.length), _sessionMarker)) {
        final value = SessionLoginCorrelation.decode(
          body.sublist(_sessionMarker.length),
        );
        final reused = result.where((c) => c.requestId == value.requestId);
        if (reused.any((c) => !c.same(value))) {
          throw const CorrelationStoreFailure(CorrelationStoreProblem.conflict);
        }
        result.add(value);
      }
      pos += 4 + length + _hashBytes;
    }
    return result;
  }

  static Uint8List appendSessionLogin(
    Uint8List existing,
    SessionLoginCorrelation value,
  ) {
    value.validate();
    final rows = sessionLoginRecords(existing);
    final reused = rows.where((c) => c.requestId == value.requestId);
    if (reused.any((c) => !c.same(value))) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.conflict);
    }
    // Re-appending an old UUID would move the selected attempt backwards.
    if (reused.isNotEmpty) {
      final selected = rows.where(
        (c) =>
            c.profileId == value.profileId &&
            c.controlOrigin == value.controlOrigin,
      );
      if (!selected.last.same(value)) {
        throw const CorrelationStoreFailure(CorrelationStoreProblem.conflict);
      }
      return Uint8List(0);
    }
    final payload =
        (BytesBuilder(copy: false)
              ..add(_sessionMarker)
              ..add(value.encode()))
            .takeBytes();
    if (payload.length > _maxFrame) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.full);
    }
    final bytes =
        (BytesBuilder(copy: false)
              ..add(
                (ByteData(
                  4,
                )..setUint32(0, payload.length)).buffer.asUint8List(),
              )
              ..add(payload))
            .takeBytes();
    return (BytesBuilder(copy: false)
          ..add(existing.isEmpty ? _magic : const [])
          ..add(bytes)
          ..add(sha256.convert(bytes).bytes))
        .takeBytes();
  }

  static List<RevocationCorrelation> revocationRecords(Uint8List data) {
    decode(
      data,
    ); // Validate all frames, including interleaved enrollment history.
    final result = <RevocationCorrelation>[];
    var pos = data.isEmpty ? 0 : _magic.length;
    while (pos < data.length) {
      final length = ByteData.sublistView(data, pos, pos + 4).getUint32(0);
      final body = Uint8List.sublistView(data, pos + 4, pos + 4 + length);
      const marker = [0, 7, 64, 82, 69, 86, 48, 48, 54]; // length + @REV006.
      if (body.length >= marker.length &&
          _same(body.sublist(0, marker.length), marker)) {
        result.add(RevocationCorrelation.decode(body.sublist(marker.length)));
      }
      pos += 4 + length + _hashBytes;
    }
    return result;
  }

  static Uint8List appendRevocation(
    Uint8List existing,
    RevocationCorrelation value,
  ) {
    value.validate();
    final records = revocationRecords(existing);
    final selected = records
        .where(
          (c) =>
              c.profileId == value.profileId &&
              c.controlOrigin == value.controlOrigin,
        )
        .toList();
    final old = selected.isEmpty ? null : selected.last;
    final reused = selected.where((c) => c.commandId == value.commandId);
    if (old == null && value.resolved ||
        old != null &&
            (old.commandId == value.commandId &&
                    (!old.same(value) || old.resolved && !value.resolved) ||
                old.commandId != value.commandId &&
                    (!old.resolved || value.resolved || reused.isNotEmpty))) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.conflict);
    }
    if (old != null && old.same(value) && old.resolved == value.resolved) {
      return Uint8List(0);
    }
    final payload =
        (BytesBuilder(copy: false)
              ..add(const [0, 7, 64, 82, 69, 86, 48, 48, 54])
              ..add(value.encode()))
            .takeBytes();
    if (payload.length > _maxFrame) {
      throw const CorrelationStoreFailure(CorrelationStoreProblem.full);
    }
    final bytes =
        (BytesBuilder(copy: false)
              ..add(
                (ByteData(
                  4,
                )..setUint32(0, payload.length)).buffer.asUint8List(),
              )
              ..add(payload))
            .takeBytes();
    return (BytesBuilder(copy: false)
          ..add(existing.isEmpty ? _magic : const [])
          ..add(bytes)
          ..add(sha256.convert(bytes).bytes))
        .takeBytes();
  }
}
