import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'report_queue.dart';

const _clearLimit = 1100 * 1024;
const _encryptedLimit = _clearLimit + 4096;
const _invalidAttributes = 0xffffffff;
const _reparsePoint = 0x400;

final class WindowsReportQueueStorage implements PrivateReportQueueStorage {
  WindowsReportQueueStorage._(this._root, this._lock);

  final String _root;
  final RandomAccessFile _lock;
  Future<Object?>? _operation;
  Future<void>? _closing;

  /// The lock covers reading, mutating and replacing the queue, not merely
  /// the final write. Open a single adapter for the lifetime of the queue.
  static Future<WindowsReportQueueStorage> open({Directory? userData}) async {
    if (!Platform.isWindows) throw UnsupportedError('Windows queue storage');
    final local =
        userData?.absolute.path ?? Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) throw StateError('queue unavailable');
    final root = '$local\\EndlessNet.ClientUi.Diagnostics';
    _rejectReparse(Directory(root));
    await Directory(root).create();
    _rejectReparse(Directory(root));
    final lockPath = File('$root\\queue.lock');
    _rejectReparse(lockPath);
    final lock = await lockPath.open(mode: FileMode.append);
    try {
      await lock.lock(FileLock.exclusive);
      await _discardStaging(File('$root\\queue.next'));
      return WindowsReportQueueStorage._(root, lock);
    } catch (_) {
      await lock.close();
      rethrow;
    }
  }

  @override
  Future<String?> read(int maxBytes) {
    final root = _root;
    return _run(() => _read(root, maxBytes));
  }

  @override
  Future<void> replace(String contents) {
    final root = _root;
    return _run(() => _replace(root, contents));
  }

  Future<T> _run<T>(Future<T> Function() work) {
    if (_operation != null || _closing != null) {
      throw StateError('queue unavailable');
    }
    final operation = Isolate.run(work).whenComplete(() => _operation = null);
    _operation = operation;
    return operation;
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    try {
      await _operation;
    } finally {
      await _lock.close();
    }
  }
}

Future<String?> _read(String root, int maxBytes) async {
  final file = File('$root\\queue.bin');
  _rejectReparse(file);
  final RandomAccessFile handle;
  try {
    handle = await file.open();
  } on FileSystemException catch (error) {
    if (error.osError?.errorCode == 2) return null;
    rethrow;
  }
  final Uint8List encrypted;
  try {
    encrypted = await handle.read(_encryptedLimit + 1);
  } finally {
    await handle.close();
  }
  if (encrypted.isEmpty || encrypted.length > _encryptedLimit) {
    throw const FormatException('invalid queue length');
  }
  final clear = _crypt(encrypted, protect: false);
  try {
    if (clear.length > maxBytes) throw const FormatException('queue too large');
    return utf8.decode(clear);
  } finally {
    clear.fillRange(0, clear.length, 0);
  }
}

Future<void> _replace(String root, String contents) async {
  final clear = utf8.encode(contents);
  final Uint8List encrypted;
  try {
    if (clear.length > _clearLimit) {
      throw const FormatException('queue too large');
    }
    encrypted = _crypt(clear, protect: true);
  } finally {
    clear.fillRange(0, clear.length, 0);
  }
  final target = File('$root\\queue.bin');
  _rejectReparse(target);
  final file = File('$root\\queue.next');
  _rejectReparse(file);
  try {
    await file.writeAsBytes(encrypted, flush: true);
    using((arena) {
      final move = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<
            Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32),
            int Function(Pointer<Utf16>, Pointer<Utf16>, int)
          >('MoveFileExW');
      if (move(
            file.path.toNativeUtf16(allocator: arena),
            target.path.toNativeUtf16(allocator: arena),
            0x1 | 0x8, // Replace existing and wait for the filesystem write.
          ) ==
          0) {
        throw StateError('queue replacement failed');
      }
    });
  } finally {
    await _discardStaging(file);
  }
}

Future<void> _discardStaging(File file) async {
  _rejectReparse(file);
  if (await file.exists()) await file.delete();
}

void _rejectReparse(FileSystemEntity entity) {
  using((arena) {
    final attributes = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Uint32 Function(Pointer<Utf16>),
          int Function(Pointer<Utf16>)
        >('GetFileAttributesW');
    var path = entity.absolute.path;
    while (true) {
      final flags = attributes(path.toNativeUtf16(allocator: arena));
      if (flags != _invalidAttributes && flags & _reparsePoint != 0) {
        throw StateError('queue path unavailable');
      }
      final parent = File(path).parent.path;
      if (path == parent) break;
      path = parent;
    }
  });
}

final class _DataBlob extends Struct {
  @Uint32()
  external int length;
  external Pointer<Uint8> data;
}

typedef _DpapiNative = Int32 Function(
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  Uint32,
  Pointer<_DataBlob>,
);
typedef _Dpapi = int Function(
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<_DataBlob>,
  Pointer<Void>,
  Pointer<Void>,
  int,
  Pointer<_DataBlob>,
);

Uint8List _crypt(Uint8List bytes, {required bool protect}) => using((arena) {
  final transform = DynamicLibrary.open('crypt32.dll')
      .lookupFunction<_DpapiNative, _Dpapi>(
        protect ? 'CryptProtectData' : 'CryptUnprotectData',
      );
  final release = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('LocalFree');
  final input = arena<_DataBlob>();
  input.ref
    ..length = bytes.length
    ..data = arena<Uint8>(bytes.length);
  final source = input.ref.data.asTypedList(bytes.length)..setAll(0, bytes);
  final purpose = utf8.encode('EndlessNet.ClientUi.Diagnostics.Queue.v1');
  final entropy = arena<_DataBlob>();
  entropy.ref
    ..length = purpose.length
    ..data = arena<Uint8>(purpose.length);
  entropy.ref.data.asTypedList(purpose.length).setAll(0, purpose);
  final output = arena<_DataBlob>();
  try {
    if (transform(input, nullptr, entropy, nullptr, nullptr, 0x1, output) ==
        0) {
      throw StateError('queue protection failed');
    }
    final length = output.ref.length;
    if (length == 0 || length > (protect ? _encryptedLimit : _clearLimit)) {
      throw const FormatException('invalid queue length');
    }
    return Uint8List.fromList(output.ref.data.asTypedList(length));
  } finally {
    source.fillRange(0, source.length, 0);
    final data = output.ref.data;
    if (data != nullptr) {
      if (!protect) {
        final clear = data.asTypedList(output.ref.length);
        clear.fillRange(0, clear.length, 0);
      }
      release(data.cast());
    }
  }
});
