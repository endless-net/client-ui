import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

enum RdpPhase {
  negotiating,
  fingerprint,
  credentials,
  desktop,
  stopped,
  rejected,
  loginFailed,
  unavailable,
}

final class RdpFrame {
  const RdpFrame(this.width, this.height, this.bgra);
  final int width, height;
  final Uint8List bgra;
}

abstract interface class RdpEngine {
  RdpPhase get phase;
  String get fingerprint;
  bool pin(bool accept);
  bool login(String username, String password);
  bool feed(Uint8List bytes);
  Uint8List read();
  RdpFrame? frame();
  bool input(bool mouse, int flags, int x, int y);
  void dispose();
}

String get _dllPath => Platform.isAndroid
    ? 'libendlessnet_rdp.so'
    : File(Platform.resolvedExecutable).parent.uri
          .resolve('endlessnet_rdp.dll')
          .toFilePath();

typedef _IoC = Int32 Function(Pointer<Void>, Pointer<Uint8>, Int32);
typedef _Io = int Function(Pointer<Void>, Pointer<Uint8>, int);

final class WindowsRdpEngine implements RdpEngine {
  WindowsRdpEngine._(this._dll, this._handle);
  factory WindowsRdpEngine(String host, int port) {
    if (host.isEmpty || host.contains('\x00') || port < 1 || port > 65535) {
      throw ArgumentError('RDP endpoint');
    }
    final dll = DynamicLibrary.open(_dllPath);
    final create = dll
        .lookupFunction<
          Pointer<Void> Function(Pointer<Utf8>, Int32),
          Pointer<Void> Function(Pointer<Utf8>, int)
        >('en_rdp_new');
    final handle = using(
      (arena) => create(host.toNativeUtf8(allocator: arena), port),
    );
    if (handle == nullptr) throw StateError('RDP initialization');
    return WindowsRdpEngine._(dll, handle);
  }
  final DynamicLibrary _dll;
  Pointer<Void> _handle;
  final _scratch = calloc<Uint8>(65536);
  final _dimensions = calloc<Int32>(2);
  late final _status = _dll
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Uint8>),
        int Function(Pointer<Void>, Pointer<Uint8>)
      >('en_rdp_phase');
  late final _pin = _dll
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32),
        int Function(Pointer<Void>, int)
      >('en_rdp_pin');
  late final _login = _dll
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>),
        int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>)
      >('en_rdp_login');
  late final _feed = _dll.lookupFunction<_IoC, _Io>('en_rdp_feed');
  late final _output = _dll.lookupFunction<_IoC, _Io>('en_rdp_output');
  late final _frame = _dll
      .lookupFunction<
        Int32 Function(
          Pointer<Void>,
          Pointer<Uint8>,
          Int32,
          Pointer<Int32>,
          Pointer<Int32>,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Uint8>,
          int,
          Pointer<Int32>,
          Pointer<Int32>,
        )
      >('en_rdp_frame');
  late final _input = _dll
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int32, Int32, Int32),
        int Function(Pointer<Void>, int, int, int, int)
      >('en_rdp_input');
  late final _stop = _dll
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('en_rdp_stop');
  String _fingerprint = '';
  @override
  String get fingerprint => _fingerprint;
  @override
  RdpPhase get phase {
    final id = _status(_handle, _scratch);
    if (id < 0 || id >= RdpPhase.values.length) return RdpPhase.unavailable;
    final value = RdpPhase.values[id];
    if (value == RdpPhase.fingerprint) {
      _fingerprint = _scratch
          .asTypedList(32)
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
    }
    return value;
  }

  @override
  bool pin(bool accept) => _pin(_handle, accept ? 1 : 0) == 1;
  @override
  bool login(String username, String password) {
    if (!validLocalLogin(username, password)) return false;
    return using((arena) {
      final secret = password.toNativeUtf8(allocator: arena);
      try {
        return _login(
              _handle,
              username.toNativeUtf8(allocator: arena),
              secret,
            ) ==
            1;
      } finally {
        final length = secret.length;
        secret.cast<Uint8>().asTypedList(length).fillRange(0, length, 0);
      }
    });
  }

  @override
  bool feed(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 65536) return false;
    _scratch.asTypedList(bytes.length).setAll(0, bytes);
    return _feed(_handle, _scratch, bytes.length) == 1;
  }

  @override
  Uint8List read() {
    final count = _output(_handle, _scratch, 65536);
    if (count < 0 || count > 65536) throw StateError('RDP output');
    return Uint8List.fromList(_scratch.asTypedList(count));
  }

  @override
  RdpFrame? frame() {
    final required = -_frame(_handle, nullptr, 0, _dimensions, _dimensions + 1);
    if (required == 0) return null;
    if (required < 0 || required > 3840 * 2160 * 4) {
      throw StateError('RDP dimensions');
    }
    final pixels = malloc<Uint8>(required);
    try {
      final count = _frame(
        _handle,
        pixels,
        required,
        _dimensions,
        _dimensions + 1,
      );
      if (count <= 0) return null; // A larger frame replaced the first one.
      final width = _dimensions[0], height = _dimensions[1];
      if (width <= 0 ||
          width > 3840 ||
          height <= 0 ||
          height > 2160 ||
          count != width * height * 4 ||
          count > required) {
        throw StateError('RDP frame');
      }
      return RdpFrame(
        width,
        height,
        Uint8List.fromList(pixels.asTypedList(count)),
      );
    } finally {
      malloc.free(pixels);
    }
  }

  @override
  bool input(bool mouse, int flags, int x, int y) =>
      _input(_handle, mouse ? 1 : 0, flags, x, y) == 1;
  @override
  void dispose() {
    if (_handle == nullptr) return;
    final address = _handle.address;
    _stop(_handle);
    _handle = nullptr;
    calloc.free(_scratch);
    calloc.free(_dimensions);
    unawaited(_release(address));
  }
}

// Joining a native thread waiting for Windows certificate validation must
// never block the Flutter event loop or the presence timer of another view.
Future<void> _release(int address) => Isolate.run(() {
  final release = DynamicLibrary.open(_dllPath)
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('en_rdp_free');
  release(Pointer<Void>.fromAddress(address));
});

bool validLocalLogin(String username, String password) =>
    username.isNotEmpty &&
    password.isNotEmpty &&
    !RegExp(r'[\\/@]').hasMatch(username) &&
    !username.contains('\x00') &&
    !password.contains('\x00');
