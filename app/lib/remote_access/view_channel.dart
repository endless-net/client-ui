import 'dart:async';
import 'dart:collection';
import 'dart:math';
import 'dart:typed_data';

import 'package:endlessnet_client_api/client_api.dart' as api;

import '../client/remote_access_client.dart';

api.RemoteAccessView newRemoteView(String profile) {
  final random = Random.secure();
  Uint8List randomBytes(int count) =>
      Uint8List.fromList(List.generate(count, (_) => random.nextInt(256)));
  final id = randomBytes(16);
  id[6] = id[6] & 15 | 64;
  id[8] = id[8] & 63 | 128;
  final hex = id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return api.RemoteAccessView(
    profile: api.ProfileRef(profileId: profile),
    attemptId:
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}',
    viewSecret: randomBytes(32),
  );
}

/// Stop local I/O immediately. The owner-bound close carries operator intent;
/// canceling the IPC stream first would look like a lost widget to the service.
Future<api.RemoteAccessSnapshot> requestRemoteClose(
  RemoteAccessRequests rpc,
  api.RemoteAccessView view,
  Duration timeout, {
  Future<api.RemoteAccessSnapshot>? preparing,
  ViewChannel? channel,
}) async {
  channel?._stopIO();
  try {
    if (preparing != null) {
      try {
        await preparing;
      } catch (_) {
        // A lost prepare reply can still leave a challenge under this view.
      }
    }
    return await rpc.close(view, timeout);
  } finally {
    channel?.close();
  }
}

/// This object belongs to one mounted widget or authorized MCP attempt. Only
/// its admitted heartbeat timer may answer a pending probe. Mouse activity and
/// connection timers do not substitute for the owner's presence.
final class ViewChannel {
  ViewChannel(
    this.rpc,
    this.view,
    this.initial,
    this.onState,
    this.onClosed, {
    this.admitted,
  });
  final bool Function()? admitted;
  final RemoteAccessRequests rpc;
  final api.RemoteAccessView view;
  final api.RemoteAccessSnapshot initial;
  final void Function(api.RemoteAccessSnapshot) onState;
  final void Function() onClosed;
  late final _out = StreamController<api.OpenRemoteAccessStreamRequest>(
    sync: true,
    onListen: _scheduleFlush,
    onResume: _scheduleFlush,
  );
  final _pending = Queue<api.OpenRemoteAccessStreamRequest>();
  int _pendingBytes = 0;
  bool _flushScheduled = false;
  final _input = StreamController<Uint8List>(sync: true);
  StreamSubscription<api.OpenRemoteAccessStreamResponse>? _subscription;
  Timer? _timer;
  Uint8List? _probe;
  bool _closed = false, _detached = false, _ready = false;
  api.RemoteAccessLoginResult? _loginResult;
  bool get _loginFailed =>
      _loginResult != null &&
      _loginResult !=
          api.RemoteAccessLoginResult.REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED;
  bool get closed => _closed;
  Stream<Uint8List> get input => _input.stream;

  void open() {
    if (_subscription != null || _closed) {
      throw StateError('remote view closed');
    }
    _queue(api.OpenRemoteAccessStreamRequest(attach: view));
    _subscription = rpc
        .open(_out.stream)
        .listen(
          _receive,
          onError: (Object _) => close(),
          onDone: close,
          cancelOnError: true,
        );
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => heartbeat());
  }

  // Pausing the transport must not move pending payloads into an unbounded
  // StreamController queue. Closing discards every frame still owned by the UI.
  void _queue(api.OpenRemoteAccessStreamRequest frame) {
    if (_closed) return;
    if (_pending.length >= 128 ||
        _pendingBytes + frame.data.length > 1024 * 1024) {
      close();
      return;
    }
    _pending.addLast(frame);
    _pendingBytes += frame.data.length;
    _scheduleFlush();
  }

  void _scheduleFlush() {
    if (_closed || _flushScheduled) return;
    _flushScheduled = true;
    scheduleMicrotask(() {
      _flushScheduled = false;
      while (!_closed &&
          _out.hasListener &&
          !_out.isPaused &&
          _pending.isNotEmpty) {
        final frame = _pending.removeFirst();
        _pendingBytes -= frame.data.length;
        _out.add(frame);
      }
    });
  }

  void heartbeat() {
    if (admitted?.call() == false) {
      close();
      return;
    }
    final probe = _probe;
    if (_closed || _loginFailed || probe == null) return;
    _probe = null;
    _queue(api.OpenRemoteAccessStreamRequest(presenceReply: probe));
  }

  void _receive(api.OpenRemoteAccessStreamResponse frame) {
    if (admitted?.call() == false) {
      close();
      return;
    }
    if (_closed) return;
    switch (frame.whichFrame()) {
      case api.OpenRemoteAccessStreamResponse_Frame.presenceProbe:
        if (frame.presenceProbe.length != 32) {
          close();
          return;
        }
        _probe = Uint8List.fromList(frame.presenceProbe);
      case api.OpenRemoteAccessStreamResponse_Frame.data:
        if (_loginFailed) return;
        if (!_ready ||
            !_input.hasListener ||
            _input.isPaused ||
            frame.data.isEmpty ||
            frame.data.length > 65536) {
          close();
          return;
        }
        _input.add(Uint8List.fromList(frame.data));
      case api.OpenRemoteAccessStreamResponse_Frame.state:
        final s = frame.state;
        if (s.attemptId != view.attemptId ||
            s.sessionId != initial.sessionId ||
            s.target != initial.target ||
            s.targetServerName != initial.targetServerName) {
          close();
          return;
        }
        if (s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE &&
            (_loginResult !=
                    api
                        .RemoteAccessLoginResult
                        .REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED ||
                !_ready)) {
          close();
          return;
        }
        if (s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN) {
          _ready = true;
        }
        onState(s);
        if (s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_CLOSING ||
            s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED ||
            s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_DENIED) {
          close();
        }
      case api.OpenRemoteAccessStreamResponse_Frame.notSet:
        close();
    }
  }

  void write(List<int> data) {
    if (admitted?.call() == false) {
      close();
      return;
    }
    if (_closed || !_ready || _loginFailed) {
      throw StateError('remote stream unavailable');
    }
    for (var i = 0; i < data.length && !_closed; i += 65536) {
      _queue(
        api.OpenRemoteAccessStreamRequest(
          data: Uint8List.fromList(
            data.sublist(i, min(i + 65536, data.length)),
          ),
        ),
      );
    }
  }

  void login(api.RemoteAccessLoginResult result) {
    if (_closed || !_ready || _loginResult != null) return;
    _loginResult = result;
    if (_loginFailed) {
      _pending.clear();
      _pendingBytes = 0;
    }
    _queue(api.OpenRemoteAccessStreamRequest(loginResult: result));
  }

  void _stopIO() {
    _closed = true;
    _timer?.cancel();
    _probe = null;
    _pending.clear();
    _pendingBytes = 0;
  }

  void close() {
    if (_detached) return;
    _detached = true;
    _stopIO();
    unawaited(_subscription?.cancel());
    scheduleMicrotask(() {
      unawaited(_out.close());
      unawaited(_input.close());
    });
    onClosed();
  }
}
