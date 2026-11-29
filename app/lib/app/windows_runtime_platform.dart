import 'dart:io';

import 'package:endlessnet_client_api/client_api.dart' as api;

import '../client/call_failure.dart';
import '../client/enrollment_client.dart';

import '../client/windows_correlation_store.dart';
import '../client/windows_pipe.dart';
import 'launch_config.dart';
import 'session.dart';
import 'windows_config_reader.dart';
import 'windows_user_services.dart';

final class WindowsUiRuntimePlatform implements UiRuntimePlatform {
  WindowsUiRuntimePlatform(List<String> arguments)
    : _arguments = List.unmodifiable(arguments),
      _libraryPath = File(Platform.resolvedExecutable).parent.uri
          .resolve('endlessnet_windows_pipe.dll')
          .toFilePath();
  final List<String> _arguments;
  final String _libraryPath;

  Future<(File, void Function())> openRecoveryLog() async {
    final directory = await WindowsUserStateDirectory.open(
      _libraryPath,
      recoveryLog: true,
    );
    return (directory.file, directory.close);
  }

  @override
  Future<UiLaunchConfig> readConfig() async {
    if (!Platform.isWindows) {
      throw const UiConfigurationFailure(
        UiConfigurationProblem.unsupportedPlatform,
      );
    }
    if (_arguments.isEmpty) {
      try {
        return await readInstalledWindowsLaunchConfig(_libraryPath);
      } on UiConfigurationFailure {
        rethrow;
      } catch (_) {
        throw const UiConfigurationFailure(
          UiConfigurationProblem.componentUnavailable,
        );
      }
    }
    if ((_arguments.length != 2 && _arguments.length != 4) ||
        _arguments.first != '--config' ||
        _arguments[1].isEmpty ||
        (_arguments.length == 4 &&
            (_arguments[2] != '--runtime-instance' || _arguments[3].isEmpty))) {
      throw const UiConfigurationFailure();
    }
    return readWindowsLaunchConfig(
      _arguments[1],
      _libraryPath,
      runtimeInstancePath: _arguments.length == 4 ? _arguments[3] : null,
    );
  }

  @override
  Future<UiClientConnection> connect(UiLaunchConfig config) async {
    final connection = await connectWindowsEnrollment(
      config: config.pipe,
      expectedContractSha256: config.contractSha256,
      maxFailureBytes: config.failureMaxBytes,
    );
    try {
      final profile = await readActiveProfile(connection.client, config);
      return UiClientConnection(
        connection.client,
        connection.close,
        profile: profile,
        connectivity: connection.client,
        pipeProblem: () => connection.pipeProblem,
      );
    } catch (_) {
      await connection.close();
      rethrow;
    }
  }

  @override
  Future<UiCorrelationStorage> openStorage(UiLaunchConfig config) async {
    final directory = await WindowsUserStateDirectory.open(_libraryPath);
    try {
      final journal = await openWindowsCorrelationStore(
        directory.file,
        maxBytes: config.journalMaxBytes,
        initializeCreatedEmpty: directory.createdEmpty,
      );
      return UiCorrelationStorage(journal, () async {
        try {
          await journal.close();
        } finally {
          directory.close();
        }
      });
    } catch (_) {
      directory.close();
      rethrow;
    }
  }

  @override
  Future<bool> openBrowser(Uri url) => openWindowsBrowser(url, _libraryPath);
}

Future<api.Profile> readActiveProfile(
  EnrollmentClient client,
  UiLaunchConfig config,
) async {
  final status = await client
      .status(config.rpcTimeout)
      .timeout(config.rpcTimeout);
  if (status.metadata.instanceId != config.pipe.instanceId ||
      status.metadata.revision.isZero) {
    throw ClientCallFailure.protocol();
  }
  final id = status.activeProfileId;
  if (id.isNotEmpty) {
    final page = await client
        .profiles(
          api.ListProfilesRequest(page: api.PageRequest(pageSize: 1)),
          config.rpcTimeout,
        )
        .timeout(config.rpcTimeout);
    final matches = page.profiles;
    if (page.page.metadata.instanceId != status.metadata.instanceId ||
        BigInt.parse(page.page.metadata.revision.toStringUnsigned()) <
            BigInt.parse(status.metadata.revision.toStringUnsigned()) ||
        page.activeProfileId != id ||
        matches.length != 1 ||
        !matches.single.active ||
        matches.single.id != id ||
        matches.single.controlOrigin != config.controlOrigin) {
      throw ClientCallFailure.protocol();
    }
  }
  return api.Profile(id: id, controlOrigin: config.controlOrigin);
}
