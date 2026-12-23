import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/client/remote_access_client.dart';
import 'package:endlessnet_client_ui/mcp/protocol.dart';
import 'package:endlessnet_client_ui/mcp/remote_controller.dart';
import 'package:endlessnet_client_ui/mcp/remote_tools.dart';
import 'package:endlessnet_client_ui/remote_access/host_trust.dart';
import 'package:endlessnet_client_ui/remote_access/rdp_engine.dart';
import 'package:endlessnet_client_ui/remote_access/remote_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Pins implements RemotePins {
  String? value;
  @override
  Future<String?> read(String scope) async => value;
  @override
  Future<bool> replace(String scope, String? expected, String next) async {
    if (expected != value) return false;
    value = next;
    return true;
  }
}

class _Engine implements RdpEngine {
  @override
  RdpPhase phase = RdpPhase.fingerprint;
  @override
  String fingerprint = 'ab' * 32;
  bool closed = false, draw = true;
  final credentials = <(String, String)>[];
  final events = <(bool, int, int, int)>[];
  @override
  bool pin(bool accept) {
    phase = accept ? RdpPhase.credentials : RdpPhase.rejected;
    return true;
  }

  @override
  bool login(String username, String password) {
    credentials.add((username, password));
    phase = RdpPhase.desktop;
    return true;
  }

  @override
  bool feed(Uint8List bytes) => !closed;
  @override
  Uint8List read() => Uint8List(0);
  @override
  RdpFrame? frame() {
    if (!draw) return null;
    draw = false;
    return RdpFrame(2, 1, Uint8List.fromList([0, 0, 255, 255, 0, 255, 0, 255]));
  }

  @override
  bool input(bool mouse, int flags, int x, int y) {
    events.add((mouse, flags, x, y));
    return !closed;
  }

  @override
  void dispose() {
    closed = true;
  }
}

class _Rpc implements RemoteAccessRequests {
  final target = api.RemoteAccessTarget(
    accountId: 'account',
    networkId: 'network',
    nodeId: 'target',
    port: 3389,
    protocol: api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
  );
  api.RemoteAccessView? view;
  api.RemoteAccessSnapshot snapshot = api.RemoteAccessSnapshot();
  final calls = <String>[];
  Completer<void>? verifyGate;
  Completer<api.RemoteAccessSnapshot>? prepareGate;
  Completer<api.RemoteAccessSnapshot>? closeGate;
  bool loseActivationReply = false;
  bool rejectTotp = false;
  bool skipCode = false;
  int until = 2000000000;
  final replies = StreamController<api.OpenRemoteAccessStreamResponse>();
  StreamSubscription<api.OpenRemoteAccessStreamRequest>? subscription;
  final outgoing = <api.OpenRemoteAccessStreamRequest>[];
  api.RemoteAccessSnapshot stateFor(api.RemoteAccessPhase phase) =>
      api.RemoteAccessSnapshot(
          attemptId: view!.attemptId,
          target: target,
          sessionId:
              phase ==
                      api
                          .RemoteAccessPhase
                          .REMOTE_ACCESS_PHASE_AWAITING_START ||
                  phase ==
                      api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP
              ? ''
              : 'session',
          targetServerName: 'target.example',
          phase: phase,
        )
        ..ensureAccessUntil().seconds =
            api.RemoteAccessSnapshot().accessUntil.seconds + until;
  void emit(api.RemoteAccessPhase phase) {
    snapshot = stateFor(phase);
    replies.add(api.OpenRemoteAccessStreamResponse(state: snapshot));
  }

  @override
  Future<api.ListRemoteAccessOptionsResponse> options(
    api.ListRemoteAccessOptionsRequest request,
    Duration timeout,
  ) async {
    calls.add('options');
    expect(request.targetNodeId, 'target');
    return api.ListRemoteAccessOptionsResponse(options: [target]);
  }

  @override
  Future<api.RemoteAccessSnapshot> prepare(
    api.PrepareRemoteAccessRequest request,
    Duration timeout,
  ) async {
    calls.add('prepare');
    view = request.view;
    expect(request.mutation.expectedInstanceId, 'instance');
    snapshot = stateFor(
      skipCode
          ? api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_START
          : api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP,
    );
    return prepareGate == null ? snapshot : await prepareGate!.future;
  }

  @override
  Future<void> verify(
    api.SubmitRemoteAccessCodeRequest request,
    Duration timeout,
  ) async {
    calls.add('verify');
    expect(request.totpCode, '123456');
    if (rejectTotp) throw StateError('private identity response');
    await verifyGate?.future;
  }

  @override
  Future<api.RemoteAccessSnapshot> activate(
    api.RemoteAccessView view,
    Duration timeout,
  ) async {
    calls.add('activate');
    snapshot = stateFor(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED);
    if (loseActivationReply) throw StateError('lost reply');
    return snapshot;
  }

  @override
  Future<api.RemoteAccessSnapshot> state(
    api.RemoteAccessView view,
    Duration timeout,
  ) async {
    calls.add('state');
    return snapshot;
  }

  @override
  Future<api.RemoteAccessSnapshot> close(
    api.RemoteAccessView view,
    Duration timeout,
  ) async {
    calls.add('close');
    return closeGate == null
        ? snapshot = stateFor(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED)
        : await closeGate!.future;
  }

  @override
  Stream<api.OpenRemoteAccessStreamResponse> open(
    Stream<api.OpenRemoteAccessStreamRequest> frames,
  ) {
    calls.add('open');
    subscription = frames.listen((f) {
      outgoing.add(f);
      if (f.hasLoginResult() &&
          f.loginResult ==
              api
                  .RemoteAccessLoginResult
                  .REMOTE_ACCESS_LOGIN_RESULT_AUTHENTICATED) {
        emit(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE);
      }
    });
    return replies.stream;
  }

  Future<void> dispose() async {
    await subscription?.cancel();
    if (subscription == null) replies.stream.listen((_) {});
    await replies.close();
  }
}

class _Client implements RemoteAccessClient {
  final rpc = _Rpc();
  api.Status current = api.Status(
    activeProfileId: 'profile',
    nodeId: 'source',
    accountId: 'account',
    network: api.Network(id: 'network'),
    metadata: api.SnapshotMetadata(instanceId: 'instance'),
  );
  @override
  RemoteAccessRequests get remoteAccess => rpc;
  @override
  Future<api.Status> status(Duration timeout) async => current;
}

Future<void> tick([int milliseconds = 40]) =>
    Future<void>.delayed(Duration(milliseconds: milliseconds));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Client client;
  late _Engine engine;
  late _Pins pins;
  late RemoteMcpController controller;
  late bool allowed;
  late bool Function() owner;
  late Json attempt;
  Future<Json> call(String name, [Json? args]) => controller.invoke(
    name,
    args ?? {'attemptId': attempt['attemptId']},
    owner,
  );
  Future<void> prepare() async {
    attempt = await call('rdp_prepare', {'nodeId': 'target', 'port': 3389});
    expect(attempt['error'], isNull);
  }

  Future<Json> start({bool withCode = true}) => call('rdp_start', {
    'attemptId': attempt['attemptId'],
    if (withCode) 'totp': '123456',
    'username': 'operator',
    'password': 'secret-test-password',
  });
  test('RDP uses only the code condition returned by the server', () async {
    client.rpc.skipCode = true;
    await prepare();
    expect(attempt['totpRequired'], false);
    expect((await start())['error'], 'unexpectedTotp');
    expect((await start(withCode: false))['error'], isNull);
    expect(client.rpc.calls, isNot(contains('verify')));
    expect(client.rpc.calls, contains('activate'));
  });
  Future<void> attach() async {
    await start();
    client.rpc.emit(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN);
    await tick();
  }

  for (final skip in [true, false]) {
    for (final protocol in [
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW,
    ]) {
      testWidgets('remote page $protocol skipCode=$skip', (tester) async {
        client.rpc.skipCode = skip;
        client.rpc.target.protocol = protocol;
        await tester.pumpWidget(
          MaterialApp(
            home: RemoteAccessPage(
              client: client,
              target: client.rpc.target,
              status: client.current,
              timeout: const Duration(seconds: 1),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('Код TOTP EndlessNet'),
          skip ? findsNothing : findsOneWidget,
        );
        expect(
          find.text(skip ? 'Подключиться' : 'Подтвердить и подключиться'),
          findsOneWidget,
        );
        expect(client.rpc.calls, isNot(contains('activate')));
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      });
    }
  }
  setUp(() {
    client = _Client();
    engine = _Engine();
    pins = _Pins();
    allowed = true;
    owner = () => allowed;
    controller = RemoteMcpController(
      client,
      null,
      const Duration(seconds: 1),
      pins: pins,
      engine: (_, _) => engine,
      currentStatus: () => client.current,
    );
  });
  tearDown(() async {
    controller.dispose();
    await tick(1);
    await client.rpc.dispose();
  });

  test(
    'MCP schemas reject missing, extra, malformed and incompatible arguments',
    () {
      for (final (name, args) in <(String, Json)>[
        ('rdp_prepare', {'nodeId': 'target'}),
        (
          'rdp_start',
          {
            'attemptId': 'a',
            'totp': '12345a',
            'username': 'u',
            'password': 's',
          },
        ),
        ('rdp_trust', {'attemptId': 'a', 'fingerprint': 'yes'}),
        ('rdp_pointer', {'attemptId': 'a', 'x': -1, 'y': 0, 'action': 'click'}),
        ('rdp_pointer', {'attemptId': 'a', 'x': 0, 'y': 0, 'action': 'scroll'}),
        (
          'rdp_pointer',
          {'attemptId': 'a', 'x': 0, 'y': 0, 'action': 'move', 'delta': 1},
        ),
        ('rdp_text', {'attemptId': 'a', 'text': 'x' * 257}),
        ('rdp_key', {'attemptId': 'a', 'scanCode': 256}),
        ('rdp_screenshot', {'attemptId': 'a', 'profile': 'other'}),
      ]) {
        expect(validRemoteArguments(name, args), isFalse, reason: name);
      }
      expect(
        validRemoteArguments('rdp_text', {
          'attemptId': 'a',
          'text': 'Привет 😀',
        }),
        isTrue,
      );
    },
  );

  test(
    'prepare selects only an allowed exact target and exposes no secret',
    () async {
      expect(
        (await call('rdp_prepare', {
          'nodeId': 'target',
          'port': 3390,
        }))['error'],
        'rdpNotAllowed',
      );
      expect(client.rpc.calls, ['options']);
      await prepare();
      expect(attempt['phase'], contains('AWAITING_STEP_UP'));
      expect(jsonEncode(attempt), isNot(contains('viewSecret')));
      client.rpc.target.accountId = 'foreign';
      expect(
        (await call('rdp_prepare', {
          'nodeId': 'target',
          'port': 3389,
        }))['error'],
        'rdpNotAllowed',
      );
    },
  );

  test(
    'requires TOTP, fences other MCP channels and does not retry start',
    () async {
      await prepare();
      expect(attempt['totpRequired'], true);
      expect((await start(withCode: false))['error'], 'totpRequired');
      bool other() => true;
      expect(
        (await controller.invoke('rdp_state', {
          'attemptId': attempt['attemptId'],
        }, other))['error'],
        'attemptUnavailable',
      );
      expect(
        (await call('rdp_key', {
          'attemptId': attempt['attemptId'],
          'scanCode': 30,
        }))['error'],
        'desktopNotActive',
      );
      await start();
      expect((await start())['error'], 'newAttemptRequired');
      expect(client.rpc.calls.where((v) => v == 'verify').length, 1);
      expect(client.rpc.calls.where((v) => v == 'activate').length, 1);
    },
  );

  test(
    'lost activation reply reads the same attempt without another activation',
    () async {
      await prepare();
      client.rpc.loseActivationReply = true;
      expect((await start())['error'], isNull);
      expect(client.rpc.calls, [
        'options',
        'prepare',
        'verify',
        'activate',
        'state',
        'open',
      ]);
    },
  );

  test('certificate decision precedes credentials; PNG and all input reach the active desktop', () async {
    await prepare();
    await attach();
    expect(engine.credentials, isEmpty);
    expect((await call('rdp_state'))['pendingFingerprint'], engine.fingerprint);
    expect(
      (await call('rdp_trust', {
        'attemptId': attempt['attemptId'],
        'fingerprint': 'cd' * 32,
      }))['error'],
      'fingerprintMismatch',
    );
    expect(engine.credentials, isEmpty);
    await call('rdp_trust', {
      'attemptId': attempt['attemptId'],
      'fingerprint': engine.fingerprint,
    });
    Json screenshot = {};
    for (var i = 0; i < 50; i++) {
      await tick(20);
      screenshot = await call('rdp_screenshot');
      if (screenshot['image'] != null) break;
    }
    expect(engine.credentials, [('operator', 'secret-test-password')]);
    expect(pins.value, engine.fingerprint);
    expect(screenshot['width'], 2);
    expect(screenshot['height'], 1);
    expect(
      base64Decode((screenshot['image'] as Json)['data'] as String).take(8),
      [137, 80, 78, 71, 13, 10, 26, 10],
    );
    expect(
      jsonEncode(await call('rdp_state')),
      isNot(contains('secret-test-password')),
    );
    await call('rdp_pointer', {
      'attemptId': attempt['attemptId'],
      'x': 1,
      'y': 0,
      'action': 'click',
    });
    await call('rdp_pointer', {
      'attemptId': attempt['attemptId'],
      'x': 1,
      'y': 0,
      'action': 'scroll',
      'delta': -120,
    });
    await call('rdp_key', {
      'attemptId': attempt['attemptId'],
      'scanCode': 75,
      'extended': true,
    });
    await call('rdp_text', {'attemptId': attempt['attemptId'], 'text': 'Я😀'});
    expect(engine.events.take(6), [
      (true, 0x9000, 1, 0),
      (true, 0x1000, 1, 0),
      (true, 0x0800, 1, 0),
      (true, 0x0388, 0, 0),
      (false, 0x0100, 75, 0),
      (false, 0x8100, 75, 0),
    ]);
    expect(engine.events.skip(6), [
      for (final unit in 'Я😀'.codeUnits) ...[
        (false, 0, unit, 1),
        (false, 0x8000, unit, 1),
      ],
    ]);
    final count = engine.events.length;
    expect(
      (await call('rdp_pointer', {
        'attemptId': attempt['attemptId'],
        'x': 2,
        'y': 0,
        'action': 'click',
      }))['error'],
      'coordinatesOutsideDesktop',
    );
    expect(engine.events.length, count);
    controller.revoke(owner);
    await call('rdp_close');
    expect(engine.closed, isTrue);
    expect((await call('rdp_screenshot'))['error'], 'attemptClosed');
  });

  test('revocation while verifying TOTP cannot activate or attach', () async {
    await prepare();
    client.rpc.verifyGate = Completer<void>();
    final pending = start();
    await tick(1);
    allowed = false;
    controller.revoke(owner);
    client.rpc.verifyGate!.complete();
    expect((await pending)['error'], 'accessRevoked');
    expect(client.rpc.calls, isNot(contains('activate')));
    expect(client.rpc.calls, contains('close'));
  });

  test(
    'failed TOTP never activates and errors reveal no dependency response',
    () async {
      await prepare();
      client.rpc.rejectTotp = true;
      final result = await start();
      expect(result, {'error': 'rdpOperationFailed'});
      expect(client.rpc.calls, isNot(contains('activate')));
      expect(client.rpc.calls, isNot(contains('open')));
      expect((await start())['error'], 'attemptClosed');
    },
  );

  test('revocation while preparing closes the eventual attempt', () async {
    client.rpc.prepareGate = Completer<api.RemoteAccessSnapshot>();
    final pending = call('rdp_prepare', {'nodeId': 'target', 'port': 3389});
    await tick(1);
    allowed = false;
    controller.revoke(owner);
    expect(client.rpc.calls, isNot(contains('close')));
    client.rpc.prepareGate!.complete(client.rpc.snapshot);
    expect((await pending)['error'], 'accessRevoked');
    await tick(1);
    expect(client.rpc.calls, contains('close'));
  });

  test(
    'revocation cancels pending certificate decision before login',
    () async {
      await prepare();
      await attach();
      allowed = false;
      controller.revoke(owner);
      await tick();
      expect(engine.closed, isTrue);
      expect(engine.credentials, isEmpty);
      expect(pins.value, isNull);
      allowed = true;
      expect(
        (await call('rdp_trust', {
          'attemptId': attempt['attemptId'],
          'fingerprint': engine.fingerprint,
        }))['error'],
        'attemptClosed',
      );
    },
  );

  test(
    'changed profile stops desktop and unconfirmed close remains explicit',
    () async {
      await prepare();
      await attach();
      client.rpc.closeGate = Completer<api.RemoteAccessSnapshot>();
      client.current = api.Status.fromBuffer(client.current.writeToBuffer())
        ..activeProfileId = 'other';
      expect((await call('rdp_state'))['error'], 'profileChanged');
      expect(engine.closed, isTrue);
      client.rpc.closeGate!.completeError(StateError('private RPC details'));
      await tick();
      client.current.activeProfileId = 'profile';
      final result = await call('rdp_close');
      expect(result['error'], 'closureUnconfirmed');
      expect(jsonEncode(result), isNot(contains('private RPC details')));
    },
  );

  test('VNC schemas require exact mode and validate optional TOTP without login or port', () {
    expect(remoteTools.keys.where((n) => n.startsWith('vnc_')), hasLength(9));
    expect(
      validRemoteArguments('vnc_prepare', {'nodeId': 'target', 'mode': 'view'}),
      isTrue,
    );
    expect(
      validRemoteArguments('vnc_start', {'attemptId': 'id', 'totp': '123456'}),
      isTrue,
    );
    for (final (name, args) in <(String, Json)>[
      ('vnc_start', {'attemptId': 'id', 'totp': '123456', 'password': 'x'}),
      ('vnc_start', {'attemptId': 'id', 'totp': '12345'}),
      ('vnc_prepare', {'nodeId': 'target', 'mode': 'admin'}),
      ('vnc_prepare', {'nodeId': 'target', 'mode': 'view', 'port': 0}),
      ('vnc_pointer', {'attemptId': 'id', 'x': 0, 'y': 0, 'action': 'scroll'}),
      ('vnc_text', {'attemptId': 'id', 'text': 'x' * 49}),
      ('vnc_key', {'attemptId': 'id', 'scanCode': 1}),
    ]) {
      expect(validRemoteArguments(name, args), isFalse);
    }
  });

  test('expired VNC authorization cannot open a stream', () async {
    client.rpc.target
      ..port = 0
      ..protocol = api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW;
    client.rpc.until = 1;
    attempt = await call('vnc_prepare', {'nodeId': 'target', 'mode': 'view'});
    expect(
      (await call('vnc_start', {
        'attemptId': attempt['attemptId'],
        'totp': '123456',
      }))['error'],
      'authorizationAbsent',
    );
    expect(client.rpc.calls, isNot(contains('open')));
    expect(client.rpc.calls, contains('close'));
  });
  for (final control in [false, true]) {
    test(
      'VNC consent, channel binding, frame and input control=$control',
      () async {
        final rpc = client.rpc;
        rpc.skipCode = !control;
        final mode = control ? 'control' : 'view';
        rpc.target
          ..port = 0
          ..protocol = control
              ? api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL
              : api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW;
        final targets = await call('vnc_targets', {'nodeId': 'target'});
        expect((targets['targets'] as List).single['mode'], mode);
        expect(
          (await call('vnc_prepare', {
            'nodeId': 'target',
            'mode': control ? 'view' : 'control',
          }))['error'],
          'vncNotAllowed',
        );
        attempt = await call('vnc_prepare', {'nodeId': 'target', 'mode': mode});
        expect(attempt['mode'], mode);
        final id = {'attemptId': attempt['attemptId']};
        expect((await call('rdp_state'))['error'], 'attemptUnavailable');
        expect(
          (await controller.invoke('vnc_state', id, () => true))['error'],
          'attemptUnavailable',
        );
        expect(attempt['totpRequired'], control);
        final launch = {...id, if (control) 'totp': '123456'};
        expect((await call('vnc_start', launch))['error'], isNull);
        expect(
          (await call('vnc_start', launch))['error'],
          'newAttemptRequired',
        );
        rpc.emit(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_CONSENT);
        await tick();
        expect((await call('vnc_screenshot'))['error'], 'desktopNotActive');
        expect(
          (await call('vnc_key', {...id, 'keysym': 65}))['error'],
          'desktopNotActive',
        );
        rpc.emit(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE);
        rpc.replies.add(
          api.OpenRemoteAccessStreamResponse(
            data: [
              ...'RFB 003.008\n'.codeUnits,
              1,
              1,
              0,
              0,
              0,
              0,
              0,
              2,
              0,
              1,
              ...List.filled(20, 0),
              0,
              0,
              0,
              1,
              0,
              0,
              0,
              0,
              0,
              2,
              0,
              1,
              0,
              0,
              0,
              0,
              1,
              2,
              3,
              0,
              4,
              5,
              6,
              0,
            ],
          ),
        );
        Json shot = {};
        for (var i = 0; i < 30; i++) {
          await tick(10);
          shot = await call('vnc_screenshot');
          if (shot['image'] != null) break;
        }
        expect(shot['width'], 2, reason: shot.toString());
        expect((shot['image'] as Json)['data'], startsWith('iVBOR'));
        final before = rpc.outgoing.length;
        for (final (name, args) in <(String, Json)>[
          ('vnc_pointer', {'x': 1, 'y': 0, 'action': 'click'}),
          ('vnc_key', {'keysym': 0xff0d}),
          ('vnc_text', {'text': 'Я😀'}),
        ]) {
          final result = await call(name, {...id, ...args});
          if (control) {
            expect(result['sent'], true);
          } else {
            expect(result['error'], 'viewOnly');
          }
        }
        await tick();
        final sent = rpc.outgoing.skip(before).map((f) => f.data).toList();
        if (control) {
          expect(sent, hasLength(8));
          expect(sent.first, [5, 1, 0, 1, 0, 0]);
          expect(sent[4], [4, 1, 0, 0, 1, 0, 4, 47]);
          expect(sent[6], [4, 1, 0, 0, 1, 1, 246, 0]);
          controller.revoke(owner);
        } else {
          expect(sent, isEmpty);
          expect((await call('vnc_close'))['closeRequested'], true);
        }
        expect((await call('vnc_screenshot'))['error'], 'attemptClosed');
        expect(
          (await call('vnc_key', {...id, 'keysym': 65}))['error'],
          'attemptClosed',
        );
        expect(rpc.calls, contains('close'));
      },
    );
  }
  for (final tool in ['rdp_screenshot', 'vnc_screenshot']) {
    test(
      '$tool returns screenshot as image content and keeps binary data out of structured metadata',
      () async {
        final mcp = UiMcpSession(
          (_, _) async => {
            'width': 2,
            'image': <String, Object?>{
              'type': 'image',
              'mimeType': 'image/png',
              'data': 'cG5n',
            },
          },
        );
        await mcp.handle({
          'jsonrpc': '2.0',
          'id': 1,
          'method': 'initialize',
          'params': <String, Object?>{
            'protocolVersion': '2025-11-25',
            'capabilities': <String, Object?>{},
            'clientInfo': <String, Object?>{},
          },
        });
        await mcp.handle({
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        });
        final response = await mcp.handle({
          'jsonrpc': '2.0',
          'id': 2,
          'method': 'tools/call',
          'params': <String, Object?>{
            'name': tool,
            'arguments': <String, Object?>{'attemptId': 'a'},
          },
        });
        final result = response!['result'] as Json;
        expect((result['content'] as List).last, {
          'type': 'image',
          'mimeType': 'image/png',
          'data': 'cG5n',
        });
        expect(result['structuredContent'], {'width': 2});
      },
    );
  }
}
