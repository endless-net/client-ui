import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/client/call_failure.dart';
import 'package:endlessnet_client_ui/client/dashboard_client.dart';
import 'package:endlessnet_client_ui/client/connectivity_client.dart';

import 'package:endlessnet_client_ui/connectivity/direct_search_label.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';
import 'package:endlessnet_client_ui/dashboard/board.dart';
import 'package:endlessnet_client_ui/dashboard/home.dart';
import 'package:endlessnet_client_ui/dashboard/peer_list.dart';
import 'package:endlessnet_client_ui/dashboard/overlay_ping.dart';
import 'package:endlessnet_client_ui/dashboard/server_board.dart';
import 'package:endlessnet_client_ui/dashboard/telemetry.dart';
import 'package:endlessnet_ui/endlessnet_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grpc/grpc.dart' as grpc;

class _MemoryStore extends BoardStore {
  _MemoryStore() : super(null);
  BoardDocument saved = BoardDocument.initial();
  bool fail = false;

  @override
  Future<BoardDocument> load() async => saved;

  @override
  Future<void> save(BoardDocument document) async {
    if (fail) throw const FileSystemException('write denied');
    saved = document;
  }
}

class _SharedBoards implements DashboardClient {
  final boards = <String, api.DashboardBoard>{
    'personal': api.DashboardBoard(
      accountId: 'personal',
      canEdit: true,
      layout: api.DashboardLayout(
        image: api.DashboardImage.DASHBOARD_IMAGE_RIBBON,
        widgets: [
          _tile(
            api.DashboardWidgetKind.DASHBOARD_WIDGET_KIND_HARDWARE,
            api.DashboardWidgetSize.DASHBOARD_WIDGET_SIZE_LARGE,
          ),
          _tile(
            api.DashboardWidgetKind.DASHBOARD_WIDGET_KIND_NETWORK,
            api.DashboardWidgetSize.DASHBOARD_WIDGET_SIZE_WIDE,
          ),
          _tile(
            api.DashboardWidgetKind.DASHBOARD_WIDGET_KIND_DISK,
            api.DashboardWidgetSize.DASHBOARD_WIDGET_SIZE_SQUARE,
          ),
        ],
      ),
    ),
    'work': api.DashboardBoard(
      accountId: 'work',
      layout: api.DashboardLayout(
        image: api.DashboardImage.DASHBOARD_IMAGE_GLASS,
      ),
    ),
  };
  Completer<api.DashboardBoard>? workReply;
  int writeCalls = 0;
  bool revoked = false;

  static api.DashboardWidget _tile(
    api.DashboardWidgetKind kind,
    api.DashboardWidgetSize size,
  ) => api.DashboardWidget(kind: kind, size: size);

  @override
  Future<api.ListDashboardSpacesResponse> dashboardSpaces(
    api.ListDashboardSpacesRequest request,
    Duration timeout,
  ) async {
    expect(request.profile.profileId, 'profile');
    return api.ListDashboardSpacesResponse(
      primaryAccountId: 'personal',
      spaces: [
        api.DashboardSpace(accountId: 'work', displayName: 'Работа'),
        api.DashboardSpace(accountId: 'personal', displayName: 'Имя в Billing'),
      ],
    );
  }

  @override
  Future<api.DashboardBoard> dashboardBoard(
    api.GetDashboardBoardRequest request,
    Duration timeout,
  ) async {
    if (request.accountId == 'work' && workReply != null) {
      return workReply!.future;
    }
    if (revoked) {
      throw ClientCallFailure.fromGrpc(grpc.GrpcError.permissionDenied(), 1024);
    }
    return boards[request.accountId]!.deepCopy();
  }

  @override
  Future<api.DashboardBoard> replaceDashboardBoard(
    api.ReplaceDashboardBoardRequest request,
    Duration timeout,
  ) async {
    writeCalls++;
    expect(request.accountId, 'personal');
    expect(request.hasExpectedRevision(), isTrue);
    final current = boards[request.accountId]!;
    if (request.expectedRevision != current.revision) {
      throw ClientCallFailure.fromGrpc(grpc.GrpcError.aborted(), 1024);
    }
    current.revision++;
    current.layout = request.layout.deepCopy();
    return current.deepCopy();
  }

  ServerBoardController controller() => ServerBoardController(
    this,
    api.ProfileRef(profileId: 'profile'),
    const Duration(seconds: 2),
  );
}

class _NetworkPeers implements PeerClient, SettingsClient {
  Completer<api.ListPeersResponse>? delayed;
  final calls = <String>[];
  final metadata = api.SnapshotMetadata(instanceId: 'client-instance');
  final extraPeers = <api.Peer>[];
  var mapRevision = api.Status().mapRevision + 8;
  bool? lazy = false;
  Completer<api.ListManagedSettingsResponse>? pendingSettings;

  @override
  Future<api.ListManagedSettingsResponse> listSettings(
    api.ListManagedSettingsRequest request,
    Duration timeout,
  ) async {
    expect(request.profile.profileId, 'active-profile');
    expect(request.refresh, isFalse);
    final pending = pendingSettings;
    if (pending != null) {
      pendingSettings = null;
      return pending.future;
    }
    return api.ListManagedSettingsResponse(
      metadata: metadata,
      settings: [
        if (lazy != null)
          api.ManagedSetting(
            key: api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS,
            booleanValue: lazy,
          ),
      ],
    );
  }

  @override
  Future<void> setPreferences(
    api.SetPreferencesRequest request,
    Duration timeout,
  ) => throw UnsupportedError('read only');

  @override
  Future<void> resetPreferences(
    api.ResetPreferencesRequest request,
    Duration timeout,
  ) => throw UnsupportedError('read only');

  @override
  Future<api.ListPeersResponse> listPeers(
    api.ListPeersRequest request,
    Duration timeout,
  ) async {
    expect(request.profile.profileId, 'active-profile');
    final token = request.page.pageToken;
    calls.add(token);
    final pending = delayed;
    if (pending != null) {
      delayed = null;
      return pending.future;
    }
    return api.ListPeersResponse(
      snapshotState: api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT,
      mapRevision: mapRevision,
      peers: [
        if (token.isEmpty) ...extraPeers,
        if (token.isEmpty)
          api.Peer(
            id: 'one',
            hostname: 'Ноутбук',
            selectedPath: api.PathKind.PATH_KIND_DIRECT,
            selectedEndpoint: '198.51.100.21:1536',
            overlayAddresses: ['100.64.0.8'],
            candidates: [
              api.PathCandidate(
                kind: api.PathKind.PATH_KIND_DIRECT,
                endpoint: '192.0.2.21:62720',
              ),
              api.PathCandidate(
                kind: api.PathKind.PATH_KIND_DIRECT,
                endpoint: '198.51.100.21:1536',
              )..ensureRtt().nanos = 42000000,
            ],
          )
        else ...[
          api.Peer(id: 'two', hostname: 'Станция'),
          api.Peer(
            id: 'three',
            selectedPath: api.PathKind.PATH_KIND_RELAY,
            candidates: [
              api.PathCandidate(kind: api.PathKind.PATH_KIND_RELAY)
                ..ensureRtt().nanos = 17000000,
            ],
          ),
        ],
      ],
      page: api.PageResponse(
        metadata: metadata,
        nextPageToken: token.isEmpty ? 'second-page' : '',
      ),
    );
  }
}

void main() {
  testWidgets(
    'peer presence survives background refresh and expires on a changed map',
    (tester) async {
      final client = _NetworkPeers()..lazy = true;
      client.extraPeers.addAll([
        api.Peer(
          id: 'offline',
          hostname: 'Выключен',
          selectionReasonKey: 'client.transport.no_endpoint',
        ),
        api.Peer(id: 'searching', hostname: 'Ищет путь'),
      ]);
      var tick = 0;
      Future<void> render() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NetworkPeerList(
                table: true,
                client: client,
                timeout: const Duration(seconds: 2),
                status: api.Status(
                  activeProfileId: 'active-profile',
                  metadata: api.SnapshotMetadata(
                    instanceId: client.metadata.instanceId,
                    generatedAt: Timestamp.fromDateTime(
                      DateTime.utc(2026, 12, 7, 0, 0, ++tick),
                    ),
                  ),
                  agent: api.AgentStatus(mapRevision: client.mapRevision),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      await render();
      expect(find.text('Офлайн'), findsOneWidget);
      expect(find.text('Онлайн'), findsNWidgets(2));
      final late = Completer<api.ListPeersResponse>();
      client.delayed = late;
      await render();
      expect(find.text('Онлайн'), findsNWidgets(2));
      expect(find.text('Офлайн'), findsOneWidget);
      expect(find.text('Неизвестно'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Проверить'))
            .onPressed,
        isNotNull,
      );
      client.extraPeers.first.selectionReasonKey = '';
      late.complete(
        await client.listPeers(
          api.ListPeersRequest(
            profile: api.ProfileRef(profileId: 'active-profile'),
          ),
          const Duration(seconds: 2),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Офлайн'), findsNothing);
      expect(find.text('Онлайн'), findsNWidgets(3));

      final changedMap = Completer<api.ListPeersResponse>();
      client.delayed = changedMap;
      client.mapRevision++;
      await render();
      expect(find.text('Онлайн'), findsNothing);
      expect(find.text('Неизвестно'), findsNWidgets(3));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Проверить'))
            .onPressed,
        isNull,
      );
      changedMap.complete(
        await client.listPeers(
          api.ListPeersRequest(
            profile: api.ProfileRef(profileId: 'active-profile'),
          ),
          const Duration(seconds: 2),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Онлайн'), findsNWidgets(3));
    },
  );
  test(
    'ICMP exit codes distinguish no reply from execution errors on each OS',
    () {
      for (final windows in [false, true]) {
        expect(parseOverlayPing('', windows: windows, exitCode: 1), isNull);
        expect(
          () => parseOverlayPing('', windows: windows, exitCode: 2),
          throwsA(isA<ProcessException>()),
        );
      }
      expect(
        parseOverlayPing('', windows: false, macos: true, exitCode: 2),
        isNull,
      );
      expect(
        () => parseOverlayPing('', windows: false, macos: true, exitCode: 1),
        throwsA(isA<ProcessException>()),
      );
    },
  );
  testWidgets('service loss and RTT switch together without using UI ICMP', (
    tester,
  ) async {
    final client = _NetworkPeers()..lazy = true;
    var tick = 0;
    var icmpCalls = 0;
    api.PathCandidate sample(
      api.PathKind kind,
      int rtt,
      int completed,
      int lost,
    ) => api.PathCandidate(
      kind: kind,
      endpoint: kind == api.PathKind.PATH_KIND_DIRECT
          ? '203.0.113.77:41530'
          : '',
      probeStatistics: api.PathProbeStatistics(
        completed: api.Status().mapRevision + completed,
        timedOut: api.Status().mapRevision + lost,
      ),
    )..ensureRtt().nanos = rtt * 1000000;
    Future<void> render(api.PathCandidate candidate) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NetworkPeerList(
              table: true,
              client: client,
              timeout: const Duration(seconds: 2),
              status: api.Status(
                activeProfileId: 'active-profile',
                metadata: api.SnapshotMetadata(
                  instanceId: client.metadata.instanceId,
                  generatedAt: Timestamp.fromDateTime(
                    DateTime.utc(2026, 12, 7, 0, 0, ++tick),
                  ),
                ),
                agent: api.AgentStatus(mapRevision: client.mapRevision),
                peerTransports: [
                  api.PeerTransportStatus(
                    peerId: 'one',
                    selectedPath: candidate.kind,
                    selectedCandidate: candidate,
                    engine: 'wireguard',
                    protocolVersion: '1',
                  ),
                ],
              ),
              probePing: (_) async {
                icmpCalls++;
                return null;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render(sample(api.PathKind.PATH_KIND_RELAY, 83, 10, 1));
    expect(find.text('83 мс'), findsOneWidget);
    expect(find.text('10.0% (1/10)'), findsOneWidget);
    expect(icmpCalls, 0);
    final pingButton = find.byTooltip('Измерить пинг — Ноутбук');
    await tester.ensureVisible(pingButton);
    await tester.tap(pingButton);
    await tester.pumpAndSettle();
    expect(icmpCalls, 1);
    expect(find.text('10.0% (1/10)'), findsOneWidget);
    await render(sample(api.PathKind.PATH_KIND_DIRECT, 7, 1, 0));
    expect(find.text('7 мс'), findsOneWidget);
    expect(find.text('0.0% (0/1)'), findsOneWidget);
    expect(find.text('К 203.0.113.77:41530'), findsOneWidget);
    expect(find.text('83 мс'), findsNothing);
    expect(find.text('100.0% (1/1)'), findsNothing);
    final pending = sample(api.PathKind.PATH_KIND_DIRECT, 7, 0, 0)
      ..clearProbeStatistics();
    await render(pending);
    expect(find.text('Нет замеров'), findsOneWidget);
    await render(sample(api.PathKind.PATH_KIND_DIRECT, 7, 1, 2));
    expect(find.text('Нет замеров'), findsOneWidget);
  });

  testWidgets(
    'peer table shows observed tunnel protocol only on a selected path',
    (tester) async {
      final client = _NetworkPeers()..lazy = true;
      var tick = 0;
      Future<void> render(
        String engine,
        String version,
        api.PathKind path,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: NetworkPeerList(
                table: true,
                client: client,
                timeout: const Duration(seconds: 2),
                status: api.Status(
                  activeProfileId: 'active-profile',
                  metadata: api.SnapshotMetadata(
                    instanceId: client.metadata.instanceId,
                    generatedAt: Timestamp.fromDateTime(
                      DateTime.utc(2026, 12, 7, 0, 0, ++tick),
                    ),
                  ),
                  agent: api.AgentStatus(
                    mapRevision: api.Status().mapRevision + 8,
                  ),
                  peerTransports: [
                    api.PeerTransportStatus(
                      peerId: 'one',
                      selectedPath: path,
                      engine: engine,
                      protocolVersion: version,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await render('wireguard', '1', api.PathKind.PATH_KIND_DIRECT);
      expect(find.text('WireGuard 1'), findsOneWidget);
      await render('amneziawg', '3.1', api.PathKind.PATH_KIND_DIRECT);
      expect(find.text('AmneziaWG 3.1'), findsOneWidget);
      expect(find.text('WireGuard 1'), findsNothing);
      await render('amneziawg', '3.1', api.PathKind.PATH_KIND_UNSPECIFIED);
      expect(find.text('AmneziaWG 3.1'), findsNothing);
      await render('wireguard', '', api.PathKind.PATH_KIND_DIRECT);
      expect(find.text('WireGuard'), findsNothing);
    },
  );

  testWidgets('lazy peer table only pings the selected device on request', (
    tester,
  ) async {
    final client = _NetworkPeers()..lazy = true;
    client.extraPeers.add(
      api.Peer(
        id: 'extra',
        hostname: 'Сервер',
        selectionReasonKey: 'client.transport.no_endpoint',
        overlayAddresses: ['100.64.0.9'],
      ),
    );
    final probes = <String>[];
    Completer<String?>? slowPing;
    var tick = 0;
    Future<void> refresh({bool previous = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NetworkPeerList(
              table: true,
              client: client,
              timeout: const Duration(seconds: 2),
              status: api.Status(
                activeProfileId: 'active-profile',
                connectionPhase: api.ConnectionPhase.CONNECTION_PHASE_CONNECTED,
                metadata: api.SnapshotMetadata(
                  instanceId: client.metadata.instanceId,
                  generatedAt: Timestamp.fromDateTime(
                    DateTime.utc(2026, 12, 3, 0, 0, ++tick),
                  ),
                ),
                agent: api.AgentStatus(
                  snapshotState: previous
                      ? api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_PREVIOUS
                      : api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT,
                  mapRevision: api.Status().mapRevision + 8,
                ),
              ),
              probePing: (address) async {
                probes.add(address);
                if (slowPing != null) return slowPing.future;
                return address == '100.64.0.9' ? null : '9 мс';
              },
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await refresh();
    await refresh();
    expect(probes, isEmpty);
    expect(find.text('Нет актуального эндпоинта'), findsOneWidget);
    final button = find.byTooltip('Измерить пинг — Сервер');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(probes, ['100.64.0.9']);
    expect(find.text('9 мс'), findsNothing);
    expect(button, findsOneWidget);
    // A reply from an older eager snapshot must not restart automatic pings.
    final late = Completer<api.ListManagedSettingsResponse>();
    client.pendingSettings = late;
    await refresh();
    client.lazy = null;
    await refresh();
    late.complete(
      api.ListManagedSettingsResponse(
        metadata: client.metadata,
        settings: [
          api.ManagedSetting(
            key: api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS,
            booleanValue: false,
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(probes, ['100.64.0.9']);
    client.lazy = false;
    await refresh();
    await tester.pumpAndSettle();
    expect(probes.skip(1), unorderedEquals(['100.64.0.8', '100.64.0.9']));
    slowPing = Completer<String?>();
    await refresh();
    expect(probes, hasLength(4));
    client.lazy = true;
    await refresh();
    final early = client.delayed = Completer<api.ListPeersResponse>();
    await refresh();
    early.complete(
      api.ListPeersResponse(
        snapshotState: api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_PREVIOUS,
        mapRevision: client.mapRevision,
        targetMapRevision: client.mapRevision + 1,
        page: api.PageResponse(metadata: client.metadata),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Сервер'), findsOneWidget);
    expect(find.text('Нет актуального эндпоинта'), findsNothing);
    expect(find.text('9 мс'), findsNothing);
    expect(find.text('Список устройств обновляется…'), findsOneWidget);
    await refresh(previous: true);
    final obsolete = client.delayed = Completer<api.ListPeersResponse>();
    await refresh();
    await refresh(previous: true);
    await refresh();
    obsolete.completeError(StateError('obsolete request'));
    slowPing.complete('12 мс');
    await tester.pumpAndSettle();
    expect(find.text('12 мс'), findsNothing);
    expect(find.text('Онлайн'), findsOneWidget);
    expect(find.text('Офлайн'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(probes, hasLength(4));
  });

  testWidgets('a late peer page cannot restore an older attempt', (
    tester,
  ) async {
    final client = _NetworkPeers();
    final now = clock.now();
    final current = api.PeerTransportStatus(
      peerId: 'one',
      selectedPath: api.PathKind.PATH_KIND_RELAY,
      searchState: api.TransportSearchState.TRANSPORT_SEARCH_STATE_SEARCHING,
      directAttempt: api.DirectAttemptObservation(
        attemptId: 'old',
        receivedProbePort: 64012,
        expiresAt: Timestamp.fromDateTime(now.add(const Duration(seconds: 15))),
      ),
    );
    Future<void> render(int revision, api.PeerTransportStatus? peer) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NetworkPeerList(
              table: true,
              client: client,
              probePing: (_) async => null,
              timeout: const Duration(seconds: 1),
              status: api.Status(
                metadata: api.SnapshotMetadata(
                  instanceId: 'client-instance',
                  generatedAt: Timestamp.fromDateTime(
                    now.add(Duration(milliseconds: revision)),
                  ),
                ),
                activeProfileId: 'active-profile',
                agent: api.AgentStatus(
                  mapRevision: api.Status().mapRevision + 8,
                ),
                peerTransports: [?peer],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await render(1, current);
    await tester.tap(find.byTooltip('Раскрыть диагностику Direct — Ноутбук'));
    await tester.pump();
    expect(find.textContaining('64012'), findsOneWidget);
    final late = Completer<api.ListPeersResponse>();
    client.delayed = late;
    await render(2, current);
    await render(3, null);
    expect(find.textContaining('64012'), findsNothing);
    late.complete(
      api.ListPeersResponse(
        snapshotState: api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT,
        mapRevision: api.Status().mapRevision + 8,
        peers: [
          api.Peer(id: 'one', hostname: 'Старая строка', transport: current),
        ],
        page: api.PageResponse(metadata: client.metadata),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Старая строка'), findsNothing);
    expect(find.textContaining('64012'), findsNothing);
    expect(
      find.byTooltip('Свернуть диагностику Direct — Ноутбук'),
      findsOneWidget,
    );
    expect(client.calls, ['', '', '']);
  });

  testWidgets('expanded peer uses only the current Direct attempt and route', (
    tester,
  ) async {
    final client = _NetworkPeers();
    final now = clock.now();
    api.DirectAttemptObservation trial(String id, int port, int seconds) =>
        api.DirectAttemptObservation(
          attemptId: id,
          receivedProbePort: port,
          expiresAt: Timestamp.fromDateTime(
            now.add(Duration(seconds: seconds)),
          ),
        );
    final first = api.PeerTransportStatus(
      peerId: 'one',
      selectedPath: api.PathKind.PATH_KIND_RELAY,
      searchState: api.TransportSearchState.TRANSPORT_SEARCH_STATE_SEARCHING,
      directAttempt: trial('first', 64012, 15)
        ..confirmedReplyPort = 64012
        ..encryptedExchange =
            api.DirectExchangeState.DIRECT_EXCHANGE_STATE_AWAITING_REPLY,
    );
    final second = api.PeerTransportStatus(
      peerId: 'two',
      selectedPath: api.PathKind.PATH_KIND_DIRECT,
      searchState: api.TransportSearchState.TRANSPORT_SEARCH_STATE_SEARCHING,
      directAttempt: trial('second', 51000, 10),
    );
    Future<void> render(List<api.PeerTransportStatus> transports) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NetworkPeerList(
              table: true,
              client: client,
              probePing: (_) async => '31 мс',
              timeout: const Duration(seconds: 1),
              status: api.Status(
                metadata: client.metadata,
                activeProfileId: 'active-profile',
                agent: api.AgentStatus(
                  mapRevision: api.Status().mapRevision + 8,
                ),
                peerTransports: transports,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    await render([first, second]);
    expect(find.textContaining('64012'), findsNothing);
    await tester.tap(find.byTooltip('Раскрыть диагностику Direct — Ноутбук'));
    await tester.pump();
    expect(
      find.textContaining('Получена UDP-проба с порта 64012'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Подтверждён встречный ответ с порта 64012'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Ожидается подтверждение шифрованного обмена'),
      findsOneWidget,
    );
    expect(find.text('Relay'), findsOneWidget);
    expect(find.text('К 198.51.100.21:1536'), findsNothing);
    expect(find.text('31 мс'), findsOneWidget);
    expect(find.text('42 мс'), findsNothing);
    await tester.tap(find.text('Показать ещё'));
    await tester.pumpAndSettle();
    expect(find.textContaining('51000'), findsNothing);
    await tester.tap(find.byTooltip('Раскрыть диагностику Direct — Станция'));
    await tester.pump();
    expect(find.textContaining('51000'), findsOneWidget);
    final next = api.PeerTransportStatus.fromBuffer(first.writeToBuffer())
      ..directAttempt = trial('replacement', 62000, 2)
      ..selectedCandidate = (api.PathCandidate(
        kind: api.PathKind.PATH_KIND_DIRECT,
      )..ensureRtt().nanos = 42000000)
      ..selectedPath = api.PathKind.PATH_KIND_DIRECT;
    await render([next, second]);
    expect(find.textContaining('64012'), findsNothing);
    expect(find.textContaining('62000'), findsOneWidget);
    expect(find.textContaining('встречный ответ'), findsNothing);
    expect(find.textContaining('шифрованного обмена'), findsNothing);
    expect(find.text('42 мс'), findsOneWidget);
    expect(find.text('К 198.51.100.21:1536'), findsNothing);
    expect(find.text('К 192.0.2.21:62720'), findsNothing);
    final confirmed = api.PeerTransportStatus.fromBuffer(next.writeToBuffer());
    confirmed.directAttempt.encryptedExchange =
        api.DirectExchangeState.DIRECT_EXCHANGE_STATE_CONFIRMED;
    await render([confirmed, second]);
    expect(
      find.textContaining('Шифрованный обмен подтверждён'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('62000'), findsNothing);
    expect(find.textContaining('Шифрованный обмен подтверждён'), findsNothing);
    expect(find.textContaining('51000'), findsOneWidget);
    await render([confirmed]);
    expect(find.textContaining('51000'), findsNothing);
    await tester.tap(find.byTooltip('Свернуть диагностику Direct — Станция'));
    await tester.pump();
    expect(
      find.text('Нет актуальных результатов проверки Direct'),
      findsOneWidget,
    );
  });

  testWidgets('Direct countdown follows each peer deadline independently', (
    tester,
  ) async {
    final now = clock.now();
    api.PeerTransportStatus waiting(int seconds) => api.PeerTransportStatus(
      searchState: api.TransportSearchState.TRANSPORT_SEARCH_STATE_BACKOFF,
      nextSearchAt: Timestamp.fromDateTime(now.add(Duration(seconds: seconds))),
    );
    final first = waiting(300);
    final second = waiting(1);
    Future<void> render() => tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [directSearchLabel(first)!, directSearchLabel(second)!],
        ),
      ),
    );
    await render();
    expect(find.text('Повтор Direct через 5:00'), findsOneWidget);
    expect(find.text('Повтор Direct через 0:01'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Повтор Direct через 4:59'), findsOneWidget);
    expect(find.text('Ожидаем начала попытки Direct'), findsOneWidget);
    first.searchState =
        api.TransportSearchState.TRANSPORT_SEARCH_STATE_SEARCHING;
    await render();
    expect(find.text('Поиск Direct выполняется'), findsOneWidget);
    expect(find.textContaining('Повтор Direct через'), findsNothing);
  });

  test(
    'ICMP replies distinguish RTT from unreachable and timeout messages',
    () {
      expect(
        parseOverlayPing(
          'Ответ от 100.64.0.8: число байт=32 время<1мс TTL=127',
          windows: true,
        ),
        '<1 мс',
      );
      expect(
        parseOverlayPing(
          'Reply from 100.64.0.8: bytes=32 time=12ms TTL=128',
          windows: true,
        ),
        '12 мс',
      );
      expect(
        parseOverlayPing(
          'Reply from 100.64.0.1: Destination host unreachable.',
          windows: true,
        ),
        isNull,
      );
      expect(
        parseOverlayPing(
          '64 bytes from 100.64.0.8: icmp_seq=1 ttl=64 time=18.7 ms',
          windows: false,
        ),
        '19 мс',
      );
      expect(
        parseOverlayPing('Request timeout for icmp_seq 0', windows: false),
        isNull,
      );
    },
  );
  testWidgets('empty peer list does not imply an access restriction', (
    tester,
  ) async {
    final client = _NetworkPeers();
    final pending = client.delayed = Completer<api.ListPeersResponse>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NetworkPeerList(
            table: true,
            client: client,
            timeout: const Duration(seconds: 1),
            status: api.Status(
              activeProfileId: 'active-profile',
              metadata: client.metadata,
              agent: api.AgentStatus(mapRevision: client.mapRevision),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Список устройств пуст.'), findsNothing);
    pending.complete(
      api.ListPeersResponse(
        snapshotState: api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT,
        mapRevision: client.mapRevision,
        page: api.PageResponse(metadata: client.metadata),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Список устройств пуст.'), findsOneWidget);
    expect(find.textContaining('недоступны'), findsNothing);
    expect(find.text('Повторить'), findsNothing);
  });

  testWidgets('device cards show presence beside the matching name', (
    tester,
  ) async {
    final client = _NetworkPeers();
    client.extraPeers.add(
      api.Peer(
        id: 'offline',
        hostname: 'Станция',
        selectionReasonKey: 'client.transport.no_endpoint',
      ),
    );
    Future<void> render({required bool fresh}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NetworkPeerList(
              client: client,
              fresh: fresh,
              timeout: const Duration(seconds: 1),
              status: api.Status(
                activeProfileId: 'active-profile',
                metadata: client.metadata,
                agent: api.AgentStatus(mapRevision: client.mapRevision),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await render(fresh: true);
    for (final (name, label) in [
      ('Ноутбук', 'Онлайн'),
      ('Станция', 'Офлайн'),
    ]) {
      expect(
        find.descendant(
          of: find.widgetWithText(ListTile, name),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
    await render(fresh: false);
    expect(find.text('Неизвестно'), findsNWidgets(2));
    expect(find.text('Онлайн'), findsNothing);
    expect(find.text('Офлайн'), findsNothing);
  });

  for (final table in [false, true]) {
    testWidgets('devices load names, addresses and pages (table=$table)', (
      tester,
    ) async {
      final client = _NetworkPeers();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NetworkPeerList(
              table: table,
              probePing: (address) async {
                expect(table, isTrue);
                expect(address, '100.64.0.8');
                return '31 мс';
              },
              client: client,
              timeout: const Duration(seconds: 1),
              status: api.Status(
                metadata: client.metadata,
                peerTransports: [
                  api.PeerTransportStatus(
                    peerId: 'one',
                    selectedPath: api.PathKind.PATH_KIND_DIRECT,
                    selectedCandidate: api.PathCandidate(
                      kind: api.PathKind.PATH_KIND_DIRECT,
                      endpoint: '198.51.100.21:1536',
                    )..ensureRtt().nanos = 42000000,
                    searchState:
                        api.TransportSearchState.TRANSPORT_SEARCH_STATE_IDLE,
                  ),
                  api.PeerTransportStatus(
                    peerId: 'three',
                    selectedPath: api.PathKind.PATH_KIND_RELAY,
                    selectedCandidate: api.PathCandidate(
                      kind: api.PathKind.PATH_KIND_RELAY,
                    )..ensureRtt().nanos = 17000000,
                    searchState: api
                        .TransportSearchState
                        .TRANSPORT_SEARCH_STATE_SEARCHING,
                  ),
                ],
                activeProfileId: 'active-profile',
                agent: api.AgentStatus(
                  mapRevision: api.Status().mapRevision + 8,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ноутбук'), findsOneWidget);
      expect(find.text('100.64.0.8'), findsOneWidget);
      expect(find.text('31 мс'), table ? findsOneWidget : findsNothing);
      expect(find.text('42 мс'), table ? findsOneWidget : findsNothing);
      expect(find.text('Direct'), table ? findsOneWidget : findsNothing);
      expect(
        find.text('К 198.51.100.21:1536'),
        table ? findsOneWidget : findsNothing,
      );
      expect(find.textContaining('Поиск Direct'), findsNothing);
      expect(
        find.text('192.0.2.21:62720\n198.51.100.21:1536'),
        table ? findsOneWidget : findsNothing,
      );
      expect(find.text('Станция'), findsNothing);
      await tester.tap(find.text('Показать ещё'));
      await tester.pumpAndSettle();
      expect(find.text('Ноутбук'), findsOneWidget);
      expect(find.text('Станция'), findsOneWidget);
      expect(
        find.text('Не подтверждён'),
        table ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Поиск Direct выполняется'),
        table ? findsOneWidget : findsNothing,
      );
      expect(find.text('17 мс'), table ? findsOneWidget : findsNothing);
      expect(client.calls, ['', 'second-page']);
    });
  }

  test(
    'shared board re-reads on a conflict and ignores an older space reply',
    () async {
      final remote = _SharedBoards();
      final board = remote.controller();
      addTearDown(board.dispose);
      await board.load();
      expect(board.document.active.name, 'Личное');
      expect(board.canChange, isTrue);
      final personal = board.document.selected;
      final work = board.document.spaces
          .firstWhere((s) => s.name == 'Работа')
          .id;
      remote.workReply = Completer();
      final pending = board.select(work);
      expect(board.canChange, isFalse);
      await board.select(personal);
      remote.workReply!.complete(remote.boards['work']!);
      expect(await pending, isFalse);
      expect(board.document.selected, personal);
      expect(board.document.active.tiles, hasLength(3));

      final concurrent = remote.boards['personal']!;
      concurrent.revision++;
      concurrent.layout.widgets.removeLast();
      expect(
        await board.change((doc) => doc.remove(TileKind.hardware)),
        isFalse,
      );
      expect(remote.writeCalls, 1);
      expect(board.writeProblem, contains('уже изменили'));
      expect(board.document.active.tiles, hasLength(2));
      expect(
        await board.change((doc) => doc.remove(TileKind.hardware)),
        isTrue,
      );
      expect(remote.writeCalls, 2);
      expect(board.document.active.tiles.single.kind, TileKind.network);

      remote.revoked = true;
      await board.load();
      expect(board.document.active.tiles, isEmpty);
      expect(board.canChange, isFalse);
    },
  );

  testWidgets('reader sees shared space with no edit action', (tester) async {
    tester.view
      ..physicalSize = const Size(1260, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final remote = _SharedBoards();
    final board = remote.controller();
    addTearDown(board.dispose);
    await board.load();
    await tester.pumpWidget(
      MaterialApp(
        theme: BrandTheme.dark(),
        home: DashboardHome(
          host: 'ATLAS-PC',
          account: const SizedBox(),
          tunnelDetails: const SizedBox(),
          settings: const SizedBox(),
          serverBoard: board,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('ATLAS-PC'), findsOneWidget);
    expect(find.text('Настроить доску'), findsOneWidget);
    final spaceNameTop = tester.getTopLeft(find.text('Личное')).dy;
    await tester.tap(find.byTooltip('Работа'));
    await tester.pumpAndSettle();
    expect(find.text('Только просмотр'), findsOneWidget);
    expect(find.text('Настроить доску'), findsNothing);
    expect(tester.getTopLeft(find.text('Работа')).dy, spaceNameTop);

    await tester.tap(find.widgetWithText(ListTile, 'Каталог виджетов'));
    await tester.pumpAndSettle();
    expect(
      find.text('Общие виджеты меняет владелец. Личные виджеты доступны на этом ПК.'),
      findsOneWidget,
    );
    final add = find.widgetWithText(
      OutlinedButton,
      'Добавить в это пространство',
    );
    expect(tester.widget<OutlinedButton>(add.first).onPressed, isNull);
    expect(remote.writeCalls, 0);

    await tester.tap(find.byTooltip('Личное'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Каталог виджетов'));
    await tester.pumpAndSettle();
    final tunnel = find.byKey(const ValueKey(TileKind.tunnel));
    final addTunnel = find.descendant(of: tunnel, matching: add);
    expect(tester.widget<OutlinedButton>(addTunnel).onPressed, isNotNull);
    await tester.ensureVisible(addTunnel);
    await tester.tap(addTunnel);
    await tester.pumpAndSettle();
    expect(remote.writeCalls, 1);
    expect(board.document.active.tiles.last.kind, TileKind.tunnel);
    board.sessionLost();
    await tester.pumpAndSettle();
    expect(
      find.text('Войдите в учётную запись, чтобы открыть пространства.'),
      findsOneWidget,
    );
    expect(tester.getTopLeft(find.text('Личное')).dy, spaceNameTop);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('stores tile order and sizes independently for every space', () async {
    final directory = await Directory.systemTemp.createTemp(
      'endlessnet-board-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = BoardStore(
      File.fromUri(directory.uri.resolve('dashboard.json')),
    );
    final initial = await store.load();
    expect(initial.active.name, 'Личное');
    expect(initial.active.tiles.map((tile) => tile.size), [
      TileSize.large,
      TileSize.wide,
      TileSize.square,
      TileSize.square,
    ]);
    final personal = initial
        .resize(TileKind.hardware, TileSize.square)
        .move(TileKind.hardware, TileKind.disk)
        .remove(TileKind.peripherals);
    await store.save(personal);
    final second = personal
        .create('  Дом  ', SpaceImage.cabin)
        .add(TileKind.network, TileSize.large);
    await store.save(second);
    final restored = await store.load();
    expect(restored.active.name, 'Дом');
    expect(restored.active.tiles.single.size, TileSize.large);
    expect(restored.select(0).active.tiles.map((tile) => tile.kind), [
      TileKind.network,
      TileKind.disk,
      TileKind.hardware,
    ]);
    expect(restored.select(0).active.tiles.last.size, TileSize.square);
    expect(restored.add(TileKind.network), same(restored));
    expect(restored.resize(TileKind.disk, TileSize.large), same(restored));
  });

  test(
    'reports read errors and keeps the last confirmed write on failures',
    () async {
      final inaccessible = BoardController(const BoardStore(null));
      addTearDown(inaccessible.dispose);
      await inaccessible.load();
      expect(inaccessible.readFailed, isTrue);
      expect(inaccessible.canChange, isFalse);
      final store = _MemoryStore();
      final controller = BoardController(store);
      addTearDown(controller.dispose);
      await controller.load();
      store.fail = true;
      expect(
        await controller.change((doc) => doc.remove(TileKind.hardware)),
        isFalse,
      );
      expect(controller.writeFailed, isTrue);
      expect(controller.document.active.tiles.length, 4);
      store.fail = false;
      expect(
        await controller.change((doc) => doc.remove(TileKind.hardware)),
        isTrue,
      );
      expect(controller.writeFailed, isFalse);
      expect(controller.document.active.tiles.length, 3);
    },
  );

  test('does not replace a file that uses an unsupported schema', () async {
    final directory = await Directory.systemTemp.createTemp(
      'endlessnet-invalid-board-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = await File.fromUri(directory.uri.resolve('dashboard.json'))
        .writeAsString('{"version": 99}');
    final controller = BoardController(BoardStore(file));
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.readFailed, isTrue);
    expect(
      await controller.change((doc) => doc.remove(TileKind.hardware)),
      isFalse,
    );
    expect(await file.readAsString(), '{"version": 99}');
  });

  test(
    'layout places three sizes without overlap and keeps the saved sizes',
    () {
      final tiles = BoardDocument.initial().active.tiles;
      expect(arrangeTiles(tiles, 4), [
        (column: 0, row: 0, columns: 2, rows: 2),
        (column: 2, row: 0, columns: 2, rows: 1),
        (column: 2, row: 1, columns: 1, rows: 1),
        (column: 3, row: 1, columns: 1, rows: 1),
      ]);
      expect(arrangeTiles(tiles, 1).every((tile) => tile.columns == 1), isTrue);
      expect(tiles.first.size, TileSize.large);
    },
  );

  test(
    'rates require valid snapshots from matching adapters and CPU counters',
    () {
      const before = HostSample(
        time: Duration.zero,
        cpu: (idle: 10, total: 20),
        interfaces: {1: (received: 10, sent: 20)},
      );
      const after = HostSample(
        time: Duration(seconds: 2),
        cpu: (idle: 35, total: 120),
        interfaces: {1: (received: 1000010, sent: 500020)},
      );
      expect(measure(null, after), (cpu: null, receive: null, send: null));
      expect(measure(before, after), (cpu: .75, receive: 4.0, send: 2.0));
      const changedAdapter = HostSample(
        time: Duration(seconds: 4),
        cpu: (idle: 1, total: 9),
        interfaces: {2: (received: 5000010, sent: 500030)},
      );
      expect(measure(after, changedAdapter), (
        cpu: null,
        receive: null,
        send: null,
      ));
      const resumed = HostSample(
        time: Duration(seconds: 40),
        cpu: (idle: 65, total: 180),
        interfaces: {1: (received: 2000010, sent: 750020)},
      );
      expect(measure(after, resumed), (cpu: null, receive: null, send: null));
    },
  );

  testWidgets(
    'creates a space, chooses a tile variant, edits it and switches boards',
    (tester) async {
      final store = _MemoryStore();
      await tester.pumpWidget(
        MaterialApp(
          theme: BrandTheme.dark(),
          home: DashboardHome(
            host: 'ATLAS-PC',
            account: const Center(child: Text('Регистрация устройства')),
            tunnelDetails: const Text('Подробности соединения'),
            settings: const Text('Журналы'),
            boardStore: store,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Оборудование'), findsOneWidget);
      expect(find.text('Туннель недоступен'), findsOneWidget);

      await tester.tap(find.byTooltip('Новое пространство'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Название'),
        'Работа',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Стекло'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Создать'));
      await tester.pumpAndSettle();
      expect(store.saved.active.name, 'Работа');
      expect(store.saved.active.image, SpaceImage.glass);

      await tester.tap(find.text('Добавить первый виджет'));
      await tester.pumpAndSettle();
      final networkCard = find.byKey(const ValueKey(TileKind.network));
      final diskCard = find.byKey(const ValueKey(TileKind.disk));
      final cardSize = tester.getSize(networkCard);
      expect(tester.getSize(diskCard), cardSize);
      await tester.enterText(
        find.widgetWithText(TextField, 'Поиск виджетов'),
        'приём',
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '1 × 1'));
      await tester.tap(find.widgetWithText(ChoiceChip, '1 × 1'));
      await tester.pumpAndSettle();
      expect(tester.getSize(networkCard), cardSize);
      await tester.ensureVisible(find.text('Добавить в это пространство'));
      await tester.tap(find.text('Добавить в это пространство'));
      await tester.pumpAndSettle();
      expect(store.saved.active.tiles.single, (
        kind: TileKind.network,
        size: TileSize.square,
      ));

      await tester.tap(find.widgetWithText(ListTile, 'Обзор'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Настроить доску'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Настроить виджет: Сеть'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<Object>, '2 × 2'),
      );
      await tester.pumpAndSettle();
      expect(store.saved.active.tiles.single.size, TileSize.large);

      await tester.tap(find.byTooltip('Личное'));
      await tester.pumpAndSettle();
      expect(find.text('Оборудование'), findsOneWidget);
      expect(store.saved.active.tiles.length, 4);
      await tester.tap(find.byTooltip('Настройки приложения'));
      await tester.pumpAndSettle();
      expect(find.text('Журналы'), findsOneWidget);
      await tester.tap(find.byTooltip('Учётная запись'));
      await tester.pumpAndSettle();
      expect(find.text('Регистрация устройства'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
