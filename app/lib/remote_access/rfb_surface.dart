import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'rfb_viewer.dart';

/// One already approved stream per surface. Authority loss must call
/// viewer.close() directly, independently of the Flutter frame clock.
class RfbSurface extends StatefulWidget {
  RfbSurface({required this.viewer, required this.until, required this.onEnd})
    : super(key: ObjectKey(viewer));

  final RfbViewer viewer;
  final DateTime until;
  final VoidCallback onEnd;

  @override
  State<RfbSurface> createState() => _RfbSurfaceState();
}

class _RfbSurfaceState extends State<RfbSurface> {
  final _focus = FocusNode();
  final _pressed = <PhysicalKeyboardKey, int>{};
  Timer? _timer;
  ui.Image? _frame;
  bool _ended = false;
  int _buttons = 0, _x = 0, _y = 0;

  @override
  void initState() {
    super.initState();
    final remaining = widget.until.difference(DateTime.now());
    if (remaining <= Duration.zero || widget.viewer.isClosed) {
      scheduleMicrotask(_finish);
      return;
    }
    _timer = Timer(remaining, _finish);
    unawaited(widget.viewer.ended.then((_) => _finish()));
    unawaited(_receive());
  }

  @override
  void didUpdateWidget(RfbSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.until != oldWidget.until) {
      unawaited(widget.viewer.close());
    }
  }

  Future<void> _receive() async {
    try {
      await widget.viewer.run(_present);
    } catch (_) {
      // A broken stream and an invalid frame both end this single-use view.
      _finish();
    }
  }

  bool get _live =>
      mounted &&
      !_ended &&
      !widget.viewer.isClosed &&
      DateTime.now().isBefore(widget.until);

  Future<void> _present(int w, int h, Uint8List pixels) async {
    if (!_live) {
      _finish();
      return;
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      if (!_live) return;
      descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: w,
        height: h,
        pixelFormat: ui.PixelFormat.bgra8888,
      );
      codec = await descriptor.instantiateCodec();
      final next = (await codec.getNextFrame()).image;
      if (!_live) {
        next.dispose();
        return;
      }
      final old = _frame;
      setState(() => _frame = next);
      old?.dispose();
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  void _finish() {
    if (_ended || !mounted) return;
    _ended = true;
    _timer?.cancel();
    _pressed.clear();
    unawaited(widget.viewer.close());
    _frame?.dispose();
    setState(() => _frame = null);
    widget.onEnd();
  }

  @override
  void dispose() {
    _timer?.cancel();
    if (!_ended) {
      _ended = true;
      unawaited(widget.viewer.close());
      scheduleMicrotask(widget.onEnd);
    }
    _frame?.dispose();
    _focus.dispose();
    super.dispose();
  }

  static final _special = <LogicalKeyboardKey, int>{
    LogicalKeyboardKey.backspace: 0xff08,
    LogicalKeyboardKey.tab: 0xff09,
    LogicalKeyboardKey.enter: 0xff0d,
    LogicalKeyboardKey.escape: 0xff1b,
    LogicalKeyboardKey.home: 0xff50,
    LogicalKeyboardKey.arrowLeft: 0xff51,
    LogicalKeyboardKey.arrowUp: 0xff52,
    LogicalKeyboardKey.arrowRight: 0xff53,
    LogicalKeyboardKey.arrowDown: 0xff54,
    LogicalKeyboardKey.pageUp: 0xff55,
    LogicalKeyboardKey.pageDown: 0xff56,
    LogicalKeyboardKey.end: 0xff57,
    LogicalKeyboardKey.insert: 0xff63,
    LogicalKeyboardKey.delete: 0xffff,
    LogicalKeyboardKey.shiftLeft: 0xffe1,
    LogicalKeyboardKey.shiftRight: 0xffe2,
    LogicalKeyboardKey.controlLeft: 0xffe3,
    LogicalKeyboardKey.controlRight: 0xffe4,
    LogicalKeyboardKey.altLeft: 0xffe9,
    LogicalKeyboardKey.altRight: 0xffea,
  };

  int? _symbol(KeyEvent event) {
    final special = _special[event.logicalKey];
    if (special != null) return special;
    final text = event.character ?? event.logicalKey.keyLabel.toLowerCase();
    if (text.runes.length != 1) return null;
    final code = text.runes.first;
    if (code < 32 || (code >= 127 && code < 160)) return null;
    return code <= 255 ? code : 0x01000000 | code;
  }

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    if (!_live || !widget.viewer.control) return KeyEventResult.ignored;
    final key = event.physicalKey;
    final up = event is KeyUpEvent;
    final symbol = up ? _pressed.remove(key) : _pressed[key] ?? _symbol(event);
    if (symbol == null) return KeyEventResult.ignored;
    if (!up) _pressed[key] = symbol;
    widget.viewer.key(symbol, down: !up);
    return KeyEventResult.handled;
  }

  void _release() {
    if (_live) {
      for (final key in _pressed.values) {
        widget.viewer.key(key, down: false);
      }
      if (_buttons != 0) widget.viewer.pointer(_x, _y, 0);
    }
    _pressed.clear();
    _buttons = 0;
  }

  Widget _screen(ui.Image frame) {
    final image = RawImage(
      image: frame,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.low,
    );
    if (!widget.viewer.control) return image;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _key,
      onFocusChange: (focused) {
        if (!focused) _release();
      },
      child: LayoutBuilder(
        builder: (context, box) {
          void pointer(PointerEvent e) {
            if (!_live || box.biggest.isEmpty) return;
            if (e is PointerDownEvent) _focus.requestFocus();
            _x = (e.localPosition.dx * frame.width / box.maxWidth)
                .floor()
                .clamp(0, frame.width - 1);
            _y = (e.localPosition.dy * frame.height / box.maxHeight)
                .floor()
                .clamp(0, frame.height - 1);
            if (e is PointerScrollEvent) {
              if (e.scrollDelta.dy == 0) return;
              widget.viewer.pointer(
                _x,
                _y,
                _buttons | (e.scrollDelta.dy < 0 ? 8 : 16),
              );
            } else {
              final b = e is PointerCancelEvent ? 0 : e.buttons;
              _buttons = (b & 1) | ((b & 2) << 1) | ((b & 4) >> 1);
            }
            widget.viewer.pointer(_x, _y, _buttons);
          }

          return Listener(
            onPointerDown: pointer,
            onPointerMove: pointer,
            onPointerHover: pointer,
            onPointerUp: pointer,
            onPointerCancel: pointer,
            onPointerSignal: pointer,
            child: image,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    if (_ended || widget.viewer.isClosed) return const SizedBox.shrink();
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                widget.viewer.control
                    ? 'Просмотр и управление'
                    : 'Только просмотр',
              ),
            ),
            TextButton(
              onPressed: _finish,
              child: const Text('Завершить сеанс'),
            ),
          ],
        ),
        Expanded(
          child: Center(
            child: frame == null
                ? const Text('Ожидается изображение')
                : AspectRatio(
                    aspectRatio: frame.width / frame.height,
                    child: _screen(frame),
                  ),
          ),
        ),
      ],
    );
  }
}
