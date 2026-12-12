import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:grpc/grpc.dart' as grpc;

import 'contract_identity.dart';

bool remoteEnrollmentRequired(Object failure) =>
    failure is grpc.GrpcError &&
    failure.code == grpc.StatusCode.failedPrecondition &&
    failure.message == 'client.remote.confirmation_required';

Set<api.RemoteAccessProtocol> availableRemoteProtocols(
  api.RuntimeInfo? runtime,
) {
  if (runtime == null ||
      runtime.build.platform != api.Platform.PLATFORM_WINDOWS) {
    return const {};
  }
  const protocols = {
    api.Capability.CAPABILITY_REMOTE_SSH:
        api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH,
    api.Capability.CAPABILITY_REMOTE_RDP:
        api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
  };
  final result = <api.RemoteAccessProtocol>{};
  for (final entry in protocols.entries) {
    final matches = runtime.capabilities.where(
      (v) => v.capability == entry.key,
    );
    if (matches.length == 1 &&
        matches.single.platform == runtime.build.platform &&
        matches.single.restriction.availability ==
            api.Availability.AVAILABILITY_AVAILABLE) {
      result.add(entry.value);
    }
  }
  if (runtime.contractSha256 == clientContractSha256) {
    result.addAll({
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW,
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL,
    });
  }
  return result;
}

abstract interface class RemoteAccessClient {
  Future<api.Status> status(Duration timeout);
  RemoteAccessRequests get remoteAccess;
}

abstract interface class RemoteAccessRequests {
  Future<api.ListRemoteAccessOptionsResponse> options(
    api.ListRemoteAccessOptionsRequest request,
    Duration timeout,
  );
  Future<api.RemoteAccessSnapshot> prepare(
    api.PrepareRemoteAccessRequest request,
    Duration timeout,
  );
  Future<void> verify(
    api.SubmitRemoteAccessCodeRequest request,
    Duration timeout,
  );
  Future<api.RemoteAccessSnapshot> activate(
    api.RemoteAccessView view,
    Duration timeout,
  );
  Future<api.RemoteAccessSnapshot> state(
    api.RemoteAccessView view,
    Duration timeout,
  );
  Future<api.RemoteAccessSnapshot> close(
    api.RemoteAccessView view,
    Duration timeout,
  );
  Stream<api.OpenRemoteAccessStreamResponse> open(
    Stream<api.OpenRemoteAccessStreamRequest> frames,
  );
}

final class PipeRemoteAccess implements RemoteAccessRequests {
  PipeRemoteAccess(this._client);
  Stream<api.WatchRemoteAssistanceResponse> watchAssistance(
    Stream<api.WatchRemoteAssistanceRequest> frames,
  ) => _client.watchRemoteAssistance(frames);
  final api.ClientServiceClient _client;
  grpc.CallOptions _options(Duration timeout) =>
      grpc.CallOptions(timeout: timeout);

  @override
  Future<api.ListRemoteAccessOptionsResponse> options(
    api.ListRemoteAccessOptionsRequest request,
    Duration timeout,
  ) => _client.listRemoteAccessOptions(request, options: _options(timeout));
  @override
  Future<api.RemoteAccessSnapshot> prepare(
    api.PrepareRemoteAccessRequest request,
    Duration timeout,
  ) async => (await _client.prepareRemoteAccess(
    request,
    options: _options(timeout),
  )).attempt;
  @override
  Future<void> verify(
    api.SubmitRemoteAccessCodeRequest request,
    Duration timeout,
  ) async {
    await _client.submitRemoteAccessCode(request, options: _options(timeout));
  }

  @override
  Future<api.RemoteAccessSnapshot> activate(
    api.RemoteAccessView view,
    Duration timeout,
  ) async => (await _client.activateRemoteAccess(
    api.ActivateRemoteAccessRequest(view: view),
    options: _options(timeout),
  )).attempt;
  @override
  Future<api.RemoteAccessSnapshot> state(
    api.RemoteAccessView view,
    Duration timeout,
  ) async => (await _client.getRemoteAccessState(
    api.GetRemoteAccessStateRequest(view: view),
    options: _options(timeout),
  )).attempt;
  @override
  Future<api.RemoteAccessSnapshot> close(
    api.RemoteAccessView view,
    Duration timeout,
  ) async => (await _client.closeRemoteAccess(
    api.CloseRemoteAccessRequest(view: view),
    options: _options(timeout),
  )).attempt;
  @override
  Stream<api.OpenRemoteAccessStreamResponse> open(
    Stream<api.OpenRemoteAccessStreamRequest> frames,
  ) => _client.openRemoteAccessStream(frames);
}
