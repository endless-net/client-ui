import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

/// RFB 3.8 inside an authenticated, consented stream. This client requests
/// a full Raw frame followed by incremental updates and waits for presentation.
final class RfbViewer {
  RfbViewer(Stream<Uint8List> input, this._send, {required this.control})
    : _input = StreamIterator(input);

  final StreamIterator<Uint8List> _input;
  final void Function(Uint8List) _send;
  final bool control;
  Uint8List _chunk = Uint8List(0);
  int _offset = 0;
  final _ended = Completer<void>();
  Future<void> get ended => _ended.future;
  bool get isClosed => _closed;
  bool _closed = false;
  bool _ready = false;
  int _width = 0;
  int _height = 0;

  Future<Uint8List> _read(int size) async {
    final bytes = Uint8List(size);
    var pos = 0;
    while (pos < size) {
      if (_closed) throw StateError('Closed RFB stream');
      if (_offset == _chunk.length) {
        if (!await _input.moveNext() || _closed) {
          throw StateError('Closed RFB stream');
        }
        _chunk = _input.current;
        if (_chunk.isEmpty || _chunk.length > 65536) {
          throw const FormatException('Invalid RFB transport chunk');
        }
        _offset = 0;
      }
      final count = (size - pos).clamp(0, _chunk.length - _offset);
      bytes.setRange(pos, pos + count, _chunk, _offset);
      pos += count;
      _offset += count;
    }
    return bytes;
  }

  void _write(List<int> data) {
    if (!_closed) _send(Uint8List.fromList(data));
  }

  Future<void> run(
    Future<void> Function(int width, int height, Uint8List bgra) present,
  ) async {
    try {
      const version = 'RFB 003.008\n';
      if (ascii.decode(await _read(12)) != version) {
        throw const FormatException('Unsupported RFB version');
      }
      _write(ascii.encode(version));
      final count = (await _read(1)).single;
      if (!(await _read(count)).contains(1)) {
        throw const FormatException('Unsupported RFB security type');
      }
      _write([1]);
      if ((await _read(4)).any((b) => b != 0)) {
        throw const FormatException('RFB rejected');
      }
      _write([1]);
      final header = ByteData.sublistView(await _read(24));
      _width = header.getUint16(0);
      _height = header.getUint16(2);
      final nameSize = header.getUint32(20);
      if (_width == 0 ||
          _height == 0 ||
          _width > 8192 ||
          _height > 8192 ||
          _width * _height > 16777216 ||
          nameSize > 4096) {
        throw const FormatException('Invalid RFB desktop');
      }
      await _read(nameSize);
      _write([
        0,
        0,
        0,
        0,
        32,
        24,
        0,
        1,
        0,
        255,
        0,
        255,
        0,
        255,
        16,
        8,
        0,
        0,
        0,
        0,
      ]);
      _write([2, 0, 0, 1, 0, 0, 0, 0]);
      final pixels = Uint8List(_width * _height * 4);
      while (!_closed) {
        final request = ByteData(10)
          ..setUint8(0, 3)
          ..setUint8(1, _ready ? 1 : 0)
          ..setUint16(6, _width)
          ..setUint16(8, _height);
        _write(request.buffer.asUint8List());
        final update = ByteData.sublistView(await _read(4));
        final count = update.getUint16(2);
        if (update.getUint8(0) != 0 || count > 256 || (!_ready && count != 1)) {
          throw const FormatException('Invalid RFB update');
        }
        if (count == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 33));
          continue;
        }
        var remaining = pixels.length;
        for (var n = 0; n < count; n++) {
          final rect = ByteData.sublistView(await _read(12));
          final x = rect.getUint16(0), y = rect.getUint16(2);
          final w = rect.getUint16(4), h = rect.getUint16(6);
          final size = w * h * 4;
          if (rect.getUint32(8) != 0 ||
              w == 0 ||
              h == 0 ||
              x + w > _width ||
              y + h > _height ||
              size > remaining ||
              (!_ready && size != pixels.length)) {
            throw const FormatException('Unsupported RFB rectangle');
          }
          remaining -= size;
          final patch = await _read(size);
          if (_closed) return;
          for (var i = 3; i < size; i += 4) {
            patch[i] = 255;
          }
          for (var j = 0; j < h; j++) {
            final offset = ((y + j) * _width + x) * 4;
            pixels.setRange(offset, offset + w * 4, patch, j * w * 4);
          }
        }
        _ready = true;
        await present(_width, _height, pixels);
      }
    } finally {
      await close();
    }
  }

  void key(int keysym, {required bool down}) {
    if (!_ready || !control || _closed || keysym < 0 || keysym > 0xffffffff) {
      return;
    }
    final b = ByteData(8)
      ..setUint8(0, 4)
      ..setUint8(1, down ? 1 : 0)
      ..setUint32(4, keysym);
    _write(b.buffer.asUint8List());
  }

  void pointer(int x, int y, int buttons) {
    if (!_ready ||
        !control ||
        _closed ||
        x < 0 ||
        y < 0 ||
        x >= _width ||
        y >= _height ||
        buttons < 0 ||
        buttons > 255) {
      return;
    }
    final b = ByteData(6)
      ..setUint8(0, 5)
      ..setUint8(1, buttons)
      ..setUint16(2, x)
      ..setUint16(4, y);
    _write(b.buffer.asUint8List());
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _ready = false;
    _ended.complete();
    _chunk = Uint8List(0);
    await _input.cancel();
  }
}
