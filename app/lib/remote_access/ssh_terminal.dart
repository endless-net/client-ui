import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:xterm/xterm.dart';

import 'host_trust.dart';
import 'view_channel.dart';

typedef HostPrompt = Future<bool> Function(
  String algorithm,
  String fingerprint,
  String? previous,
);

final class TerminalPty {
  TerminalPty() {
    terminal.onResize = (columns, rows, width, height) {
      if (_closed || columns < 1 || rows < 1) return;
      config = SSHPtyConfig(
        width: columns,
        height: rows,
        pixelWidth: width,
        pixelHeight: height,
      );
      _resize?.call(columns, rows, width, height);
    };
  }
  final terminal = Terminal();
  var config = const SSHPtyConfig(width: 80, height: 24);
  void Function(int, int, int, int)? _resize;
  final _readers = <StreamSubscription<String>>[];
  bool _closed = false;
  void attach(
    Stream<Uint8List> output,
    Stream<Uint8List> errors,
    void Function(Uint8List) write,
    void Function(int, int, int, int) resize,
    void Function() failed,
  ) {
    if (_closed || _resize != null) throw StateError('PTY already attached');
    _resize = resize;
    resize(config.width, config.height, config.pixelWidth, config.pixelHeight);
    terminal.onOutput = (s) {
      if (!_closed) write(Uint8List.fromList(utf8.encode(s)));
    };
    for (final stream in [output, errors]) {
      _readers.add(
        stream
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true))
            .listen(
              (s) {
                if (!_closed) terminal.write(s);
              },
              onError: (Object _) {
                if (!_closed) failed();
              },
            ),
      );
    }
  }

  void dispose() {
    _closed = true;
    terminal.onOutput = null;
    terminal.onResize = null;
    _resize = null;
    for (final reader in _readers) {
      unawaited(reader.cancel());
    }
    _readers.clear();
  }
}

final class SshKeyLogin {
  SshKeyLogin(this.username, List<SSHIdentity> selected, this.live) {
    if (username.trim().isEmpty || selected.isEmpty) {
      throw ArgumentError('SSH identity');
    }
    identities = selected
        .map(
          (key) => SSHIdentity.custom(
            type: key.type,
            publicKey: key.toPublicKey(),
            shouldProbe: true,
            signer: (challenge) async {
              final generation = _generation;
              if (!live() || !_trusted) {
                throw StateError('SSH host key required');
              }
              final signature = await key.sign(challenge);
              if (!live() || generation != _generation || !_trusted) {
                throw StateError('SSH host changed');
              }
              _signed = true;
              return signature;
            },
          ),
        )
        .toList(growable: false);
  }
  final String username;
  final bool Function() live;
  late final List<SSHIdentity> identities;
  bool _signed = false, _trusted = false;
  int _generation = 0;
  bool get authenticatedByKey => _signed && _trusted && live();
  Future<bool> verify(Future<bool> Function() check) async {
    _trusted = false;
    final generation = ++_generation;
    final accepted = await check();
    if (generation != _generation || !live()) return false;
    return _trusted = accepted;
  }
}

api.RemoteAccessLoginResult sshStartupFailure(
  Object error, {
  required bool hostRejected,
}) {
  // dartssh2 wraps transport closure before authentication, including a failed
  // host signature. Never use the peer-controlled description as a reason.
  final cause = error is SSHAuthAbortError ? error.reason : error;
  if (hostRejected || cause is SSHHostkeyError) {
    return api
        .RemoteAccessLoginResult
        .REMOTE_ACCESS_LOGIN_RESULT_TARGET_IDENTITY_REJECTED;
  }
  // SSH_MSG_DISCONNECT reasons 14 and 15 reject the user's authentication
  // methods or username (RFC 4253 section 11.1).
  if (cause is SSHAuthFailError ||
      (cause is SSHDisconnectError &&
          (cause.reasonCode == 14 || cause.reasonCode == 15))) {
    return api
        .RemoteAccessLoginResult
        .REMOTE_ACCESS_LOGIN_RESULT_TARGET_AUTH_FAILED;
  }
  return api
      .RemoteAccessLoginResult
      .REMOTE_ACCESS_LOGIN_RESULT_SERVICE_UNAVAILABLE;
}

final class SshTerminal {
  SshTerminal(this.channel, this.pins, this.prompt, this.onEnd);
  final ViewChannel channel;
  final RemotePins pins;
  final HostPrompt prompt;
  final void Function() onEnd;
  final ptyView = TerminalPty();
  Terminal get terminal => ptyView.terminal;
  SSHClient? _client;
  SSHSession? _session;
  bool _closed = false, _rejected = false;
  bool get current => !_closed && !channel.closed;

  Future<void> start(String username, List<SSHKeyPair> keys) async {
    if (!current ||
        username.trim().isEmpty ||
        keys.isEmpty ||
        _client != null) {
      throw StateError('SSH identity required');
    }
    final login = SshKeyLogin(username, keys, () => current);
    try {
      final ssh = _client = SSHClient(
        _ViewSocket(channel),
        username: login.username,
        identities: login.identities,
        onVerifyHostKey: (algorithm, bytes) async {
          final displayed = ascii.decode(bytes, allowInvalid: true);
          final digest = normalizeHostFingerprint(displayed);
          try {
            final trusted = await login.verify(
              () async =>
                  digest != null &&
                  await verifyRemoteFingerprint(
                    pins: pins,
                    scope: remotePinScope(
                      channel.view.profile.profileId,
                      channel.initial.target,
                    ),
                    sha256Hex: digest,
                    confirm: (old) => prompt(algorithm, displayed, old),
                    current: () => current,
                  ),
            );
            _rejected = !trusted;
            return trusted;
          } catch (_) {
            _rejected = true;
            return false;
          }
        },
      );
      await ssh.authenticated;
      if (!login.authenticatedByKey) {
        throw SSHAuthFailError('SSH key login required');
      }
      final pty = await ssh.shell(pty: ptyView.config);
      if (!current) {
        pty.close();
        return;
      }
      _session = pty;
      ptyView.attach(pty.stdout, pty.stderr, pty.write, pty.resizeTerminal, () {
        if (current) onEnd();
      });
      channel.login(
        api.RemoteAccessLoginResult.REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED,
      );
    } catch (error) {
      if (current) {
        channel.login(sshStartupFailure(error, hostRejected: _rejected));
      }
      return;
    }
    try {
      await _session!.done;
    } catch (_) {
      // The server may close the PTY with an error after a successful login.
    } finally {
      if (current) onEnd();
    }
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    ptyView.dispose();
    _session?.close();
    _client?.close();
  }
}

// The SSH engine can only exchange bytes over its attached local RPC stream.
final class _ViewSocket extends SSHSocket {
  _ViewSocket(this.channel) {
    _subscription = _out.stream.listen(
      (bytes) {
        if (!channel.closed) channel.write(bytes);
      },
      onDone: _ended,
      onError: (Object _) => _ended(),
    );
  }
  final ViewChannel channel;
  final _out = StreamController<List<int>>(sync: true);
  late final StreamSubscription<List<int>> _subscription;
  final _done = Completer<void>();
  void _ended() {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Stream<Uint8List> get stream => channel.input;
  @override
  StreamSink<List<int>> get sink => _out.sink;
  @override
  Future<void> get done => _done.future;
  @override
  Future<void> close() async {
    await _out.close();
    _ended();
  }

  @override
  void destroy() {
    unawaited(_subscription.cancel());
    unawaited(_out.close());
    _ended();
  }
}
