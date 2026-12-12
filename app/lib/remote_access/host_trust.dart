import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:crypto/crypto.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import '../app/windows_user_services.dart';

abstract interface class RemotePins {
  Future<String?> read(String scope);
  Future<bool> replace(String scope, String? expected, String value);
}

final class AndroidRemotePins implements RemotePins {
  static const channel = MethodChannel('net.endlessnet/client');
  @override
  Future<String?> read(String scope) =>
      channel.invokeMethod<String>('readPin', {'scope': scope});
  @override
  Future<bool> replace(String scope, String? expected, String value) async =>
      await channel.invokeMethod<bool>('replacePin', {
        'scope': scope,
        'expected': expected,
        'value': value,
      }) ==
      true;
}

String remotePinScope(String profile, api.RemoteAccessTarget target) => sha256
    .convert(
      utf8.encode(
        jsonEncode([
          profile,
          target.accountId,
          target.networkId,
          target.nodeId,
          target.protocol.value,
          target.port,
        ]),
      ),
    )
    .toString();

String? normalizeHostFingerprint(String displayed) {
  if (!RegExp(r'^SHA256:[A-Za-z0-9+/]{43}$').hasMatch(displayed)) return null;
  try {
    final bytes = base64.decode('${displayed.substring(7)}=');
    if (bytes.length != 32 ||
        'SHA256:${base64.encode(bytes).replaceAll('=', '')}' != displayed) {
      return null;
    }
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  } on FormatException {
    return null;
  }
}

/// Acceptance is conditional on the pin that was displayed. A concurrently
/// replaced pin is never silently overwritten by an older confirmation dialog.
Future<bool> verifyRemoteFingerprint({
  required RemotePins pins,
  required String scope,
  required String sha256Hex,
  required Future<bool> Function(String? previous) confirm,
  required bool Function() current,
}) async {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(sha256Hex) || !current()) {
    return false;
  }
  final previous = await pins.read(scope);
  if (!current()) return false;
  if (previous == sha256Hex) return true;
  if (!await confirm(previous) || !current()) return false;
  return await pins.replace(scope, previous, sha256Hex) && current();
}

/// The existing native namespace guard pins the user-owned directory and file
/// against replacement. The handle lock serializes reads and conditional appends.
final class WindowsRemotePins implements RemotePins {
  static const _header = 'EN-REMOTE-TRUST-1\n';
  final _library = File(Platform.resolvedExecutable).parent.uri
      .resolve('endlessnet_windows_pipe.dll')
      .toFilePath();

  @override
  Future<String?> read(String scope) => _locked((_, pins) async => pins[scope]);

  @override
  Future<bool> replace(String scope, String? expected, String value) =>
      _locked((file, pins) async {
        if (pins[scope] != expected ||
            !_digest.hasMatch(scope) ||
            !_digest.hasMatch(value)) {
          return false;
        }
        final row = '$scope $value';
        final check = sha256.convert(ascii.encode(row));
        await file.setPosition(await file.length());
        await file.writeString('$row $check\n');
        await file.flush();
        return true;
      });

  static final _digest = RegExp(r'^[0-9a-f]{64}$');

  Future<T> _locked<T>(
    Future<T> Function(RandomAccessFile, Map<String, String>) action,
  ) async {
    final dir = await WindowsUserStateDirectory.openRemoteTrust(_library);
    RandomAccessFile? file;
    try {
      file = await dir.file.open(mode: FileMode.append);
      await file.lock(FileLock.exclusive);
      var length = await file.length();
      if (length == 0 && dir.createdEmpty) {
        await file.writeString(_header);
        await file.flush();
        length = await file.length();
      }
      if (length < _header.length || length > 16 * 1024 * 1024) {
        throw const FormatException('remote trust store');
      }
      await file.setPosition(0);
      final bytes = await file.read(length);
      if (bytes.length != length) {
        throw const FormatException('remote trust store');
      }
      return await action(file, decodeRemotePins(bytes));
    } finally {
      try {
        await file?.close();
      } finally {
        dir.close();
      }
    }
  }

  static Map<String, String> decodeRemotePins(Uint8List bytes) {
    final text = ascii.decode(bytes);
    if (!text.startsWith(_header) || !text.endsWith('\n')) {
      throw const FormatException('remote trust store');
    }
    final pins = <String, String>{};
    final rows = text.substring(_header.length).split('\n')..removeLast();
    for (final row in rows) {
      final parts = row.split(' ');
      if (parts.length != 3 ||
          !_digest.hasMatch(parts[0]) ||
          !_digest.hasMatch(parts[1]) ||
          sha256.convert(ascii.encode('${parts[0]} ${parts[1]}')).toString() !=
              parts[2]) {
        throw const FormatException('remote trust store');
      }
      pins[parts[0]] = parts[1];
    }
    return pins;
  }
}
