import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/client/remote_access_client.dart';
import 'package:endlessnet_client_ui/mcp/protocol.dart';
import 'package:endlessnet_client_ui/mcp/remote_controller.dart';
import 'package:endlessnet_client_ui/mcp/remote_tools.dart';
import 'package:endlessnet_client_ui/remote_access/host_trust.dart';
import 'package:endlessnet_client_ui/remote_access/rdp_engine.dart';
import 'package:endlessnet_client_ui/remote_access/remote_page.dart';
// ignore: implementation_imports
import 'package:file_selector_windows/src/messages.g.dart'
    show FileDialogResult, FileSelectorApi;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grpc/grpc.dart' as grpc;
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';

class _KeyFile extends Fake implements File {
  final pem = OpenSSHEd25519KeyPair(
    Uint8List(32),
    Uint8List(64),
    'fixture',
  ).toPem();
  @override
  String get path => 'fixture';
  @override
  Uri get uri => Uri.file(path);
  @override
  Future<int> length() async => pem.length;
  @override
  Future<String> readAsString({Encoding encoding = utf8}) async => pem;
}

Future<void> _selectKey(WidgetTester tester) async {
  const open = BasicMessageChannel<Object?>(
    'dev.flutter.pigeon.file_selector_windows.FileSelectorApi.showOpenDialog',
    FileSelectorApi.pigeonChannelCodec,
  );
  final messenger = tester.binding.defaultBinaryMessenger;
  final key = _KeyFile();
  messenger.setMockDecodedMessageHandler<Object?>(
    open,
    (_) async => [
      FileDialogResult(paths: [key.path]),
    ],
  );
  addTearDown(() => messenger.setMockDecodedMessageHandler(open, null));
  await IOOverrides.runZoned(() async {
    await tester.tap(find.text('Выбрать закрытый ключ SSH'));
    await tester.pumpAndSettle();
  }, createFile: (_) => key);
}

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
  Completer<void>? activateGate;
  api.SubmitRemoteAccessCodeRequest? submitted;
  Completer<api.RemoteAccessSnapshot>? prepareGate;
  Completer<api.RemoteAccessSnapshot>? closeGate;
  bool loseActivationReply = false;
  bool rejectTotp = false;
  Object? verificationFailure;
  Object? stateFailure;
  bool skipCode = false;
  Duration lifetime = const Duration(minutes: 5);
  api.RemoteAccessPhase? preparationPhase;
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
          challengeExpiresAt: Timestamp.fromDateTime(clock.now().add(lifetime)),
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
      preparationPhase ??
          (skipCode
              ? api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_START
              : api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP),
    );
    return prepareGate == null ? snapshot : await prepareGate!.future;
  }

  @override
  Future<void> verify(
    api.SubmitRemoteAccessCodeRequest request,
    Duration timeout,
  ) async {
    calls.add('verify');
    submitted = request;
    expect(request.view, view);
    expect(request.totpCode, '123456');
    if (verificationFailure case final failure?) throw failure;
    if (rejectTotp) throw StateError('private identity response');
    await verifyGate?.future;
  }

  @override
  Future<api.RemoteAccessSnapshot> activate(
    api.RemoteAccessView view,
    Duration timeout,
  ) async {
    calls.add('activate');
    await activateGate?.future;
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
    if (stateFailure case final failure?) throw failure;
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
  Future<api.Status> status(Duration timeout) async {
    statusReads++;
    return current;
  }

  int statusReads = 0;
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

  Future<void> page(
    WidgetTester tester, {
    api.RemoteAccessProtocol protocol =
        api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
  }) async {
    client.rpc.target
      ..protocol = protocol
      ..port = switch (protocol) {
        api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH => 22,
        api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP => 3389,
        _ => 0,
      };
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
  }

  final code = find.widgetWithText(TextField, 'Код TOTP EndlessNet');
  Future<void> connect(WidgetTester tester) async {
    await tester.tap(find.text('Подключиться'));
    await tester.pumpAndSettle();
  }

  for (final skip in [true, false]) {
    for (final protocol in [
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL,
    ]) {
      testWidgets('remote page $protocol skipCode=$skip', (tester) async {
        client.rpc.skipCode = skip;
        await page(tester, protocol: protocol);
        expect(code, findsNothing);
        expect(client.rpc.calls, ['prepare']);
        if (client.rpc.target.port != 0) {
          await connect(tester);
          expect(find.text('Заполните данные входа.'), findsOneWidget);
          expect(code, findsNothing);
          await tester.enterText(find.byType(TextField).first, 'operator');
          if (client.rpc.target.port == 22) {
            await _selectKey(tester);
          } else {
            await tester.enterText(
              find.byType(TextField).last,
              'test-password',
            );
          }
        }
        await connect(tester);
        if (!skip) {
          final dialog = find.byType(AlertDialog);
          expect(find.descendant(of: dialog, matching: code), findsOneWidget);
          for (final part in [
            protocolName(client.rpc.target),
            'target.example',
            'account',
            'network',
            if (client.rpc.target.port != 0) '${client.rpc.target.port}',
          ]) {
            expect(
              find.descendant(of: dialog, matching: find.textContaining(part)),
              findsWidgets,
            );
          }
          expect(client.rpc.calls, ['prepare']);
          expect(client.statusReads, 1);
          await tester.enterText(code, '123456');
          await tester.pump();
          await tester.tap(find.text('Подтвердить'));
          await tester.pumpAndSettle();
        }
        expect(code, findsNothing);
        expect(client.rpc.calls, [
          'prepare',
          if (!skip) ...['state', 'verify'],
          'state',
          'activate',
          'open',
        ]);
        expect(client.statusReads, skip ? 3 : 4);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    }
  }
  final desktop = TargetPlatformVariant.only(TargetPlatform.windows);
  final confirm = find.widgetWithText(FilledButton, 'Подтвердить');

  Future<void> rdpForm(WidgetTester tester) async {
    await page(tester);
    await tester.enterText(find.byType(TextField).first, 'operator');
    await tester.enterText(find.byType(TextField).at(1), 'test-password');
  }

  Future<void> prompt(WidgetTester tester) async {
    await rdpForm(tester);
    await connect(tester);
    expect(code, findsOneWidget);
    await tester.enterText(code, '123456');
    await tester.pump();
  }

  for (final skip in [true, false]) {
    testWidgets('Android RDP keeps inline confirmation skipCode=$skip', (
      tester,
    ) async {
      client.rpc.skipCode = skip;
      await rdpForm(tester);
      if (skip) {
        expect(code, findsNothing);
        await connect(tester);
      } else {
        expect(code, findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        await tester.enterText(code, '123456');
        await tester.tap(find.text('Подтвердить и подключиться'));
        await tester.pumpAndSettle();
      }
      expect(client.rpc.calls, [
        'prepare',
        if (!skip) ...['state', 'verify'],
        'state',
        'activate',
        'open',
      ]);
      expect(client.statusReads, skip ? 3 : 4);
      await tester.pumpWidget(const SizedBox());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('replacing the profile removes the prompt without submitting', (
    tester,
  ) async {
    await prompt(tester);
    final input = tester.widget<TextField>(code).controller!;
    client.current = client.current.deepCopy()..activeProfileId = 'changed';
    await page(tester);
    expect(input.text, isEmpty);
    expect(code, findsNothing);
    expect(client.rpc.calls.where((c) => c != 'state'), ['prepare', 'close']);
  }, variant: desktop);

  testWidgets('late activation cannot open a channel in another profile', (
    tester,
  ) async {
    final gate = client.rpc.activateGate = Completer<void>();
    await prompt(tester);
    await tester.tap(confirm);
    await tester.pump();
    expect(client.rpc.calls.last, 'activate');
    client.current = client.current.deepCopy()..activeProfileId = 'changed';
    gate.complete();
    await tester.pumpAndSettle();
    expect(client.rpc.calls.where((c) => c != 'state'), [
      'prepare',
      'verify',
      'activate',
      'close',
    ]);
  }, variant: desktop);

  testWidgets('expired preparation cannot start even without TOTP', (
    tester,
  ) async {
    client.rpc.skipCode = true;
    client.rpc.lifetime = Duration.zero;
    await page(tester);
    expect(find.text('Подключиться'), findsNothing);
    expect(code, findsNothing);
    expect(client.rpc.calls, ['prepare', 'close']);
  }, variant: desktop);

  testWidgets('unknown phase cannot start', (tester) async {
    client.rpc.preparationPhase =
        api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_UNSPECIFIED;
    await page(tester);
    expect(find.text('Состояние неизвестно'), findsOneWidget);
    expect(code, findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(client.rpc.calls, ['prepare']);
  }, variant: desktop);

  testWidgets('cancel and back retire the attempt and clear the dialog', (
    tester,
  ) async {
    await prompt(tester);
    final first = client.rpc.view!.attemptId;
    final input = tester.widget<TextField>(code);
    expect(input.obscureText, isTrue);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(input.controller!.text, isEmpty);
    expect(find.text('operator'), findsOneWidget);
    expect(client.rpc.calls, ['prepare', 'close']);
    expect(client.statusReads, 1);
    await connect(tester);
    expect(client.rpc.view!.attemptId, isNot(first));
    expect(tester.widget<TextField>(code).controller!.text, isEmpty);
    await tester.enterText(code, '12ab34');
    await tester.pump();
    expect(tester.widget<TextField>(code).controller!.text, '1234');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(code, findsNothing);
    expect(client.rpc.calls, ['prepare', 'close', 'prepare', 'close']);
    await tester.pumpWidget(const SizedBox());
    expect(client.rpc.calls, ['prepare', 'close', 'prepare', 'close']);
  }, variant: desktop);

  testWidgets('retry uses new explicit code policy only on demand', (
    tester,
  ) async {
    await prompt(tester);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    client.rpc.skipCode = true;
    await connect(tester);
    expect(code, findsNothing);
    expect(client.rpc.calls, [
      'prepare',
      'close',
      'prepare',
      'state',
      'activate',
      'open',
    ]);
    await tester.pumpWidget(const SizedBox());
  }, variant: desktop);

  testWidgets('leaving during retry closes the new preparation once', (
    tester,
  ) async {
    await prompt(tester);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    final gate = client.rpc.prepareGate = Completer<api.RemoteAccessSnapshot>();
    await tester.tap(find.text('Подключиться'));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    gate.complete(client.rpc.snapshot);
    await tester.pumpAndSettle();
    expect(client.rpc.calls, ['prepare', 'close', 'prepare', 'close']);
  }, variant: desktop);

  for (final (error, message) in [
    (
      grpc.GrpcError.failedPrecondition('client.remote.confirmation_required'),
      'Подтверждение не принято',
    ),
    (
      grpc.GrpcError.permissionDenied('client.remote.denied'),
      'Подтверждение не принято',
    ),
    (grpc.GrpcError.unavailable('private'), 'Служба недоступна'),
    (
      grpc.GrpcError.unauthenticated('client.remote.session_required'),
      'введите свежий код',
    ),
  ]) {
    testWidgets('verification error ${error.code} gives safe guidance', (
      tester,
    ) async {
      client.rpc.verificationFailure = error;
      await prompt(tester);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(client.rpc.submitted!.totpCode, isEmpty);
      expect(client.rpc.calls, ['prepare', 'state', 'verify', 'close']);
    }, variant: desktop);
  }

  for (final (error, message) in [
    (grpc.GrpcError.unauthenticated('private'), 'Войдите в EndlessNet'),
    (grpc.GrpcError.unavailable('private'), 'Служба недоступна'),
  ]) {
    testWidgets('failed freshness read ${error.code} never submits the code', (
      tester,
    ) async {
      await prompt(tester);
      client.rpc.stateFailure = error;
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);
      expect(client.rpc.calls, ['prepare', 'state', 'close']);
    }, variant: desktop);
  }

  testWidgets(
    'lost activation reply reads the same view and never activates twice',
    (tester) async {
      client.rpc.loseActivationReply = true;
      await prompt(tester);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(client.rpc.calls, [
        'prepare',
        'state',
        'verify',
        'state',
        'activate',
        'state',
        'open',
      ]);
      await tester.pumpWidget(const SizedBox());
    },
    variant: desktop,
  );

  for (final change in ['phase', 'expiry', 'profile']) {
    testWidgets('Android cannot submit after $change', (tester) async {
      client.rpc.lifetime = const Duration(seconds: 10);
      await rdpForm(tester);
      await tester.enterText(code, '123456');
      if (change == 'expiry') {
        await tester.pump(const Duration(seconds: 10));
      } else {
        if (change == 'profile') {
          client.current = client.current.deepCopy()..activeProfileId = 'other';
        } else {
          client.rpc.snapshot = client.rpc.snapshot.deepCopy()
            ..phase = api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_START;
        }
        await tester.tap(find.text('Подтвердить и подключиться'));
      }
      await tester.pumpAndSettle();
      expect(code, findsNothing);
      expect(client.rpc.calls.where((c) => c != 'state'), ['prepare', 'close']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('rejected code fails closed without leaking input or error', (
    tester,
  ) async {
    client.rpc.rejectTotp = true;
    await prompt(tester);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(client.rpc.calls.where((c) => c != 'state'), [
      'prepare',
      'verify',
      'close',
    ]);
    expect(client.rpc.submitted!.totpCode, isEmpty);
    expect(
      find.textContaining('Не удалось подтвердить запуск'),
      findsOneWidget,
    );
    expect(find.textContaining('123456'), findsNothing);
    expect(find.textContaining('private identity'), findsNothing);
    expect(find.text('Подключиться'), findsNothing);
  }, variant: desktop);

  for (final change in ['profile', 'attempt', 'target', 'phase']) {
    testWidgets('changed $change while prompting blocks submission', (
      tester,
    ) async {
      await prompt(tester);
      switch (change) {
        case 'profile':
          client.current = client.current.deepCopy()..activeProfileId = 'other';
        case 'attempt':
          client.rpc.snapshot = client.rpc.snapshot.deepCopy()
            ..attemptId = 'another';
        case 'target':
          client.rpc.snapshot = client.rpc.snapshot.deepCopy()
            ..target.port = 3390;
        case 'phase':
          client.rpc.snapshot = client.rpc.snapshot.deepCopy()
            ..phase = api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_START;
      }
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(client.rpc.calls.where((c) => c != 'state'), ['prepare', 'close']);
    }, variant: desktop);
  }

  testWidgets('expiry dismisses only the prompt and erases its input', (
    tester,
  ) async {
    client.rpc.lifetime = const Duration(seconds: 10);
    await prompt(tester);
    final input = tester.widget<TextField>(code).controller!;
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(input.text, isEmpty);
    expect(code, findsNothing);
    expect(find.textContaining('Срок запуска истёк'), findsOneWidget);
    expect(client.rpc.calls.where((c) => c != 'state'), ['prepare', 'close']);
  }, variant: desktop);

  testWidgets('page disposal with prompt open sends no confirmation', (
    tester,
  ) async {
    await prompt(tester);
    final input = tester.widget<TextField>(code).controller!;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(input.text, isEmpty);
    expect(client.rpc.calls.where((c) => c != 'state'), ['prepare', 'close']);
  }, variant: desktop);

  for (final change in ['none', 'profile', 'attempt', 'close', 'expiry']) {
    testWidgets('single submission and late verification after $change', (
      tester,
    ) async {
      client.rpc.lifetime = const Duration(seconds: 10);
      final gate = client.rpc.verifyGate = Completer<void>();
      await prompt(tester);
      final submit = tester.widget<FilledButton>(confirm).onPressed!;
      submit();
      submit();
      await tester.pump();
      expect(client.rpc.calls.where((c) => c == 'verify'), hasLength(1));
      expect(client.rpc.calls, isNot(contains('activate')));
      switch (change) {
        case 'profile':
          client.current = client.current.deepCopy()..activeProfileId = 'other';
        case 'attempt':
          client.rpc.snapshot = client.rpc.snapshot.deepCopy()
            ..attemptId = 'other';
        case 'close':
          await tester.pumpWidget(const SizedBox());
        case 'expiry':
          await tester.pump(const Duration(seconds: 10));
      }
      gate.complete();
      await tester.pumpAndSettle();
      expect(client.rpc.submitted!.totpCode, isEmpty);
      expect(client.rpc.calls.where((c) => c != 'state'), [
        'prepare',
        'verify',
        if (change == 'none') ...['activate', 'open'] else 'close',
      ]);
      await tester.pumpWidget(const SizedBox());
    }, variant: desktop);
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
