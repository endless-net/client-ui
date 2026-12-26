import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:grpc/grpc.dart' as grpc;
import 'package:http2/transport.dart';

import '../client/file_correlation_store.dart';
import '../client/grpc_enrollment_client.dart';
import 'launch_config.dart';
import 'session.dart';
import 'windows_runtime_platform.dart' show readActiveProfile;

const _directory = '/private/var/run/endlessnet-client';

bool macOSRootPeer(Uint8List bytes) {
  // Darwin xucred begins with the version and effective uid, both uint32.
  if (bytes.length < 8) return false;
  final data = ByteData.sublistView(bytes);
  return data.getUint32(0, Endian.host) == 0 &&
      data.getUint32(4, Endian.host) == 0;
}

void verifyMacOSRuntime(api.RuntimeInfo runtime, UiLaunchConfig config) {
  if (runtime.instanceId != config.instanceId ||
      runtime.protocol != 'endlessnet-client-ipc' ||
      runtime.ipcVersion != 0 ||
      runtime.contractSha256 != config.contractSha256 ||
      runtime.build.platform != api.Platform.PLATFORM_MACOS) {
    throw const UiConfigurationFailure(UiConfigurationProblem.untrusted);
  }
}

// A socket is checked before HTTP/2 sees it. Any reconnect goes through
// discovery again, with an independent instance and contract check.
final class _MacConnector implements grpc.ClientTransportConnector {
  final _done = Completer<void>();
  Socket? _socket;
  bool _used = false;

  @override
  String get authority => 'endlessnet.local';
  @override
  Future<void> get done => _done.future;
  @override
  Future<ClientTransportConnection> connect() async {
    if (_used || _done.isCompleted) {
      throw const UiConfigurationFailure(UiConfigurationProblem.missing);
    }
    _used = true;
    try {
      final socket = await Socket.connect(
        InternetAddress(
          '$_directory/client.sock',
          type: InternetAddressType.unix,
        ),
        0,
        timeout: const Duration(seconds: 2),
      );
      _socket = socket;
      // SOL_LOCAL, LOCAL_PEERCRED on macOS.
      if (_done.isCompleted ||
          !macOSRootPeer(
            socket.getRawOption(RawSocketOption(0, 1, Uint8List(128))),
          )) {
        throw const UiConfigurationFailure(UiConfigurationProblem.untrusted);
      }
      unawaited(
        socket.done.then<void>(
          (_) {
            shutdown();
          },
          onError: (Object error) {
            shutdown();
          },
        ),
      );
      return ClientTransportConnection.viaSocket(socket);
    } catch (_) {
      shutdown();
      rethrow;
    }
  }

  @override
  void shutdown() {
    final socket = _socket;
    _socket = null;
    if (!_done.isCompleted) _done.complete();
    socket?.destroy();
  }
}

final class MacOSRuntimePlatform implements UiRuntimePlatform {
  @override
  Future<UiLaunchConfig> readConfig() async {
    if (!Platform.isMacOS) {
      throw const UiConfigurationFailure(
        UiConfigurationProblem.unsupportedPlatform,
      );
    }
    try {
      final file = File('$_directory/instance');
      if (await file.length() != 36) {
        throw const UiConfigurationFailure(UiConfigurationProblem.untrusted);
      }
      return UiLaunchConfig.macOS(await file.readAsString());
    } on FileSystemException {
      throw const UiConfigurationFailure(UiConfigurationProblem.missing);
    }
  }

  @override
  Future<UiClientConnection> connect(UiLaunchConfig config) async {
    final connector = _MacConnector();
    final channel = grpc.ClientTransportConnectorChannel(
      connector,
      options: const grpc.ChannelOptions(
        credentials: grpc.ChannelCredentials.insecure(),
        connectionTimeout: Duration(microseconds: 0x7fffffffffffffff),
      ),
    );
    Future<void> close() async {
      connector.shutdown();
      await channel.terminate();
    }

    try {
      final client = GrpcEnrollmentClient(
        api.ClientServiceClient(channel),
        maxFailureBytes: config.failureMaxBytes,
      );
      verifyMacOSRuntime(
        await client.runtimeInfo(const Duration(seconds: 3)),
        config,
      );
      final profile = await readActiveProfile(client, config);
      return UiClientConnection(
        client,
        close,
        profile: profile,
        connectivity: client,
      );
    } catch (_) {
      await close();
      rethrow;
    }
  }

  @override
  Future<UiCorrelationStorage> openStorage(UiLaunchConfig config) async {
    final home = Platform.environment['HOME'];
    if (home == null || !home.startsWith('/')) {
      throw const UiConfigurationFailure();
    }
    final dir = Directory('$home/Library/Application Support/EndlessNet');
    await dir.create(recursive: true);
    if (await FileSystemEntity.type(dir.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        (await Process.run('/bin/chmod', ['700', dir.path])).exitCode != 0) {
      throw const UiConfigurationFailure(UiConfigurationProblem.untrusted);
    }
    final journal = await openFileCorrelationStore(
      File('${dir.path}/correlation'),
      maxBytes: config.journalMaxBytes,
    );
    return UiCorrelationStorage(journal, journal.close);
  }

  @override
  Future<bool> openBrowser(Uri url) async {
    if (!Platform.isMacOS ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        url.toString().length > 8192) {
      return false;
    }
    try {
      final result = await Process.run('/usr/bin/open', [
        url.toString(),
      ]).timeout(const Duration(seconds: 10));
      return result.exitCode == 0;
    } on ProcessException {
      return false;
    } on TimeoutException {
      return false;
    }
  }
}
