import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/client/remote_access_client.dart';
import 'package:endlessnet_client_ui/client/contract_identity.dart';
import 'package:endlessnet_client_ui/remote_access/host_trust.dart';
import 'package:endlessnet_client_ui/remote_access/rdp_desktop.dart';
import 'package:endlessnet_client_ui/remote_access/rdp_engine.dart';
import 'package:endlessnet_client_ui/remote_access/ssh_terminal.dart';
import 'package:endlessnet_client_ui/remote_access/view_channel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart' show PhysicalKeyboardKey;
import 'package:grpc/grpc.dart' as grpc;

class _TestKeyBytes implements SSHSignature, SSHHostKey {
  @override
  Uint8List encode() => Uint8List.fromList([1, 2, 3]);
}

class _Engine implements RdpEngine {
  @override
  RdpPhase phase = RdpPhase.negotiating;
  @override
  String get fingerprint => 'ab' * 32;
  final pins = <bool>[];
  final users = <String>[];
  final events = <(bool, int, int, int)>[];
  bool closed = false;
  RdpFrame? next;
  @override
  bool pin(bool accept) {
    pins.add(accept);
    return true;
  }

  @override
  bool login(String user, String password) {
    users.add(user);
    return validLocalLogin(user, password);
  }

  @override
  bool feed(Uint8List bytes) => !closed;
  @override
  Uint8List read() => Uint8List(0);
  @override
  RdpFrame? frame() {
    final f = next;
    next = null;
    return f;
  }

  @override
  bool input(bool mouse, int flags, int x, int y) {
    events.add((mouse, flags, x, y));
    return true;
  }

  @override
  void dispose() {
    closed = true;
  }
}

class _Pins implements RemotePins {
  final values = <String, String>{};
  @override
  Future<String?> read(String scope) async => values[scope];
  @override
  Future<bool> replace(String scope, String? previous, String next) async {
    if (values[scope] != previous) return false;
    values[scope] = next;
    return true;
  }
}

class _Frames implements RemoteAccessRequests {
  late final StreamSubscription<api.OpenRemoteAccessStreamRequest> outgoing;
  final received = <api.OpenRemoteAccessStreamRequest>[];
  late final replies = StreamController<api.OpenRemoteAccessStreamResponse>();
  @override
  Stream<api.OpenRemoteAccessStreamResponse> open(
    Stream<api.OpenRemoteAccessStreamRequest> frames,
  ) {
    outgoing = frames.listen(received.add);
    return replies.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ClosingFrames extends _Frames {
  final requests = <api.RemoteAccessView>[];
  final reply = Completer<api.RemoteAccessSnapshot>();

  @override
  Future<api.RemoteAccessSnapshot> close(
    api.RemoteAccessView view,
    Duration timeout,
  ) {
    requests.add(view);
    return reply.future;
  }
}

void main() {
  for (final reason in ['revoked', 'lost', 'overflow', 'rollback', 'resume']) {
    test('paused assistance renderer: $reason', () async {
      final rpc = _Frames();
      final view = newRemoteView('profile');
      final initial = api.RemoteAccessSnapshot(
        attemptId: view.attemptId,
        sessionId: 'session',
        targetServerName: 'desktop',
        target: api.RemoteAccessTarget(
          protocol: api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL,
        ),
      );
      initial.ensureAccessUntil().seconds =
          initial.accessUntil.seconds + 2000000000;
      var closes = 0;
      final channel = ViewChannel(rpc, view, initial, (_) {}, () => closes++)
        ..open();
      final seen = <int>[];
      final sub = channel.input.listen(seen.addAll);
      void publish(api.RemoteAccessPhase phase) {
        rpc.replies.add(
          api.OpenRemoteAccessStreamResponse(
            state: api.RemoteAccessSnapshot.fromBuffer(initial.writeToBuffer())
              ..phase = phase,
          ),
        );
      }

      publish(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE);
      await Future<void>.delayed(Duration.zero);
      sub.pause();
      for (var i = 0; i < 3; i++) {
        rpc.replies.add(api.OpenRemoteAccessStreamResponse(data: [i]));
      }
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      expect(channel.closed, isFalse);
      switch (reason) {
        case 'revoked':
          publish(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED);
        case 'lost':
          unawaited(rpc.replies.close());
        case 'overflow':
          for (var i = 0; i < 17; i++) {
            rpc.replies.add(
              api.OpenRemoteAccessStreamResponse(data: Uint8List(65536)),
            );
          }
        case 'rollback':
          publish(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_CONSENT);
        case 'resume':
          sub.resume();
      }
      await Future<void>.delayed(Duration.zero);
      expect(channel.closed, reason != 'resume');
      if (reason != 'resume') sub.resume();
      await Future<void>.delayed(Duration.zero);
      expect(seen, reason == 'resume' ? [0, 1, 2] : <int>[]);
      channel.close();
      expect(closes, 1);
      await sub.cancel();
      await rpc.outgoing.cancel();
      await rpc.replies.close();
    });
  }

  test(
    'assistance waits for consent and preserves early RFB bytes until attach',
    () async {
      final rpc = _Frames();
      final view = newRemoteView('profile');
      final initial = api.RemoteAccessSnapshot(
        attemptId: view.attemptId,
        sessionId: 'session',
        targetServerName: 'desktop',
        target: api.RemoteAccessTarget(
          protocol: api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW,
        ),
      );
      initial.ensureAccessUntil().seconds =
          initial.accessUntil.seconds + 1800000000;
      final states = <api.RemoteAccessPhase>[];
      final channel = ViewChannel(
        rpc,
        view,
        initial,
        (s) => states.add(s.phase),
        () {},
      )..open();
      for (final phase in [
        api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_CONSENT,
        api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE,
      ]) {
        rpc.replies.add(
          api.OpenRemoteAccessStreamResponse(
            state: api.RemoteAccessSnapshot.fromBuffer(initial.writeToBuffer())
              ..phase = phase,
          ),
        );
      }
      rpc.replies.add(
        api.OpenRemoteAccessStreamResponse(data: 'RFB'.codeUnits),
      );
      await Future<void>.delayed(Duration.zero);
      expect(states.last, api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE);
      expect(
        await channel.input.first.timeout(const Duration(seconds: 1)),
        'RFB'.codeUnits,
      );
      expect(rpc.received.any((m) => m.hasLoginResult()), isFalse);
      channel.close();
      await rpc.outgoing.cancel();
      await rpc.replies.close();
    },
  );

  test('only the personal factor precondition prompts for enrollment', () {
    const reason = 'client.remote.confirmation_required';
    expect(
      remoteEnrollmentRequired(const grpc.GrpcError.failedPrecondition(reason)),
      isTrue,
    );
    expect(
      remoteEnrollmentRequired(
        const grpc.GrpcError.failedPrecondition('stale revision'),
      ),
      isFalse,
    );
    expect(
      remoteEnrollmentRequired(const grpc.GrpcError.permissionDenied(reason)),
      isFalse,
    );
    expect(remoteEnrollmentRequired(StateError(reason)), isFalse);
  });

  test(
    'cancel waits for the original prepare, including a lost reply',
    () async {
      for (final lostReply in [false, true]) {
        final rpc = _ClosingFrames(), view = newRemoteView('profile');
        final pending = Completer<api.RemoteAccessSnapshot>();
        final stopped = requestRemoteClose(
          rpc,
          view,
          const Duration(seconds: 2),
          preparing: pending.future,
        );
        expect(rpc.requests, isEmpty);
        if (lostReply) {
          pending.completeError(StateError('lost prepare reply'));
        } else {
          pending.complete(api.RemoteAccessSnapshot(attemptId: view.attemptId));
        }
        await Future<void>.delayed(Duration.zero);
        expect(rpc.requests.single, same(view));
        final receipt = api.RemoteAccessSnapshot(
          attemptId: view.attemptId,
          reason: api.RemoteAccessReason.REMOTE_ACCESS_REASON_CANCELLED,
        );
        rpc.reply.complete(receipt);
        expect(await stopped, same(receipt));
      }
    },
  );

  test('only available Windows protocols appear on the peer card', () {
    const ssh = api.Capability.CAPABILITY_REMOTE_SSH;
    const rdp = api.Capability.CAPABILITY_REMOTE_RDP;
    api.CapabilityStatus capability(
      api.Capability value,
      api.Availability availability,
    ) => api.CapabilityStatus(
      capability: value,
      platform: api.Platform.PLATFORM_WINDOWS,
      restriction: api.Restriction(availability: availability),
    );
    final runtime = api.RuntimeInfo(
      build: api.BuildIdentity(platform: api.Platform.PLATFORM_WINDOWS),
    );
    expect(availableRemoteProtocols(null), isEmpty);
    expect(availableRemoteProtocols(runtime), isEmpty);
    runtime.capabilities.addAll([
      capability(ssh, api.Availability.AVAILABILITY_AVAILABLE),
      capability(rdp, api.Availability.AVAILABILITY_PERMISSION_REQUIRED),
    ]);
    expect(availableRemoteProtocols(runtime), {
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH,
    });
    runtime.capabilities.last.restriction.availability =
        api.Availability.AVAILABILITY_AVAILABLE;
    expect(availableRemoteProtocols(runtime), {
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
    });
    runtime.capabilities.add(
      capability(ssh, api.Availability.AVAILABILITY_PERMISSION_REQUIRED),
    );
    expect(availableRemoteProtocols(runtime), {
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
    });
    runtime.capabilities.clear();
    runtime.contractSha256 = clientContractSha256;
    expect(availableRemoteProtocols(runtime), {
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL,
    });
    runtime.build.platform = api.Platform.PLATFORM_LINUX;
    expect(availableRemoteProtocols(runtime), isEmpty);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  test('SSH startup distinguishes host trust, rejected login and unavailable service', () {
    const denied = api
        .RemoteAccessLoginResult
        .REMOTE_ACCESS_LOGIN_RESULT_TARGET_AUTH_FAILED;
    const untrusted = api
        .RemoteAccessLoginResult
        .REMOTE_ACCESS_LOGIN_RESULT_TARGET_IDENTITY_REJECTED;
    const unavailable = api
        .RemoteAccessLoginResult
        .REMOTE_ACCESS_LOGIN_RESULT_SERVICE_UNAVAILABLE;
    for (final (error, expected) in <(Object, api.RemoteAccessLoginResult)>[
      (SSHAuthFailError('all methods refused'), denied),
      (SSHDisconnectError(14, ''), denied),
      (SSHAuthAbortError('', SSHDisconnectError(15, '')), denied),
      (SSHHostkeyError('signature'), untrusted),
      (SSHAuthAbortError('', SSHHostkeyError('signature')), untrusted),
      (SSHAuthAbortError('timeout'), unavailable),
      (SSHAuthAbortError('', SSHSocketError('lost')), unavailable),
      (SSHHandshakeError('protocol version'), unavailable),
      (SSHDisconnectError(10, 'authentication failed'), unavailable),
      (SSHChannelRequestError('PTY refused'), unavailable),
    ]) {
      expect(sshStartupFailure(error, hostRejected: false), expected);
    }
    expect(
      sshStartupFailure(SSHSocketError('closed'), hostRejected: true),
      untrusted,
    );
  });

  test('SSH signs only with the selected identity after host verification and discards a signature on close', () async {
    var live = true;
    final signed = <List<int>>[], result = Completer<SSHSignature>();
    final public = _TestKeyBytes();
    final key = SSHIdentity.custom(
      type: 'ssh-ed25519',
      publicKey: public,
      signer: (data) {
        signed.add(data.toList());
        return result.future;
      },
    );
    final login = SshKeyLogin('operator', [key], () => live);
    final selected = login.identities.single,
        message = Uint8List.fromList([7, 8]);
    expect(login.username, 'operator');
    expect(selected.toPublicKey(), same(public));
    expect(selected.shouldProbe, isTrue);
    await expectLater(selected.sign(message), throwsStateError);
    expect(signed, isEmpty);
    expect(await login.verify(() async => true), isTrue);
    final pending = selected.sign(message);
    live = false;
    result.complete(_TestKeyBytes());
    await expectLater(pending, throwsStateError);
    expect(signed, [
      [7, 8],
    ]);
    expect(login.authenticatedByKey, isFalse);
    live = true;
    await login.verify(() async => true);
    expect(await selected.sign(message), isA<SSHSignature>());
    expect(login.authenticatedByKey, isTrue);
    await login.verify(() async => false);
    await expectLater(selected.sign(message), throwsStateError);
    expect(login.authenticatedByKey, isFalse);
  });
  test('SSH PTY preserves terminal UTF-8, forwards input and resize, and releases both readers', () async {
    final pty = TerminalPty(),
        stdout = StreamController<Uint8List>(),
        stderr = StreamController<Uint8List>();
    final writes = <int>[], sizes = <(int, int, int, int)>[];
    pty.terminal.resize(92, 30, 700, 480);
    pty.attach(
      stdout.stream,
      stderr.stream,
      writes.addAll,
      (w, h, x, y) => sizes.add((w, h, x, y)),
      () => fail('unexpected stream failure'),
    );
    final text = utf8.encode('Привет');
    stdout.add(Uint8List.fromList(text.sublist(0, 1)));
    stdout.add(Uint8List.fromList(text.sublist(1)));
    await Future<void>.delayed(Duration.zero);
    expect(pty.terminal.buffer.getText(), contains('Привет'));
    pty.terminal.onOutput!('ls\r');
    pty.terminal.resize(110, 36, 900, 600);
    expect(writes, utf8.encode('ls\r'));
    expect(sizes, [(92, 30, 700, 480), (110, 36, 900, 600)]);
    pty.dispose();
    expect(pty.terminal.onOutput, isNull);
    expect(stdout.hasListener, isFalse);
    expect(stderr.hasListener, isFalse);
    await stdout.close();
    await stderr.close();
  });
  test('RDP waits for fingerprint decision, requests local credentials once and fences input', () async {
    final native = _Engine(), decision = Completer<bool>();
    final states = <api.RemoteAccessLoginResult>[];
    final desktop = RdpDesktop(
      native,
      (_) => decision.future,
      () => ('operator', 'temporary'),
      (_) {},
      states.add,
      () {},
    );
    native.phase = RdpPhase.fingerprint;
    desktop.poll();
    desktop.send(false, 0, 30, 0);
    native.phase = RdpPhase.credentials;
    desktop.poll();
    expect(native.users, isEmpty);
    expect(native.events, isEmpty);
    decision.complete(true);
    await Future<void>.delayed(Duration.zero);
    desktop.poll();
    desktop.poll();
    expect(native.users, ['operator']);
    expect(native.pins, [true]);
    native.phase = RdpPhase.desktop;
    native.next = RdpFrame(
      2,
      1,
      Uint8List.fromList([10, 20, 30, 255, 40, 50, 60, 255]),
    );
    final drawn = Completer<void>();
    desktop.addListener(() {
      if (desktop.image != null && !drawn.isCompleted) drawn.complete();
    });
    desktop.poll();
    await drawn.future.timeout(const Duration(seconds: 5));
    expect((desktop.image!.width, desktop.image!.height), (2, 1));
    expect(states, [
      api.RemoteAccessLoginResult.REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED,
    ]);
    expect(rdpKey(PhysicalKeyboardKey.arrowLeft, true), (0x8100, 0x4b));
    desktop.send(false, 0x8100, 0x4b, 0);
    desktop.send(true, 0x9000, 1, 0);
    desktop.stop();
    desktop.send(true, 0x800, 0, 0);
    expect(native.events, [(false, 0x8100, 0x4b, 0), (true, 0x9000, 1, 0)]);
    expect(native.closed, isTrue);
    desktop.dispose();
  });
  test('RDP rejects a changed certificate before accessing credentials; close cancels a pending decision', () async {
    for (final close in [false, true]) {
      final native = _Engine()..phase = RdpPhase.fingerprint;
      final decision = Completer<bool>(),
          states = <api.RemoteAccessLoginResult>[];
      final desktop = RdpDesktop(
        native,
        (_) => decision.future,
        () => throw StateError('credentials requested'),
        (_) {},
        states.add,
        () {},
      );
      desktop.poll();
      if (close) desktop.stop();
      decision.complete(close);
      await Future<void>.delayed(Duration.zero);
      expect(native.pins, close ? isEmpty : [false]);
      expect(
        states,
        close
            ? isEmpty
            : [
                api
                    .RemoteAccessLoginResult
                    .REMOTE_ACCESS_LOGIN_RESULT_TARGET_IDENTITY_REJECTED,
              ],
      );
      expect(native.users, isEmpty);
      desktop.dispose();
    }
  });
  test('RDP propagates target login rejection and accepts only local account names', () {
    for (final user in [
      'DOMAIN\\alice',
      'user@example.org',
      'a/b',
      'u\x00ser',
    ]) {
      expect(validLocalLogin(user, 'pass'), isFalse);
    }
    final native = _Engine()..phase = RdpPhase.credentials;
    final states = <api.RemoteAccessLoginResult>[];
    final desktop = RdpDesktop(
      native,
      (_) async => false,
      () => ('local', 'password'),
      (_) {},
      states.add,
      () {},
    );
    desktop.poll();
    native.phase = RdpPhase.loginFailed;
    desktop.poll();
    expect(states, [
      api.RemoteAccessLoginResult.REMOTE_ACCESS_LOGIN_RESULT_TARGET_AUTH_FAILED,
    ]);
    expect(native.closed, isTrue);
    desktop.dispose();
  });
  test('fingerprint confirmation is scoped to profile and service and survives cancellation', () async {
    final pins = _Pins();
    final target = api.RemoteAccessTarget(
      accountId: 'a',
      networkId: 'n',
      nodeId: 'node',
      protocol: api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH,
      port: 22,
    );
    final a = remotePinScope('profile', target);
    final first = sha256.convert([1]).toString(),
        next = sha256.convert([2]).toString();
    final displayed =
        'SHA256:${base64.encode(sha256.convert([1]).bytes).replaceAll('=', '')}';
    expect(normalizeHostFingerprint(displayed), first);
    expect(normalizeHostFingerprint('fingerprint'), isNull);
    int prompted = 0;
    Future<bool> check(String value, bool accept) => verifyRemoteFingerprint(
      pins: pins,
      scope: a,
      sha256Hex: value,
      current: () => true,
      confirm: (old) async {
        prompted++;
        expect(old, value == first ? isNull : first);
        return accept;
      },
    );
    expect(await check(first, true), isTrue);
    expect(await check(first, false), isTrue);
    expect(prompted, 1);
    expect(await check(next, false), isFalse);
    expect(await pins.read(a), first);
    expect(await check(next, true), isTrue);
    expect(await pins.read(a), next);
    expect(remotePinScope('other', target), isNot(a));
    target.protocol = api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP;
    expect(await pins.read(remotePinScope('profile', target)), isNull);
    target.protocol = api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH;
    target.port = 2222;
    expect(await pins.read(remotePinScope('profile', target)), isNull);
    final other = sha256.convert([3]).toString();
    expect(
      await verifyRemoteFingerprint(
        pins: pins,
        scope: a,
        sha256Hex: first,
        current: () => true,
        confirm: (_) async {
          pins.values[a] = other;
          return true;
        },
      ),
      isFalse,
    );
    expect(await pins.read(a), other);
  });
  test('corrupt or truncated pin journal cannot establish trust', () {
    final key = sha256.convert([1]).toString(),
        value = sha256.convert([2]).toString();
    final row = '$key $value', check = sha256.convert(ascii.encode(row));
    Uint8List record(String payload) =>
        Uint8List.fromList(ascii.encode('EN-REMOTE-TRUST-1\n$payload'));
    expect(
      WindowsRemotePins.decodeRemotePins(record('$row $check\n'))[key],
      value,
    );
    expect(
      () => WindowsRemotePins.decodeRemotePins(record('$row $check')),
      throwsFormatException,
    );
    expect(
      () => WindowsRemotePins.decodeRemotePins(record('$row $value\n')),
      throwsFormatException,
    );
  });
  for (final protocol in [
    api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH,
    api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
  ]) {
    test(
      'view answers a fresh probe once and fences data on close for ${protocol.name}',
      () async {
        final rpc = _Frames(), view = newRemoteView('profile');
        final initial = api.RemoteAccessSnapshot(
          attemptId: view.attemptId,
          sessionId: 'session',
          targetServerName: 'host',
          target: api.RemoteAccessTarget(
            accountId: 'a',
            networkId: 'n',
            nodeId: 'dst',
            protocol: protocol,
            port: protocol.value == 1 ? 22 : 3389,
          ),
          phase: api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED,
        );
        final phases = <api.RemoteAccessPhase>[], bytes = <int>[];
        var ended = 0;
        final channel = ViewChannel(
          rpc,
          view,
          initial,
          (s) => phases.add(s.phase),
          () => ended++,
        );
        channel.input.listen(bytes.addAll);
        channel.open();
        Future<void> flush() => Future<void>.delayed(Duration.zero);
        await flush();
        expect(rpc.received.single.attach, view);
        expect(() => channel.write([1]), throwsStateError);
        rpc.replies.add(
          api.OpenRemoteAccessStreamResponse(presenceProbe: List.filled(32, 8)),
        );
        await flush();
        expect(rpc.received.length, 1);
        channel.heartbeat();
        channel.heartbeat();
        await flush();
        expect(rpc.received.last.presenceReply, List.filled(32, 8));
        expect(rpc.received.length, 2);
        final login = api.RemoteAccessSnapshot.fromBuffer(
          initial.writeToBuffer(),
        )..phase = api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN;
        rpc.replies.add(api.OpenRemoteAccessStreamResponse(state: login));
        rpc.replies.add(api.OpenRemoteAccessStreamResponse(data: [7, 8]));
        await flush();
        channel.write([1, 2, 3]);
        channel.login(
          api.RemoteAccessLoginResult.REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED,
        );
        await flush();
        expect(bytes, [7, 8]);
        expect(phases.single, login.phase);
        expect(rpc.received[2].data, [1, 2, 3]);
        expect(
          rpc.received[3].loginResult,
          api.RemoteAccessLoginResult.REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED,
        );
        rpc.outgoing.pause();
        channel.write([9, 9]);
        await flush();
        channel.close();
        rpc.outgoing.resume();
        await flush();
        expect(rpc.received.length, 4);
        channel.heartbeat();
        expect(() => channel.write([4]), throwsStateError);
        expect(ended, 1);
        await rpc.replies.close();
      },
    );
    test(
      'operator close fences bytes before IPC detach for ${protocol.name}',
      () async {
        for (final lostReply in [false, true]) {
          final rpc = _ClosingFrames(), view = newRemoteView('profile');
          final initial = api.RemoteAccessSnapshot(
            attemptId: view.attemptId,
            sessionId: 'session',
            target: api.RemoteAccessTarget(protocol: protocol),
            targetServerName: 'host',
          );
          var detached = 0;
          final channel = ViewChannel(
            rpc,
            view,
            initial,
            (_) {},
            () => detached++,
          )..open();
          final input = <int>[];
          channel.input.listen(input.addAll);
          final login = api.RemoteAccessSnapshot.fromBuffer(
            initial.writeToBuffer(),
          )..phase = api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN;
          rpc.replies.add(api.OpenRemoteAccessStreamResponse(state: login));
          rpc.replies.add(
            api.OpenRemoteAccessStreamResponse(
              presenceProbe: List.filled(32, 7),
            ),
          );
          await Future<void>.delayed(Duration.zero);
          rpc.outgoing.pause();
          channel.write([1]);
          final stopped = requestRemoteClose(
            rpc,
            view,
            const Duration(seconds: 2),
            channel: channel,
          );
          expect(rpc.requests.single, same(view));
          expect(detached, 0);
          expect(channel.closed, isTrue);
          expect(() => channel.write([2]), throwsStateError);
          rpc.replies.add(api.OpenRemoteAccessStreamResponse(data: [3]));
          rpc.outgoing.resume();
          channel.heartbeat();
          await Future<void>.delayed(Duration.zero);
          expect(detached, 0);
          expect(input, isEmpty);
          expect(rpc.received.single.attach, view);
          if (lostReply) {
            rpc.reply.completeError(StateError('lost close reply'));
            await expectLater(stopped, throwsStateError);
          } else {
            final accepted = api.RemoteAccessSnapshot(
              attemptId: view.attemptId,
              phase: api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_CLOSING,
            );
            rpc.reply.complete(accepted);
            expect(await stopped, same(accepted));
          }
          expect(detached, 1);
          expect(rpc.received.length, 1);
          await rpc.replies.close();
        }
      },
    );
    test(
      'a failed target login cannot become active for ${protocol.name}',
      () async {
        final rpc = _Frames(), view = newRemoteView('profile');
        final initial = api.RemoteAccessSnapshot(
          attemptId: view.attemptId,
          sessionId: 'session',
          targetServerName: 'verified',
          target: api.RemoteAccessTarget(protocol: protocol),
          phase: api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED,
        );
        final phases = <api.RemoteAccessPhase>[];
        final channel = ViewChannel(
          rpc,
          view,
          initial,
          (s) => phases.add(s.phase),
          () {},
        )..open();
        final login = api.RemoteAccessSnapshot.fromBuffer(
          initial.writeToBuffer(),
        )..phase = api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN;
        rpc.replies.add(api.OpenRemoteAccessStreamResponse(state: login));
        await Future<void>.delayed(Duration.zero);
        channel.login(
          api
              .RemoteAccessLoginResult
              .REMOTE_ACCESS_LOGIN_RESULT_TARGET_AUTH_FAILED,
        );
        expect(() => channel.write([3]), throwsStateError);
        final active = api.RemoteAccessSnapshot.fromBuffer(
          login.writeToBuffer(),
        )..phase = api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE;
        rpc.replies.add(api.OpenRemoteAccessStreamResponse(state: active));
        await Future<void>.delayed(Duration.zero);
        expect(channel.closed, isTrue);
        expect(phases, [login.phase]);
        await rpc.replies.close();
      },
    );
  }
}
