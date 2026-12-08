import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:grpc/grpc.dart' as grpc;

import '../diagnostics/trace_id.dart';
import '../mcp/protocol.dart' show UiDiagnostics;
import '../mcp/recovery_log.dart' show RecoveryEvent;
import 'call_failure.dart';
import 'connectivity_client.dart';
import 'dashboard_client.dart';
import 'enrollment_client.dart';
import 'file_transfer_client.dart';
import 'recent_logs_client.dart';
import 'remote_access_client.dart';
import 'revocation_client.dart';
import 'session_login_client.dart';

// Generated SDK получает уже OS-authenticated pipe channel. Здесь нет TCP,
// channel credentials, server SDK, retry interceptor или transport fallback.
final class GrpcEnrollmentClient
    implements
        EnrollmentClient,
        FileTransferClient,
        SharedFolderClient,
        ConnectivityClient,
        SettingsClient,
        PeerClient,
        RemoteAccessClient,
        ResourceClient,
        DiagnosticsClient,
        RevocationClient,
        RecentLogsClient,
        SessionLoginClient,
        DashboardClient {
  GrpcEnrollmentClient(
    this._client, {
    required this.maxFailureBytes,
    this.fileSelection,
  }) {
    if (maxFailureBytes <= 0 || maxFailureBytes > 65536) {
      throw ArgumentError('failure budget');
    }
  }
  final api.ClientServiceClient _client;
  final Future<T> Function<T>(Future<T> Function(GrpcEnrollmentClient))?
  fileSelection;
  @override
  late final RemoteAccessRequests remoteAccess = PipeRemoteAccess(_client);
  final int maxFailureBytes;

  @override
  Future<api.ListFileTransfersResponse> listFileTransfers(
    api.ListFileTransfersRequest request,
    Duration timeout,
  ) => _invoke(
    'listFileTransfers',
    () => _client.listFileTransfers(request, options: _options(timeout)),
  );

  @override
  Future<api.SharedFileResult> operateOnFile(
    api.StartSharedFileOperationRequest request,
    Duration timeout,
  ) async {
    final select = fileSelection;
    if ((request.hasRead() || request.hasWrite()) && select != null) {
      return select((client) => client.operateOnFile(request, timeout));
    }
    final reply = await _invoke(
      'startSharedFileOperation',
      () =>
          _client.startSharedFileOperation(request, options: _options(timeout)),
    );
    if (!reply.hasResult() || reply.result.operationId != request.operationId) {
      throw ClientCallFailure.protocol('startSharedFileOperation');
    }
    return reply.result;
  }

  @override
  Future<api.SharedFileResult> sharedFileResult(
    api.GetSharedFileResultRequest request,
    Duration timeout,
  ) async {
    final reply = await _invoke(
      'getSharedFileResult',
      () => _client.getSharedFileResult(request, options: _options(timeout)),
    );
    if (!reply.hasResult() || reply.result.operationId != request.operationId) {
      throw ClientCallFailure.protocol('getSharedFileResult');
    }
    return reply.result;
  }

  @override
  Future<api.ListSharedFolderEntriesResponse> browseFolder(
    api.ListSharedFolderEntriesRequest request,
    Duration timeout,
  ) => _invoke(
    'listSharedFolderEntries',
    () => _client.listSharedFolderEntries(request, options: _options(timeout)),
  );

  @override
  Future<api.ListSharedFolderGrantsResponse> listFolders(
    api.ListSharedFolderGrantsRequest request,
    Duration timeout,
  ) => _invoke(
    'listSharedFolderGrants',
    () => _client.listSharedFolderGrants(request, options: _options(timeout)),
  );

  @override
  Future<api.SharedFolderGrant> setFolder(
    api.SetSharedFolderGrantRequest request,
    Duration timeout,
  ) async {
    final select = fileSelection;
    if (request.localFolder.isNotEmpty && select != null) {
      return select((client) => client.setFolder(request, timeout));
    }
    final r = await _invoke(
      'setSharedFolderGrant',
      () => _client.setSharedFolderGrant(request, options: _options(timeout)),
    );
    if (!r.hasGrant() ||
        r.grant.grantId != request.grantId ||
        r.grant.folderId != request.folderId) {
      throw ClientCallFailure.protocol('setSharedFolderGrant');
    }
    return r.grant;
  }

  @override
  Future<api.SharedFolderGrant> revokeFolder(
    api.RevokeSharedFolderGrantRequest request,
    Duration timeout,
  ) async {
    final r = await _invoke(
      'revokeSharedFolderGrant',
      () =>
          _client.revokeSharedFolderGrant(request, options: _options(timeout)),
    );
    if (!r.hasGrant() ||
        r.grant.grantId != request.grantId ||
        !r.grant.hasRevokedAt()) {
      throw ClientCallFailure.protocol('revokeSharedFolderGrant');
    }
    return r.grant;
  }

  api.FileDelivery _delivery(
    api.FileDelivery? delivery,
    String operation,
    String id,
  ) {
    if (delivery == null ||
        delivery.operationId != id ||
        !delivery.hasSender() ||
        !delivery.hasRecipient() ||
        delivery.state ==
            api.FileDeliveryState.FILE_DELIVERY_STATE_UNSPECIFIED) {
      throw ClientCallFailure.protocol(operation);
    }
    return delivery;
  }

  @override
  Future<api.FileDelivery> getFile(
    api.GetFileTransferRequest request,
    Duration timeout,
  ) async {
    final r = await _invoke(
      'getFileTransfer',
      () => _client.getFileTransfer(request, options: _options(timeout)),
    );
    return _delivery(
      r.hasTransfer() ? r.transfer : null,
      'getFileTransfer',
      request.operationId,
    );
  }

  @override
  Future<api.FileDelivery> sendFile(
    api.StartFileTransferRequest request,
    Duration timeout,
  ) async {
    final select = fileSelection;
    if (select != null) {
      return select((client) => client.sendFile(request, timeout));
    }
    final r = await _invoke(
      'startFileTransfer',
      () => _client.startFileTransfer(request, options: _options(timeout)),
    );
    return _delivery(
      r.hasTransfer() ? r.transfer : null,
      'startFileTransfer',
      request.operationId,
    );
  }

  @override
  Future<api.FileDelivery> acceptFile(
    api.AcceptFileTransferRequest request,
    Duration timeout,
  ) async {
    final select = fileSelection;
    if (select != null) {
      return select((client) => client.acceptFile(request, timeout));
    }
    final r = await _invoke(
      'acceptFileTransfer',
      () => _client.acceptFileTransfer(request, options: _options(timeout)),
    );
    return _delivery(
      r.hasTransfer() ? r.transfer : null,
      'acceptFileTransfer',
      request.operationId,
    );
  }

  @override
  Future<api.FileDelivery> cancelFile(
    api.CancelFileTransferRequest request,
    Duration timeout,
  ) async {
    final r = await _invoke(
      'cancelFileTransfer',
      () => _client.cancelFileTransfer(request, options: _options(timeout)),
    );
    return _delivery(
      r.hasTransfer() ? r.transfer : null,
      'cancelFileTransfer',
      request.operationId,
    );
  }

  @override
  Future<api.ListManagedSettingsResponse> listSettings(
    api.ListManagedSettingsRequest request,
    Duration timeout,
  ) async {
    final result = await _invoke(
      'listManagedSettings',
      () => _client.listManagedSettings(request, options: _options(timeout)),
    );
    if (!result.hasObservation() ||
        !result.hasMetadata() ||
        result.metadata.instanceId.isEmpty ||
        result.metadata.revision.isZero) {
      throw ClientCallFailure.protocol('listManagedSettings');
    }
    return result;
  }

  @override
  Future<void> setPreferences(
    api.SetPreferencesRequest request,
    Duration timeout,
  ) async {
    final result = await _invoke(
      'setPreferences',
      () => _client.setPreferences(request, options: _options(timeout)),
    );
    if (!result.hasChange()) throw ClientCallFailure.protocol('setPreferences');
  }

  @override
  Future<void> resetPreferences(
    api.ResetPreferencesRequest request,
    Duration timeout,
  ) async {
    final result = await _invoke(
      'resetPreferences',
      () => _client.resetPreferences(request, options: _options(timeout)),
    );
    if (!result.hasChange()) {
      throw ClientCallFailure.protocol('resetPreferences');
    }
  }

  @override
  Future<api.ListResourcesResponse> listResources(
    api.ListResourcesRequest request,
    Duration timeout,
  ) => _invoke(
    'listResources',
    () => _client.listResources(request, options: _options(timeout)),
  );

  @override
  Future<api.ListPeersResponse> listPeers(
    api.ListPeersRequest request,
    Duration timeout,
  ) => _invoke(
    'listPeers',
    () => _client.listPeers(request, options: _options(timeout)),
  );

  @override
  Future<api.ListDashboardSpacesResponse> dashboardSpaces(
    api.ListDashboardSpacesRequest request,
    Duration timeout,
  ) => _invoke(
    'listDashboardSpaces',
    () => _client.listDashboardSpaces(request, options: _options(timeout)),
  );

  @override
  Future<api.DashboardBoard> dashboardBoard(
    api.GetDashboardBoardRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'getDashboardBoard',
      () => _client.getDashboardBoard(request, options: _options(timeout)),
    );
    if (!response.hasBoard()) {
      throw ClientCallFailure.protocol('getDashboardBoard');
    }
    return response.board;
  }

  @override
  Future<api.DashboardBoard> replaceDashboardBoard(
    api.ReplaceDashboardBoardRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'replaceDashboardBoard',
      () => _client.replaceDashboardBoard(request, options: _options(timeout)),
    );
    if (!response.hasBoard()) {
      throw ClientCallFailure.protocol('replaceDashboardBoard');
    }
    return response.board;
  }

  @override
  Future<api.GetSessionResponse> session(
    api.GetSessionRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'getSession',
      () => _client.getSession(
        api.GetSessionRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasSession() || !response.hasMetadata()) {
      throw ClientCallFailure.protocol('getSession');
    }
    return api.GetSessionResponse.fromBuffer(response.writeToBuffer());
  }

  @override
  Future<api.SessionLoginAttempt> startSessionLogin(
    api.StartSessionLoginRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'startSessionLogin',
      () => _client.startSessionLogin(
        api.StartSessionLoginRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasAttempt()) {
      throw ClientCallFailure.protocol('startSessionLogin');
    }
    return api.SessionLoginAttempt.fromBuffer(response.attempt.writeToBuffer());
  }

  @override
  Future<api.SessionLoginAttempt> sessionLogin(
    api.GetSessionLoginRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'getSessionLogin',
      () => _client.getSessionLogin(
        api.GetSessionLoginRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasAttempt()) {
      throw ClientCallFailure.protocol('getSessionLogin');
    }
    return api.SessionLoginAttempt.fromBuffer(response.attempt.writeToBuffer());
  }

  @override
  Future<api.ListNodeRevocationTargetsResponse> revocationTargets(
    api.ListNodeRevocationTargetsRequest request,
    Duration timeout,
  ) => _invoke(
    'listNodeRevocationTargets',
    () => _client.listNodeRevocationTargets(
      api.ListNodeRevocationTargetsRequest.fromBuffer(request.writeToBuffer()),
      options: _options(timeout),
    ),
  );
  @override
  Future<api.NodeRevocationResult> revokeNode(
    api.RevokeNodeAccessRequest request,
    Duration timeout,
  ) async {
    final r = await _invoke(
      'revokeNodeAccess',
      () => _client.revokeNodeAccess(
        api.RevokeNodeAccessRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!r.hasResult()) {
      throw ClientCallFailure.protocol('revokeNodeAccess');
    }
    return api.NodeRevocationResult.fromBuffer(r.result.writeToBuffer());
  }

  @override
  Future<api.NodeRevocationResult> nodeRevocation(
    api.GetNodeRevocationRequest request,
    Duration timeout,
  ) async {
    final r = await _invoke(
      'getNodeRevocation',
      () => _client.getNodeRevocation(
        api.GetNodeRevocationRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!r.hasResult()) {
      throw ClientCallFailure.protocol('getNodeRevocation');
    }
    return api.NodeRevocationResult.fromBuffer(r.result.writeToBuffer());
  }

  @override
  Future<api.ListRecentLogsResponse> recentLogs(
    api.ListRecentLogsRequest request,
    Duration timeout,
  ) => _invoke(
    'listRecentLogs',
    () => _client.listRecentLogs(request, options: _options(timeout)),
  );

  @override
  Stream<api.WatchEventsResponse> watchEvents() => Stream.multi((events) {
    final call = _client.watchEvents(api.WatchEventsRequest());
    final subscription = call.listen(
      events.addSync,
      onError: (Object error, StackTrace stack) => events.addErrorSync(
        error is grpc.GrpcError
            ? ClientCallFailure.fromGrpc(error, maxFailureBytes, 'WatchEvents')
            : error,
        stack,
      ),
      onDone: events.closeSync,
    );
    events.onPause = subscription.pause;
    events.onResume = subscription.resume;
    events.onCancel = () async {
      await subscription.cancel();
      // A cancelled listener can precede gRPC receiving response headers.
      await call.cancel();
    };
  });

  grpc.CallOptions _options(Duration timeout, {String? traceparent}) {
    if (timeout <= Duration.zero || timeout > const Duration(seconds: 30)) {
      throw ArgumentError('Client RPC timeout');
    }
    return grpc.CallOptions(
      timeout: timeout,
      metadata: traceparent == null ? null : {'traceparent': traceparent},
    );
  }

  Future<T> _invoke<T>(
    String name,
    grpc.ResponseFuture<T> Function() operation,
  ) async {
    try {
      return await operation();
    } on grpc.GrpcError catch (error) {
      throw ClientCallFailure.fromGrpc(error, maxFailureBytes, name);
    }
  }

  @override
  Future<api.RuntimeInfo> runtimeInfo(Duration timeout) async {
    final response = await _invoke(
      'getRuntimeInfo',
      () => _client.getRuntimeInfo(
        api.GetRuntimeInfoRequest(),
        options: _options(timeout),
      ),
    );
    if (!response.hasRuntime()) {
      throw ClientCallFailure.protocol('getRuntimeInfo');
    }
    return api.RuntimeInfo.fromBuffer(response.runtime.writeToBuffer());
  }

  @override
  Future<api.Diagnostics> diagnostics(
    String profileId,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'getDiagnostics',
      () => _client.getDiagnostics(
        api.GetDiagnosticsRequest(
          profile: api.ProfileRef(profileId: profileId),
        ),
        options: _options(timeout),
      ),
    );
    if (!response.hasDiagnostics()) {
      throw ClientCallFailure.protocol('getDiagnostics');
    }
    return response.diagnostics;
  }

  @override
  Future<api.Status> status(Duration timeout) async {
    final response = await _invoke(
      'getStatus',
      () =>
          _client.getStatus(api.GetStatusRequest(), options: _options(timeout)),
    );
    if (!response.hasStatus()) throw ClientCallFailure.protocol('getStatus');
    return api.Status.fromBuffer(response.status.writeToBuffer());
  }

  @override
  Future<void> connect(api.ConnectRequest request, Duration timeout) async {
    final options = _connectionOptions(timeout, RecoveryEvent.connectRequested);
    await _invoke(
      'connect',
      () => _client.connect(
        api.ConnectRequest.fromBuffer(request.writeToBuffer()),
        options: options,
      ),
    );
  }

  @override
  Future<void> disconnect(
    api.DisconnectRequest request,
    Duration timeout,
  ) async {
    final options = _connectionOptions(
      timeout,
      RecoveryEvent.disconnectRequested,
    );
    await _invoke(
      'disconnect',
      () => _client.disconnect(
        api.DisconnectRequest.fromBuffer(request.writeToBuffer()),
        options: options,
      ),
    );
  }

  grpc.CallOptions _connectionOptions(Duration timeout, RecoveryEvent event) {
    final trace = newDiagnosticTrace();
    final options = _options(timeout, traceparent: trace.traceparent);
    UiDiagnostics.active?.recovery.record(event, traceId: trace.id);
    return options;
  }

  @override
  Future<api.ListProfilesResponse> profiles(
    api.ListProfilesRequest request,
    Duration timeout,
  ) => _invoke(
    'listProfiles',
    () => _client.listProfiles(request, options: _options(timeout)),
  );

  @override
  Future<String> createProfile(
    api.CreateProfileRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'createProfile',
      () => _client.createProfile(request, options: _options(timeout)),
    );
    if (response.profile.profileId.isEmpty) {
      throw ClientCallFailure.protocol('createProfile');
    }
    return response.profile.profileId;
  }

  @override
  Future<api.EnrollmentAttempt> enroll(
    api.EnrollRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'enroll',
      () => _client.enroll(
        api.EnrollRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasAttempt()) throw ClientCallFailure.protocol('enroll');
    return api.EnrollmentAttempt.fromBuffer(response.attempt.writeToBuffer());
  }

  @override
  Future<api.EnrollmentAttempt> attempt(
    api.GetEnrollmentAttemptRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'getEnrollmentAttempt',
      () => _client.getEnrollmentAttempt(
        api.GetEnrollmentAttemptRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasAttempt()) {
      throw ClientCallFailure.protocol('getEnrollmentAttempt');
    }
    return api.EnrollmentAttempt.fromBuffer(response.attempt.writeToBuffer());
  }

  @override
  Future<api.ListEnrollmentTargetsResponse> targets(
    api.ListEnrollmentTargetsRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'listEnrollmentTargets',
      () => _client.listEnrollmentTargets(
        api.ListEnrollmentTargetsRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasMetadata() ||
        !response.hasPage() ||
        !response.page.hasMetadata()) {
      throw ClientCallFailure.protocol('listEnrollmentTargets');
    }
    return api.ListEnrollmentTargetsResponse.fromBuffer(
      response.writeToBuffer(),
    );
  }

  @override
  Future<api.EnrollmentAttempt> select(
    api.SelectEnrollmentTargetRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'selectEnrollmentTarget',
      () => _client.selectEnrollmentTarget(
        api.SelectEnrollmentTargetRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasAttempt()) {
      throw ClientCallFailure.protocol('selectEnrollmentTarget');
    }
    return api.EnrollmentAttempt.fromBuffer(response.attempt.writeToBuffer());
  }

  @override
  Future<api.EnrollmentAttempt> cancel(
    api.CancelEnrollmentAttemptRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'cancelEnrollmentAttempt',
      () => _client.cancelEnrollmentAttempt(
        api.CancelEnrollmentAttemptRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasAttempt()) {
      throw ClientCallFailure.protocol('cancelEnrollmentAttempt');
    }
    return api.EnrollmentAttempt.fromBuffer(response.attempt.writeToBuffer());
  }

  @override
  Future<api.GetServerIdentityResponse> serverIdentity(
    api.GetServerIdentityRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'getServerIdentity',
      () => _client.getServerIdentity(
        api.GetServerIdentityRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasIdentity() || !response.hasMetadata()) {
      throw ClientCallFailure.protocol('getServerIdentity');
    }
    return api.GetServerIdentityResponse.fromBuffer(response.writeToBuffer());
  }

  @override
  Future<api.ChangeResult> trustIdentity(
    api.TrustServerIdentityRequest request,
    Duration timeout,
  ) async {
    final response = await _invoke(
      'trustServerIdentity',
      () => _client.trustServerIdentity(
        api.TrustServerIdentityRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
    if (!response.hasChange()) {
      throw ClientCallFailure.protocol('trustServerIdentity');
    }
    return api.ChangeResult.fromBuffer(response.change.writeToBuffer());
  }
}
