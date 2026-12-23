import '../mcp/protocol.dart' show recordUiFailure;

import 'dart:async';

import 'package:endlessnet_client_api/client_api.dart' as api;

import '../client/enrollment_client.dart';
import '../client/connectivity_client.dart';
import '../client/windows_pipe_config.dart';
import '../client/dashboard_client.dart';
import '../client/remote_access_client.dart';
import '../dashboard/server_board.dart';
import '../client/recent_logs_client.dart';
import '../connectivity/controller.dart';
import '../revocation/controller.dart';
import '../client/revocation_client.dart';
import '../client/revocation_correlation.dart';
import '../client/session_login_client.dart';
import '../client/session_login_correlation.dart';
import '../session_login/controller.dart';
import '../enrollment/controller.dart';
import '../enrollment/server_trust_controller.dart';
import 'launch_config.dart';

// Own UI resource boundaries; production uses the verified Windows adapters.
// Test implementations do not participate in main's platform selection.
final class UiClientConnection {
  UiClientConnection(
    this.client,
    this.close, {
    required this.profile,
    required this.connectivity,
    this.pipeProblem,
  });
  final api.Profile profile;
  final EnrollmentClient client;
  final ConnectivityClient connectivity;
  final Future<void> Function() close;
  final WindowsPipeProblem? Function()? pipeProblem;
}

final class UiCorrelationStorage {
  UiCorrelationStorage(this.store, this.close);
  final CorrelationStore store;
  final Future<void> Function() close;
}

abstract interface class UiRuntimePlatform {
  Future<UiLaunchConfig> readConfig();
  Future<UiClientConnection> connect(UiLaunchConfig config);
  Future<UiCorrelationStorage> openStorage(UiLaunchConfig config);
  Future<bool> openBrowser(Uri url);
}

final class UiStartupCancelled implements Exception {
  const UiStartupCancelled();
}

final class UiCleanupFailure implements Exception {
  const UiCleanupFailure();
}

final class UiSession {
  UiSession._(this.config, this._platform, this._connection, this._storage)
    : enrollment = EnrollmentController(
        client: _connection.client,
        store: _storage.store,
        expectedContractSha256: config.contractSha256,
        now: DateTime.now,
        callTimeout: config.rpcTimeout,
        recoveryPollInterval: config.pollInterval,
        restoreInstalledAttempt: true,
      ),
      trust = ServerTrustController(
        client: _connection.client,
        expectedContractSha256: config.contractSha256,
        callTimeout: config.rpcTimeout,
      ),
      connectivity = ConnectivityController(
        client: _connection.connectivity,
        expectedContractSha256: config.contractSha256,
        expectedInstanceId: config.pipe.instanceId,
        readTimeout: config.rpcTimeout,
      ),
      sessionLogin =
          _connection.client is SessionLoginClient &&
              _storage.store is SessionLoginCorrelationStore
          ? SessionLoginController(
              client: _connection.client as SessionLoginClient,
              store: _storage.store as SessionLoginCorrelationStore,
              expectedContractSha256: config.contractSha256,
              expectedInstanceId: config.pipe.instanceId,
              timeout: config.rpcTimeout,
              now: DateTime.now,
            )
          : null,
      revocation =
          _connection.client is RevocationClient &&
              _storage.store is RevocationCorrelationStore
          ? RevocationController(
              client: _connection.client as RevocationClient,
              store: _storage.store as RevocationCorrelationStore,
              expectedContractSha256: config.contractSha256,
              expectedInstanceId: config.pipe.instanceId,
              timeout: config.rpcTimeout,
            )
          : null {
    _bindBoard(_connection.profile);
    enrollment.addListener(_observeEnrollment);
    connectivity.addListener(_observeConnectivity);
    sessionLogin?.onAccountSwitch = _restoreAccountSwitch;
    sessionLogin?.addListener(_observeSession);
  }

  final UiLaunchConfig config;
  final UiRuntimePlatform _platform;
  final UiClientConnection _connection;
  final UiCorrelationStorage _storage;
  final EnrollmentController enrollment;
  final ServerTrustController trust;
  final ConnectivityController connectivity;
  final RevocationController? revocation;
  final SessionLoginController? sessionLogin;
  ServerBoardController? dashboard;
  String settingsProfileId = '';
  SettingsClient? get settingsClient {
    final client = _connection.client;
    return client is SettingsClient ? client as SettingsClient : null;
  }

  RemoteAccessClient? get remoteClient {
    final client = _connection.connectivity;
    return client is RemoteAccessClient ? client as RemoteAccessClient : null;
  }

  void _bindBoard(api.Profile profile) {
    settingsProfileId = profile.id;
    dashboard?.dispose();
    final client = _connection.client;
    dashboard = client is DashboardClient && profile.id.isNotEmpty
        ? ServerBoardController(
            client as DashboardClient,
            api.ProfileRef(profileId: profile.id),
            config.rpcTimeout,
          )
        : null;
  }

  PeerClient? get peers {
    final client = _connection.connectivity;
    return client is PeerClient ? client as PeerClient : null;
  }

  bool _dashboardLoggedIn = false;
  Timer? _dashboardExpiry;
  String _sessionLoginPhase = '';
  bool _controlReady = false;
  bool _sessionRefreshPending = false;
  String? _connectedSwitch;
  bool _checkingSwitch = false;

  void _observeConnectivity() {
    if (!connectivity.fresh) return;
    sessionLogin?.observeConnectionLoginRequired(connectivity.loginRequired);
    unawaited(_connectSwitchedAccount(refresh: false));
    final ready =
        connectivity.snapshot?.controlState ==
        api.ControlState.CONTROL_STATE_READY;
    if (ready == _controlReady) return;
    _controlReady = ready;
    _sessionRefreshPending = ready;
    _refreshRecoveredSession();
  }

  void _refreshRecoveredSession() {
    final login = sessionLogin;
    if (!_sessionRefreshPending || login == null || login.busy) return;
    _sessionRefreshPending = false;
    if (login.registered && !login.sessionActive) {
      unawaited(login.refresh());
    }
  }

  Future<bool> _restoreAccountSwitch(
    api.Profile profile,
    String request,
    String node,
  ) async {
    if (closed) return false;
    if (enrollment.currentAttempt?.requestId != request ||
        enrollment.currentAttempt?.nodeId != node ||
        node.isNotEmpty && !enrollment.registeredConfirmed) {
      _connectAfterEnrollment = false;
      _dashboardLoggedIn = false;
      dashboard?.sessionLost();
      await enrollment.bind(profile);
      if (closed) return false;
      await connectivity.bind(profile);
      if (closed) return false;
      await revocation?.bind(profile);
    }
    final current = enrollment.currentAttempt;
    return !closed &&
        current != null &&
        current.profileId == profile.id &&
        current.requestId == request &&
        (node.isEmpty || current.nodeId == node) &&
        (current.nodeId.isEmpty || enrollment.registeredConfirmed);
  }

  void _observeSession() {
    final a = sessionLogin?.attempt;
    final expires = sessionLogin?.activeUntil;
    final signedIn = expires != null;
    _dashboardExpiry?.cancel();
    if (expires != null) {
      _dashboardExpiry = Timer(expires.difference(DateTime.now()), () {
        _dashboardLoggedIn = false;
        dashboard?.sessionLost();
      });
    }
    if (_dashboardLoggedIn != signedIn) {
      _dashboardLoggedIn = signedIn;
      if (signedIn) {
        unawaited(dashboard?.load());
      } else {
        dashboard?.sessionLost();
      }
    }
    final phase = '${a?.attemptId}:${a?.phase}';
    if (_sessionLoginPhase != phase) {
      _sessionLoginPhase = phase;
      if (a?.phase == api.SessionLoginPhase.SESSION_LOGIN_PHASE_SUCCEEDED) {
        unawaited(connectivity.refresh());
      }
    }
    _refreshRecoveredSession();
    unawaited(_connectSwitchedAccount(refresh: true));
  }

  Future<void> _connectSwitchedAccount({required bool refresh}) async {
    final login = sessionLogin;
    final node = login?.switchedNode;
    final request = login?.explicitRequest;
    if (closed ||
        _checkingSwitch ||
        node == null ||
        request == null ||
        _connectedSwitch == request) {
      return;
    }
    bool matches() {
      final attempt = enrollment.currentAttempt;
      final status = connectivity.snapshot;
      return !closed &&
          login?.switchedNode == node &&
          login?.explicitRequest == request &&
          enrollment.registeredConfirmed &&
          attempt != null &&
          attempt.requestId == request &&
          attempt.nodeId == node &&
          status != null &&
          status.activeProfileId == attempt.profileId &&
          status.nodeId == node &&
          status.accountId == attempt.accountId &&
          status.network.id == attempt.networkId &&
          !status.userDisconnected &&
          status.intent.desiredState !=
              api.DesiredState.DESIRED_STATE_CONNECTED;
    }

    _checkingSwitch = true;
    try {
      if (refresh && (!matches() || !connectivity.canConnect)) {
        await connectivity.refresh();
      }
      final status = connectivity.snapshot;
      if (connectivity.fresh &&
          status?.nodeId == node &&
          (status!.userDisconnected ||
              status.intent.desiredState ==
                  api.DesiredState.DESIRED_STATE_CONNECTED)) {
        _connectedSwitch = request;
        return;
      }
      if (!matches() || !connectivity.canConnect) return;
      _connectedSwitch = request;
      await connectivity.requestConnection(true, admitted: matches);
    } finally {
      _checkingSwitch = false;
    }
  }

  String _revocationNodeContext = '';
  Future<void>? _initialization;
  Future<void>? _closing;
  bool get closed => _closing != null;
  WindowsPipeProblem? get pipeProblem => _connection.pipeProblem?.call();
  bool _connectAfterEnrollment = false;

  Future<void> startEnrollment(String hostname, api.EnrollmentMode mode) async {
    if (closed || !enrollment.canEnroll) return;
    _connectAfterEnrollment = true;
    await enrollment.start(
      hostname,
      mode,
      onProfileCreated: (profile) async {
        _bindBoard(profile);
        await _bindControllers(profile);
      },
    );
  }

  Future<void> restartEnrollment() async {
    if (closed || !enrollment.canRestart) return;
    _connectAfterEnrollment = true;
    await enrollment.restart();
  }

  Future<void> _syncConnectivity() async {
    await connectivity.refresh();
    if (closed || !_connectAfterEnrollment || !enrollment.registeredConfirmed) {
      return;
    }
    _connectAfterEnrollment = false;
    await connectivity.connect();
  }

  void _observeEnrollment() {
    trust.observeLocalState(
      enrollment.profile,
      enrollment.localSnapshot,
      reasonKey: enrollment.reasonKey,
      available:
          enrollment.link == EnrollmentLinkState.available &&
          !enrollment.callRejected,
    );
    if (_connectAfterEnrollment && enrollment.registeredConfirmed) {
      unawaited(_syncConnectivity());
    }
    final node = enrollment.currentAttempt?.nodeId ?? '';
    if (node != _revocationNodeContext) {
      _revocationNodeContext = node;
      if (node.isNotEmpty && revocation != null) {
        unawaited(revocation!.refresh());
      }
      if (node.isNotEmpty && sessionLogin != null) {
        unawaited(sessionLogin!.refresh());
      }
    }
  }

  static Future<void> _closeResource(
    String operation,
    Future<void> Function()? close,
  ) async {
    try {
      await close?.call();
    } catch (error) {
      recordUiFailure(operation, error);
      rethrow;
    }
  }

  static Future<UiSession> open(
    UiRuntimePlatform platform, {
    required bool Function() cancelled,
  }) async {
    UiClientConnection? connection;
    UiCorrelationStorage? storage;
    var operation = 'session.readConfig';
    void current() {
      if (cancelled()) throw const UiStartupCancelled();
    }

    try {
      current();
      final config = await platform.readConfig();
      current();
      operation = 'session.connect';
      connection = await platform.connect(config);
      current();
      operation = 'session.openStorage';
      storage = await platform.openStorage(config);
      current();
      return UiSession._(config, platform, connection, storage);
    } catch (error) {
      if (error is! UiStartupCancelled) recordUiFailure(operation, error);
      // Close every successfully acquired resource even if another close fails.
      try {
        try {
          await _closeResource('session.closeConnection', connection?.close);
        } finally {
          await _closeResource('session.closeStorage', storage?.close);
        }
      } catch (_) {
        throw const UiCleanupFailure();
      }
      rethrow;
    }
  }

  // Only reads/restores the durable original UUID; never automatically Enrolls,
  // opens a browser or accepts a server announcement.
  Future<void> initialize() {
    if (closed) return Future.value();
    return _initialization ??= () async {
      await enrollment.bind(_connection.profile);
      if (!closed) await _bindControllers(_connection.profile);
      if (!closed && !_dashboardLoggedIn) await dashboard?.load();
    }();
  }

  Future<void> _bindControllers(api.Profile profile) async {
    await connectivity.bind(profile);
    if (profile.id.isEmpty) return;
    if (!closed) await revocation?.bind(profile);
    if (!closed) await sessionLogin?.bind(profile);
  }

  Future<api.ListRecentLogsResponse?> recentClientLogs({
    required String pageToken,
    required int limit,
  }) async {
    final client = _connection.client;
    final profile = enrollment.profile;
    if (closed ||
        profile == null ||
        profile.id.isEmpty ||
        client is! RecentLogsClient) {
      return null;
    }
    return (client as RecentLogsClient).recentLogs(
      api.ListRecentLogsRequest(
        profile: api.ProfileRef(profileId: profile.id),
        page: api.PageRequest(pageSize: limit, pageToken: pageToken),
      ),
      config.rpcTimeout,
    );
  }

  Future<api.Diagnostics?> readReportDiagnostics(Duration timeout) async {
    final client = _connection.connectivity;
    final profileId = enrollment.profile?.id;
    if (closed ||
        profileId == null ||
        profileId.isEmpty ||
        client is! DiagnosticsClient) {
      return null;
    }
    return (client as DiagnosticsClient).diagnostics(profileId, timeout);
  }

  Future<bool> openBrowser(Uri url) async {
    if (closed || url != enrollment.browserAction) return false;
    return _platform.openBrowser(url);
  }

  Future<bool> openSessionBrowser(Uri url) async {
    if (closed || url != sessionLogin?.browserAction) return false;
    return _platform.openBrowser(url);
  }

  Future<void> close() {
    if (_closing != null) return _closing!;
    enrollment.removeListener(_observeEnrollment);
    enrollment.dispose();
    trust.dispose();
    connectivity.removeListener(_observeConnectivity);
    connectivity.dispose();
    revocation?.dispose();
    _dashboardExpiry?.cancel();
    dashboard?.dispose();
    sessionLogin?.removeListener(_observeSession);
    sessionLogin?.dispose();
    return _closing = () async {
      try {
        await _closeResource('session.closeConnection', _connection.close);
      } finally {
        await _closeResource('session.closeStorage', _storage.close);
      }
    }();
  }
}
