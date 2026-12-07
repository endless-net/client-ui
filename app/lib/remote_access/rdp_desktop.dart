import 'dart:async';
import 'dart:ui' as ui;

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'rdp_engine.dart';

/// The native engine signals credentials only after Windows validated the
/// certificate or the fingerprint prompt accepted this exact session.
final class RdpDesktop extends ChangeNotifier {
  RdpDesktop(
    this.engine,
    this.verifyPin,
    this.takeCredentials,
    this.write,
    this.report,
    this.onEnd,
  );
  final RdpEngine engine;
  final Future<bool> Function(String) verifyPin;
  final (String, String) Function() takeCredentials;
  final void Function(Uint8List) write;
  final void Function(api.RemoteAccessLoginResult) report;
  final void Function() onEnd;
  StreamSubscription<Uint8List>? _incoming;
  Timer? _timer;
  bool _closed = false,
      _checking = false,
      _pinAnswered = false,
      _supplied = false,
      _active = false,
      _decoding = false;
  ui.Image? image;
  bool get active => _active && !_closed;
  void open(Stream<Uint8List> input) {
    _incoming = input.listen(
      (bytes) {
        if (!_closed && !engine.feed(bytes)) _unavailable();
      },
      onError: (Object _) => _unavailable(),
      onDone: _unavailable,
    );
    _timer = Timer.periodic(const Duration(milliseconds: 16), (_) => poll());
  }

  void poll() {
    if (_closed) return;
    try {
      for (var i = 0; i < 16; i++) {
        final bytes = engine.read();
        if (bytes.isEmpty) break;
        write(bytes);
      }
      switch (engine.phase) {
        case RdpPhase.negotiating:
          break;
        case RdpPhase.fingerprint:
          if (!_checking && !_pinAnswered) {
            unawaited(_confirm(engine.fingerprint));
          }
        case RdpPhase.credentials:
          if (_checking) return;
          if (!_supplied) {
            final (username, password) = takeCredentials();
            _supplied = true;
            if (!engine.login(username, password)) {
              _finish(
                api
                    .RemoteAccessLoginResult
                    .REMOTE_ACCESS_LOGIN_RESULT_TARGET_AUTH_FAILED,
              );
            }
          }
        case RdpPhase.desktop:
          if (!_supplied) {
            _unavailable();
            return;
          }
          if (!_active) {
            _active = true;
            report(
              api
                  .RemoteAccessLoginResult
                  .REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED,
            );
          }
          if (!_decoding) {
            final frame = engine.frame();
            if (frame != null) unawaited(_draw(frame));
          }
        case RdpPhase.stopped:
        case RdpPhase.unavailable:
          _unavailable();
        case RdpPhase.rejected:
          _finish(
            api
                .RemoteAccessLoginResult
                .REMOTE_ACCESS_LOGIN_RESULT_TARGET_IDENTITY_REJECTED,
          );
        case RdpPhase.loginFailed:
          _finish(
            api
                .RemoteAccessLoginResult
                .REMOTE_ACCESS_LOGIN_RESULT_TARGET_AUTH_FAILED,
          );
      }
    } catch (_) {
      _unavailable();
    }
  }

  Future<void> _confirm(String fingerprint) async {
    _checking = true;
    var accepted = false;
    try {
      accepted = await verifyPin(fingerprint);
    } catch (_) {
      accepted = false;
    } finally {
      _checking = false;
    }
    if (_closed) return;
    _pinAnswered = true;
    if (!engine.pin(accepted) || !accepted) {
      _finish(
        api
            .RemoteAccessLoginResult
            .REMOTE_ACCESS_LOGIN_RESULT_TARGET_IDENTITY_REJECTED,
      );
    }
  }

  Future<void> _draw(RdpFrame frame) async {
    _decoding = true;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(frame.bgra);
      descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: frame.width,
        height: frame.height,
        pixelFormat: ui.PixelFormat.bgra8888,
      );
      codec = await descriptor.instantiateCodec();
      final next = (await codec.getNextFrame()).image;
      if (_closed) {
        next.dispose();
        return;
      }
      final previous = image;
      image = next;
      notifyListeners();
      previous?.dispose();
    } catch (_) {
      _unavailable();
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      _decoding = false;
    }
  }

  void send(bool mouse, int flags, int x, int y) {
    if (!_closed && _active && !engine.input(mouse, flags, x, y)) {
      _unavailable();
    }
  }

  void _unavailable() => _finish(
    api.RemoteAccessLoginResult.REMOTE_ACCESS_LOGIN_RESULT_SERVICE_UNAVAILABLE,
  );
  void _finish(api.RemoteAccessLoginResult result) {
    if (_closed) return;
    stop();
    if (_active) {
      onEnd();
    } else {
      report(result);
    }
  }

  void stop() {
    if (_closed) return;
    _closed = true;
    _timer?.cancel();
    unawaited(_incoming?.cancel());
    engine.dispose();
    image?.dispose();
    image = null;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

final _scanCodes = {
  for (final entry in kWindowsToPhysicalKey.entries) entry.value: entry.key,
};
(int, int)? rdpKey(PhysicalKeyboardKey key, bool release) {
  final code = _scanCodes[key];
  if (code == null) return null;
  final extended = switch (code >> 8) {
    0xe0 => 0x0100,
    0xe1 => 0x0200,
    _ => 0,
  };
  return (extended | (release ? 0x8000 : 0), code & 0xff);
}

class RemoteDesktopView extends StatefulWidget {
  const RemoteDesktopView(this.desktop, {super.key});
  final RdpDesktop desktop;
  @override
  State<RemoteDesktopView> createState() => _RemoteDesktopViewState();
}

class _RemoteDesktopViewState extends State<RemoteDesktopView> {
  final _focus = FocusNode();
  int _buttons = 0;
  final _held = <PhysicalKeyboardKey>{};
  void _key(PhysicalKeyboardKey key, bool release) {
    final code = rdpKey(key, release);
    if (code != null) widget.desktop.send(false, code.$1, code.$2, 0);
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.desktop,
    builder: (context, _) {
      final frame = widget.desktop.image;
      if (frame == null) {
        return const Center(
          child: Text('Ожидается изображение рабочего стола'),
        );
      }
      return Focus(
        focusNode: _focus,
        autofocus: true,
        onFocusChange: (focused) {
          if (!focused) {
            for (final key in _held) {
              _key(key, true);
            }
            _held.clear();
          }
        },
        onKeyEvent: (node, event) {
          final key = event.physicalKey;
          if (rdpKey(key, false) == null) return KeyEventResult.ignored;
          final release = event is KeyUpEvent;
          if (release) {
            _held.remove(key);
          } else {
            _held.add(key);
          }
          _key(key, release);
          return KeyEventResult.handled;
        },
        child: Center(
          child: AspectRatio(
            aspectRatio: frame.width / frame.height,
            child: LayoutBuilder(
              builder: (context, box) {
                void pointer(PointerEvent event) {
                  final x =
                      (event.localPosition.dx * frame.width / box.maxWidth)
                          .floor()
                          .clamp(0, frame.width - 1);
                  final y =
                      (event.localPosition.dy * frame.height / box.maxHeight)
                          .floor()
                          .clamp(0, frame.height - 1);
                  final changed = _buttons ^ event.buttons;
                  _buttons = event.buttons;
                  for (final (mask, flag) in const [
                    (1, 0x1000),
                    (2, 0x2000),
                    (4, 0x4000),
                  ]) {
                    if ((changed & mask) != 0) {
                      widget.desktop.send(
                        true,
                        flag | ((_buttons & mask) != 0 ? 0x8000 : 0),
                        x,
                        y,
                      );
                    }
                  }
                  if (changed == 0) widget.desktop.send(true, 0x0800, x, y);
                }

                return Listener(
                  onPointerDown: (e) {
                    _focus.requestFocus();
                    pointer(e);
                  },
                  onPointerMove: pointer,
                  onPointerHover: pointer,
                  onPointerUp: pointer,
                  onPointerCancel: pointer,
                  child: RawImage(image: frame, fit: BoxFit.fill),
                );
              },
            ),
          ),
        ),
      );
    },
  );
}
