import 'dart:async';

import 'package:endlessnet_client_ui/android_main.dart';
import 'package:endlessnet_client_ui/client/remote_access_client.dart';
import 'package:endlessnet_client_ui/remote_access/remote_page.dart';
import 'package:grpc/grpc.dart' as grpc;
import 'package:endlessnet_client_ui/client/contract_identity.dart';
import 'package:endlessnet_client_ui/client/session_login_client.dart';
import 'package:endlessnet_client_ui/client/session_login_correlation.dart';
import 'package:endlessnet_client_ui/session_login/android_recovery.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:flutter/material.dart';
import 'package:endlessnet_ui/endlessnet_ui.dart';
import 'package:endlessnet_client_ui/dashboard/device_name.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Phone
    implements RemoteAccessClient, RemoteAccessRequests, SessionLoginClient {
  final current = api.Status(
    metadata: api.SnapshotMetadata(
      instanceId: 'client',
      revision: api.SnapshotMetadata().revision + 1,
    ),
    activeProfileId: 'profile',
    nodeId: 'phone',
    accountId: 'account',
    network: api.Network(id: 'network'),
    agent: api.AgentStatus(
      snapshotState: api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT,
    ),
  );
  final pages = <String>[];
  Object? failure;
  api.SessionLoginAttempt? attempt;
  SessionLoginCorrelation? saved;

  @override
  Future<api.RuntimeInfo> runtimeInfo(Duration timeout) async =>
      api.RuntimeInfo(
        instanceId: 'client',
        protocol: 'endlessnet-client-ipc',
        contractSha256: clientContractSha256,
        callerAccess: api.Access.ACCESS_OWNER,
        capabilities: [
          api.CapabilityStatus(
            capability: api.Capability.CAPABILITY_SESSION_LOGIN,
            restriction: api.Restriction(
              availability: api.Availability.AVAILABILITY_AVAILABLE,
            ),
          ),
        ],
      );

  @override
  Future<api.GetSessionResponse> session(
    api.GetSessionRequest request,
    Duration timeout,
  ) async => api.GetSessionResponse(
    metadata: current.metadata,
    session: attempt?.hasSession() == true
        ? attempt!.session
        : api.Session(state: api.SessionState.SESSION_STATE_EXPIRED),
    loginAttempt: attempt,
  );

  @override
  Future<api.SessionLoginAttempt> startSessionLogin(
    api.StartSessionLoginRequest request,
    Duration timeout,
  ) async {
    expect(request.requestId, saved?.requestId);
    expect(request.profile.profileId, current.activeProfileId);
    expect(request.mutation.expectedRevision, current.metadata.revision);
    final now = DateTime.now().toUtc();
    final deadline = Timestamp.fromDateTime(
      now.add(const Duration(minutes: 5)),
    );
    return attempt = api.SessionLoginAttempt(
      profileId: request.profile.profileId,
      attemptId: 'login',
      requestId: request.requestId,
      purpose: request.purpose,
      createdAt: Timestamp.fromDateTime(now),
      deadline: deadline,
      metadata: current.metadata,
      pollAfterSeconds: 1,
      phase: api.SessionLoginPhase.SESSION_LOGIN_PHASE_AWAITING_CONFIRMATION,
      browserAction: api.SessionLoginBrowserAction(
        verificationUrl: 'https://admin.endlessnet.ru/native-login/check',
        expiresAt: deadline,
      ),
    );
  }

  bool empty = false;
  bool changed = false;

  @override
  RemoteAccessRequests get remoteAccess => this;

  @override
  Future<api.Status> status(Duration timeout) async =>
      changed ? api.Status(activeProfileId: 'other') : current;

  @override
  Future<api.ListRemoteAccessOptionsResponse> options(
    api.ListRemoteAccessOptionsRequest request,
    Duration timeout,
  ) async {
    expect(request.targetNodeId, 'pc');
    expect(request.profile.profileId, 'profile');
    pages.add(request.pageToken);
    if (empty) return api.ListRemoteAccessOptionsResponse();
    if (request.pageToken.isNotEmpty) {
      if (failure != null) throw failure!;
      return api.ListRemoteAccessOptionsResponse();
    }
    return api.ListRemoteAccessOptionsResponse(
      nextPageToken: 'next',
      options: [
        api.RemoteAccessTarget(
          nodeId: 'pc',
          accountId: 'account',
          networkId: 'network',
          protocol: api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
          port: 3389,
        ),
      ],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('Android RDP resumes a bound login without enrolling', (
    tester,
  ) async {
    const channel = MethodChannel('net.endlessnet/client');
    final phone = _Phone();
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      switch (call.method) {
        case 'readSessionRequest':
          return phone.saved?.encode();
        case 'saveSessionRequest':
          phone.saved = SessionLoginCorrelation.decode(
            call.arguments as Uint8List,
          );
          return null;
        case 'openSessionLogin':
          expect(
            call.arguments,
            'https://admin.endlessnet.ru/native-login/check',
          );
          return null;
        default:
          fail('unexpected action');
      }
    });
    Widget recovery() => MaterialApp(
      home: Scaffold(
        body: AndroidSessionRecovery(
          client: phone,
          channel: channel,
          status: phone.current,
        ),
      ),
    );
    await tester.pumpWidget(recovery());
    await tester.pumpAndSettle();
    expect(phone.attempt, isNull);
    await tester.tap(find.text('Войти снова'));
    await tester.pumpAndSettle();
    expect(phone.saved?.nodeId, 'phone');
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(recovery());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Открыть подтверждение входа'));
    await tester.pumpAndSettle();
    expect(calls.where((m) => m == 'saveSessionRequest'), hasLength(1));
    expect(calls.last, 'openSessionLogin');
    phone.attempt!
      ..clearBrowserAction()
      ..phase = api.SessionLoginPhase.SESSION_LOGIN_PHASE_SUCCEEDED
      ..pollAfterSeconds = 0
      ..session = api.Session(
        state: api.SessionState.SESSION_STATE_ACTIVE,
        expiresAt: Timestamp.fromDateTime(
          DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
      );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('Вход подтверждён'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  for (final (failure, message, login) in [
    (
      const grpc.GrpcError.unauthenticated('client.remote.session_required'),
      'Нужен повторный вход',
      true,
    ),
    (
      const grpc.GrpcError.permissionDenied('private'),
      'Доступ к этой машине запрещён',
      false,
    ),
    (
      const grpc.GrpcError.unavailable('private'),
      'Сервис проверки доступа недоступен',
      false,
    ),
    (
      const grpc.GrpcError.unauthenticated('private'),
      'Не удалось подтвердить список',
      false,
    ),
  ]) {
    testWidgets('Android RDP · $message', (tester) async {
      final phone = _Phone()..failure = failure;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RemoteMachineActions(
              client: phone,
              peer: api.Peer(id: 'pc'),
              status: phone.current,
              timeout: const Duration(seconds: 12),
              protocols: const {
                api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
              },
              sessionRecovery: (_) => const Text('Войти снова'),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Удалённый доступ'));
      await tester.pumpAndSettle();
      expect(find.textContaining(message), findsOneWidget);
      expect(find.text('Войти снова'), login ? findsOneWidget : findsNothing);
      expect(find.textContaining('private'), findsNothing);
      expect(find.text('Открыть RDP'), findsNothing);
      phone.failure = null;
      phone.changed = !login;
      await tester.tap(find.text('Проверить доступ снова'));
      await tester.pumpAndSettle();
      expect(phone.pages, login ? ['', 'next', '', 'next'] : ['', 'next']);
      expect(find.text('Открыть RDP'), login ? findsOneWidget : findsNothing);
      if (!login) {
        phone.changed = false;
        phone.empty = true;
        await tester.tap(find.text('Проверить доступ снова'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('нет доступных подключений'),
          findsOneWidget,
        );
      }
    });
  }
  testWidgets('Quota refusal clears browser action and offers explicit retry', (
    tester,
  ) async {
    const channel = MethodChannel('net.endlessnet/client');
    var denied = false;
    var attempts = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      switch (call.method) {
        case 'status':
          return {
            'state': denied ? 'QUOTA_EXHAUSTED' : 'AWAITING_LOGIN',
            'loginReady': !denied,
          };
        case 'deviceName':
          return 'Android';
        case 'enroll':
          attempts++;
          denied = false;
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
    await tester.pumpAndSettle();
    expect(find.text('Войти'), findsOneWidget);
    denied = true;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('Достигнут лимит устройств'), findsOneWidget);
    expect(find.text('Войти'), findsNothing);
    expect(attempts, 0);
    await tester.tap(find.text('Повторить регистрацию'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('Войти'), findsOneWidget);
  });

  for (final outcome in ['installer', 'error', 'permission']) {
    testWidgets('APK progress clears on $outcome', (tester) async {
      const channel = MethodChannel('net.endlessnet/client');
      final messenger = tester.binding.defaultBinaryMessenger;
      final install = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'status') return {'state': 'IDLE'};
        if (call.method == 'checkUpdate') {
          return {'current': '0.23.1', 'tag': 'v0.23.3'};
        }
        if (call.method == 'installUpdate') return install.future;
        return null;
      });
      Future<void> progress(int? percent) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall('apkProgress', percent)),
          null,
        );
        await tester.pump();
      }

      await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
      await tester.pumpAndSettle();
      final button = find.text('Скачать и установить v0.23.3');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pump();
      expect(find.text('Подготовка загрузки…'), findsOneWidget);
      final spinner = find.byType(CircularProgressIndicator);
      final bar = find.byType(LinearProgressIndicator);
      expect(spinner, findsOneWidget);
      if (outcome != 'permission') {
        await progress(42);
        expect(find.text('Загрузка APK · 42 %'), findsOneWidget);
        expect(tester.widget<LinearProgressIndicator>(bar).value, 0.42);
        await tester.pump(const Duration(seconds: 1));
        await progress(null);
        expect(find.text('Проверка APK…'), findsOneWidget);
        expect(spinner, findsOneWidget);
        expect(bar, findsNothing);
      }
      if (outcome == 'error') {
        install.completeError(PlatformException(code: 'update_failed'));
      } else {
        install.complete(outcome);
      }
      await tester.pumpAndSettle();
      expect(spinner, findsNothing);
      expect(bar, findsNothing);
      final message = switch (outcome) {
        'error' => 'Не удалось проверить или установить APK',
        'permission' => 'Разрешите установку',
        _ => 'Подтвердите установку',
      };
      expect(find.textContaining(message), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
  for (final failure in [
    'recover',
    'update_unavailable',
    'update_rate_limited',
    'update_tls',
    'update_failed',
  ]) {
    testWidgets('Android update check handles $failure', (tester) async {
      const channel = MethodChannel('net.endlessnet/client');
      var attempts = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'status') return {'state': 'IDLE'};
        if (call.method != 'checkUpdate') return null;
        attempts++;
        if (failure == 'recover' && attempts == 2) {
          return {'current': '0.23.3', 'tag': null};
        }
        throw PlatformException(
          code: failure == 'recover' ? 'update_unavailable' : failure,
        );
      });
      await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
      await tester.pump();
      expect(attempts, 1);
      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
      final (count, message) = switch (failure) {
        'recover' => (2, 'Установлена последняя версия'),
        'update_unavailable' => (3, 'Сервис обновлений недоступен'),
        'update_rate_limited' => (1, 'GitHub ограничил'),
        'update_tls' => (1, 'защищённое соединение'),
        _ => (1, 'проверить данные выпуска'),
      };
      expect(attempts, count);
      expect(find.textContaining(message), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }
  test('legacy Android label keeps distinct peers and real names intact', () {
    final peer = api.Peer(
      id: 'p',
      hostname: androidEnrollmentPlaceholder,
      overlayAddresses: ['100.96.0.2'],
    );
    expect(deviceName(peer), 'Android · 100.96.0.2');
    expect(peer.hostname, androidEnrollmentPlaceholder);
    peer.hostname = 'Pixel 9';
    expect(deviceName(peer), 'Pixel 9');
  });
  testWidgets(
    'Android pages a confirmed directory and drops it on loss of authority',
    (tester) async {
      const channel = MethodChannel('net.endlessnet/client');
      var confirmed = true;
      final metadata = api.SnapshotMetadata(instanceId: 'instance');
      const fresh = api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT;
      final device = api.Status(
        activeProfileId: 'profile',
        hostname: 'Телефон',
        metadata: metadata,
        agent: api.AgentStatus(snapshotState: fresh),
        peerTransports: [
          api.PeerTransportStatus(
            peerId: 'pc',
            selectedPath: api.PathKind.PATH_KIND_DIRECT,
            engine: 'wireguard',
            protocolVersion: '1',
          ),
        ],
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'status') {
          return {'registered': true, 'state': 'VPN_INTERFACE_READY'};
        }
        if (call.method == 'remoteSocket') {
          throw PlatformException(code: 'unavailable');
        }
        if (call.method != 'settingsRpc') return null;
        if (call.arguments['method'] == 'status') {
          return api.GetStatusResponse(
            status: confirmed ? device : api.Status(),
          ).writeToBuffer();
        }
        final req = api.ListPeersRequest.fromBuffer(
          call.arguments['data'] as Uint8List,
        );
        expect(req.profile.profileId, 'profile');
        final first = req.page.pageToken.isEmpty;
        return api.ListPeersResponse(
          snapshotState: fresh,
          page: api.PageResponse(
            metadata: metadata,
            nextPageToken: first ? 'next' : '',
          ),
          peers: [
            if (!first)
              api.Peer(
                id: 'pc',
                hostname: 'Ноутбук',
                overlayAddresses: ['100.96.0.5'],
              ),
            api.Peer(
              id: first ? 'pc' : 'server',
              hostname: first ? 'Ноутбук' : 'Сервер',
              overlayAddresses: [first ? '100.96.0.5' : '100.96.0.6'],
            ),
          ],
        ).writeToBuffer();
      });
      await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
      await tester.pumpAndSettle();
      expect(find.text('Телефон'), findsOneWidget);
      expect(find.textContaining('Direct'), findsOneWidget);
      await tester.ensureVisible(find.text('Показать ещё'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Показать ещё'));
      await tester.pumpAndSettle();
      expect(find.text('Сервер'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsNothing);
      expect(find.text('Ноутбук'), findsOneWidget);
      confirmed = false;
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Ноутбук'), findsNothing);
      expect(find.text('Сервер'), findsNothing);
      expect(find.text('Передача файлов'), findsOneWidget);
      expect(find.text('Общие папки'), findsOneWidget);
      expect(find.text('RDP'), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline), findsNWidgets(2));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Only install the displayed APK after explicit consent', (
    tester,
  ) async {
    const channel = MethodChannel('net.endlessnet/client');
    final installs = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'status') return {'state': 'IDLE'};
      if (call.method == 'checkUpdate') {
        return {'current': '0.21.4', 'tag': 'v0.22.0'};
      }
      if (call.method == 'installUpdate') {
        installs.add(call.arguments['tag'] as String);
        return 'permission';
      }
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
    await tester.pumpAndSettle();
    expect(installs, isEmpty);
    await tester.ensureVisible(find.text('Скачать и установить v0.22.0'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Скачать и установить v0.22.0'));
    await tester.pumpAndSettle();
    expect(installs, ['v0.22.0']);
    expect(find.textContaining('Разрешите установку'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Android uses the confirmed model or edited name', (
    tester,
  ) async {
    const channel = MethodChannel('net.endlessnet/client');
    final names = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'status') return {'state': 'IDLE'};
      if (call.method == 'deviceName') return 'Pixel 9';
      if (call.method == 'enroll') names.add(call.arguments['name'] as String);
      return null;
    });
    await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить устройство'));
    await tester.pumpAndSettle();
    expect(find.text('Pixel 9'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' ');
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(names, isEmpty);
    await tester.enterText(find.byType(TextFormField), '  Телефон  ');
    await tester.tap(find.text('Продолжить'));
    await tester.pumpAndSettle();
    expect(names, ['Телефон']);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Offline phone shows the network controls in both brand themes', (
    tester,
  ) async {
    const channel = MethodChannel('net.endlessnet/client');
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call.method);
      if (call.method == 'status') return {'state': 'IDLE', 'registered': true};
      return null;
    });
    for (final theme in [BrandTheme.light(), BrandTheme.dark()]) {
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const AndroidClient()),
      );
      await tester.pumpAndSettle();
      expect(find.byType(BrandMark), findsOneWidget);
      for (final label in [
        'Устройства',
        'RDP',
        'Передача файлов',
        'Общие папки',
        'Управляемые настройки',
        'Подключиться',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.textContaining('Direct или Relay'), findsOneWidget);
      await tester.tap(find.text('RDP'));
      await tester.pumpAndSettle();
      expect(find.textContaining('выбрать компьютер'), findsOneWidget);
      await tester.tap(find.text('Устройства'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(calls.toSet(), {'status', 'checkUpdate'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Android connection labels follow the native interface state', (
    tester,
  ) async {
    const channel = MethodChannel('net.endlessnet/client');
    var state = 'IDLE';
    final actions = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'status') {
        return {'state': state, 'registered': true};
      }
      if (call.method == 'settingsRpc' || call.method == 'checkUpdate') {
        return null;
      }
      actions.add(call.method);
      state = call.method == 'connect' ? 'VPN_CONNECTING' : 'IDLE';
      return null;
    });

    await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Подключиться'));
    await tester.pumpAndSettle();
    expect(find.text('Подключение…'), findsOneWidget);
    expect(find.text('Отключиться'), findsOneWidget);

    state = 'VPN_INTERFACE_READY';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Сетевой интерфейс активен'), findsOneWidget);
    await tester.tap(find.text('Отключиться'));
    await tester.pumpAndSettle();
    expect(find.text('Подключиться'), findsOneWidget);
    expect(actions, ['connect', 'disconnect']);
    await tester.pumpWidget(const SizedBox());
  });
}
