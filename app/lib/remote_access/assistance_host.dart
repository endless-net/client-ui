import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/material.dart';

import '../client/remote_access_client.dart';
import 'assistance_consent.dart';

/// The stream is held by the target's active profile. It is never shared
/// with an operator widget or an automation client.
class AssistanceHost extends StatefulWidget {
  const AssistanceHost({super.key, required this.rpc, required this.profile});
  final PipeRemoteAccess rpc;
  final String profile;
  @override
  State<AssistanceHost> createState() => _AssistanceHostState();
}

class _AssistanceHostState extends State<AssistanceHost> {
  Timer? _retry;
  _ConsoleStream? _stream;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(AssistanceHost old) {
    super.didUpdateWidget(old);
    if (widget.profile != old.profile || widget.rpc != old.rpc) {
      _retry?.cancel();
      _stream?.stop();
      _listen();
    }
  }

  void _listen() {
    final stream = _ConsoleStream(widget.rpc, widget.profile);
    _stream = stream;
    stream.changed = () {
      if (mounted && identical(_stream, stream)) {
        setState(() {});
        if (stream.closed) {
          _retry = Timer(const Duration(seconds: 3), _listen);
        }
      }
    };
    stream.open();
  }

  @override
  void dispose() {
    _retry?.cancel();
    _stream?.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stream = _stream;
    final invitation = stream?.invite;
    if (stream == null || stream.closed || invitation == null) {
      return const SizedBox.shrink();
    }
    return SafeArea(
      child: AssistanceConsent(
        key: ObjectKey(stream),
        session: invitation.sessionId,
        operatorName: invitation.operatorUserId,
        device: invitation.sourceNodeId,
        control: stream.control,
        until: invitation.accessUntil.toDateTime(),
        active: stream.active,
        onAccept: stream.accept,
        onStop: stream.stop,
      ),
    );
  }
}

class _ConsoleStream {
  _ConsoleStream(this.rpc, this.profile);
  final PipeRemoteAccess rpc;
  final String profile;
  late final VoidCallback changed;
  late final _out = StreamController<api.WatchRemoteAssistanceRequest>(
    onPause: () {
      _pixels?.pause();
    },
    onResume: () {
      _pixels?.resume();
    },
  );
  StreamSubscription<api.WatchRemoteAssistanceResponse>? _input;
  StreamSubscription<List<int>>? _pixels;
  Process? _host;
  bool _ready = false;
  int _pending = 0;
  Timer? _expiry;
  api.RemoteAssistanceInvitation? invite;
  bool closed = false, active = false, _accepted = false;
  bool get control =>
      invite?.protocol ==
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL;
  bool get _valid =>
      !closed &&
      invite != null &&
      DateTime.now().isBefore(invite!.accessUntil.toDateTime());

  void open() {
    _out.add(
      api.WatchRemoteAssistanceRequest(
        attach: api.ProfileRef(profileId: profile),
      ),
    );
    _input = rpc
        .watchAssistance(_out.stream)
        .listen(
          _receive,
          onDone: stop,
          onError: (Object _) => stop(),
          cancelOnError: true,
        );
  }

  void accept() {
    if (!_valid || _accepted) {
      stop();
      return;
    }
    _accepted = true;
    final i = invite!;
    _out.add(
      api.WatchRemoteAssistanceRequest(
        decision: api.RemoteAssistanceDecision(
          sessionId: i.sessionId,
          challenge: i.challenge,
          acceptedProtocol: i.protocol,
        ),
      ),
    );
  }

  void _receive(api.WatchRemoteAssistanceResponse msg) {
    if (closed) return;
    switch (msg.whichFrame()) {
      case api.WatchRemoteAssistanceResponse_Frame.invitation:
        final i = msg.invitation;
        if (invite != null ||
            i.sessionId.isEmpty ||
            i.operatorUserId.isEmpty ||
            i.sourceNodeId.isEmpty ||
            i.challenge.length != 32 ||
            !i.hasAccessUntil() ||
            (i.protocol !=
                    api
                        .RemoteAccessProtocol
                        .REMOTE_ACCESS_PROTOCOL_VNC_CONTROL &&
                i.protocol !=
                    api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW)) {
          stop();
          return;
        }
        invite = i;
        if (!_valid) {
          stop();
          return;
        }
        _expiry = Timer(
          i.accessUntil.toDateTime().difference(DateTime.now()),
          stop,
        );
        changed();
      case api.WatchRemoteAssistanceResponse_Frame.presenceProbe:
        if (!_valid || msg.presenceProbe.length != 32) {
          stop();
          return;
        }
        _out.add(
          api.WatchRemoteAssistanceRequest(presenceReply: msg.presenceProbe),
        );
      case api.WatchRemoteAssistanceResponse_Frame.active:
        if (!msg.active || active || !_accepted || !_valid) {
          stop();
          return;
        }
        active = true;
        changed();
        unawaited(_launch());
      case api.WatchRemoteAssistanceResponse_Frame.data:
        if (!active ||
            !_valid ||
            !_ready ||
            _host == null ||
            _pending + msg.data.length > 131072 ||
            msg.data.isEmpty ||
            msg.data.length > 65536) {
          stop();
          return;
        }
        unawaited(_write(_host!.stdin, msg.data));
      case api.WatchRemoteAssistanceResponse_Frame.notSet:
        stop();
    }
  }

  Future<void> _write(IOSink input, List<int> data) async {
    _pending += data.length;
    try {
      input.add(data);
      await input.flush();
    } catch (_) {
      stop();
    } finally {
      _pending -= data.length;
    }
  }

  Future<void> _launch() async {
    try {
      final file = File(Platform.resolvedExecutable).parent.uri
          .resolve('client.exe')
          .toFilePath();
      final child = await Process.start(file, [
        control ? 'assist-control' : 'assist-view',
      ], runInShell: false);
      if (!_valid) {
        child.kill();
        return;
      }
      _host = child;
      unawaited(child.stderr.drain<void>());
      unawaited(
        child.stdin.done.catchError((Object _) {
          stop();
        }),
      );
      unawaited(
        child.exitCode.then((_) {
          stop();
        }),
      );
      _pixels = child.stdout.listen(
        (bytes) {
          if (!_valid) {
            stop();
            return;
          }
          // Only the approved native helper can start the RFB handshake.
          _ready = true;
          for (var i = 0; i < bytes.length; i += 65536) {
            _out.add(
              api.WatchRemoteAssistanceRequest(
                data: bytes.sublist(i, min(i + 65536, bytes.length)),
              ),
            );
          }
        },
        onDone: stop,
        onError: (Object _) => stop(),
        cancelOnError: true,
      );
      if (_out.isPaused) _pixels!.pause();
    } catch (_) {
      stop();
    }
  }

  void stop() {
    if (closed) return;
    closed = true;
    _expiry?.cancel();
    _host?.kill();
    unawaited(_pixels?.cancel());
    unawaited(_input?.cancel());
    unawaited(_out.close());
    scheduleMicrotask(changed);
  }
}
