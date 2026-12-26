// Isolated GitHub-hosted macOS runner only. The packaged app runs as the
// login user. This fixture owns a temporary root socket with no credentials.
import 'dart:async';
import 'dart:io';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:grpc/grpc.dart';

import 'package:endlessnet_client_ui/client/contract_identity.dart';

const _instance = '35409113-b2d0-429a-a153-a27412b9f82d';
const _dir = '/private/var/run/endlessnet-client';

class _Client extends api.ClientServiceBase {
  final ready = Completer<void>();
  int reads = 0;

  @override
  Future<api.GetRuntimeInfoResponse> getRuntimeInfo(
    ServiceCall call,
    api.GetRuntimeInfoRequest request,
  ) async {
    stdout.writeln('GetRuntimeInfo');
    return api.GetRuntimeInfoResponse(
      runtime: api.RuntimeInfo(
        instanceId: _instance,
        protocol: 'endlessnet-client-ipc',
        contractSha256: clientContractSha256,
        build: api.BuildIdentity(platform: api.Platform.PLATFORM_MACOS),
      ),
    );
  }

  @override
  Future<api.GetStatusResponse> getStatus(
    ServiceCall call,
    api.GetStatusRequest request,
  ) async {
    stdout.writeln('GetStatus');
    // Discovery first, then the enrollment controller after storage opens.
    if (++reads == 2) ready.complete();
    final metadata = api.SnapshotMetadata(instanceId: _instance);
    metadata.revision = metadata.revision + 1;
    return api.GetStatusResponse(
      status: api.Status(
        metadata: metadata,
        serviceState: api.ServiceState.SERVICE_STATE_NEEDS_ENROLLMENT,
        controlState: api.ControlState.CONTROL_STATE_NOT_REGISTERED,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw GrpcError.unimplemented();
}

Future<void> main() async {
  if (!Platform.isMacOS ||
      Platform.environment['ENDLESSNET_RUNNER_FIXTURE'] != '1') {
    throw StateError('requires an isolated macOS runner');
  }
  final client = _Client();
  final server = Server.create(services: [client]);
  const path = '$_dir/client.sock';
  final directory = Directory(_dir);
  final instance = File('$_dir/instance');
  if ((await Process.run('/bin/mkdir', ['-m', '755', _dir])).exitCode != 0) {
    throw StateError('socket directory already in use');
  }
  try {
    await server.serve(
      address: InternetAddress(path, type: InternetAddressType.unix),
      port: 0,
    );
    if ((await Process.run('/bin/chmod', ['666', path])).exitCode != 0) {
      throw StateError('cannot share fixture socket');
    }
    await instance.writeAsString(_instance);
    await client.ready.future.timeout(const Duration(seconds: 45));
    await Future<void>.delayed(const Duration(milliseconds: 300));
  } finally {
    await server.shutdown();
    if (await instance.exists()) await instance.delete();
    if (await FileSystemEntity.type(path) != FileSystemEntityType.notFound) {
      await File(path).delete();
    }
    await directory.delete();
  }
}
