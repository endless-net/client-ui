import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:grpc/grpc.dart' as grpc;

import 'call_failure.dart';
import 'connectivity_client.dart';
import 'dashboard_client.dart';
import 'enrollment_client.dart';
import 'recent_logs_client.dart';
import 'revocation_client.dart';
import 'session_login_client.dart';

// Generated SDK получает уже OS-authenticated pipe channel. Здесь нет TCP,
// channel credentials, server SDK, retry interceptor или transport fallback.
final class GrpcEnrollmentClient
    implements
        EnrollmentClient,
        ConnectivityClient,
        PeerClient,
        ResourceClient,
        DiagnosticsClient,
        RevocationClient,
        RecentLogsClient,
        SessionLoginClient,
        DashboardClient {
  GrpcEnrollmentClient(this._client, {required this.maxFailureBytes}) {
    if (maxFailureBytes <= 0 || maxFailureBytes > 65536) {
      throw ArgumentError('failure budget');
    }
  }
  final api.ClientServiceClient _client;
  final int maxFailureBytes;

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

  grpc.CallOptions _options(Duration timeout) {
    if (timeout <= Duration.zero || timeout > const Duration(seconds: 30)) {
      throw ArgumentError('Client RPC timeout');
    }
    return grpc.CallOptions(timeout: timeout);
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
    await _invoke(
      'connect',
      () => _client.connect(
        api.ConnectRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
  }

  @override
  Future<void> disconnect(
    api.DisconnectRequest request,
    Duration timeout,
  ) async {
    await _invoke(
      'disconnect',
      () => _client.disconnect(
        api.DisconnectRequest.fromBuffer(request.writeToBuffer()),
        options: _options(timeout),
      ),
    );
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
