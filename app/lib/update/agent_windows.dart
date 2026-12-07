import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import '../app/windows_config_reader.dart';
import '../app/launch_config.dart';
import '../client/windows_pipe.dart';
import 'agent.dart';
import 'releases.dart';
import 'worker_protocol.dart';
import 'status.dart';

final class WindowsUpdateAgentRuntime {
  WindowsUpdateAgentRuntime(this.directory);
  final String directory;
  String get library => '$directory\\endlessnet_windows_pipe.dll';
  String get script => '$directory\\install-update.ps1';
  Future<String>? _boot;

  Future<String> bootId() async {
    Future<String> load() async {
      final result = await _invoke([
        '-Mode',
        'Boot',
      ], const Duration(seconds: 30));
      if (result.exitCode != 0) {
        throw UpdateFailure(UpdateFailureReason.processExit, result.exitCode);
      }
      final value = (result.stdout as String).trim();
      if (DateTime.tryParse(value) == null) throw const UpdateFailure();
      return value;
    }

    try {
      return await (_boot ??= load());
    } catch (_) {
      _boot = null;
      rethrow;
    }
  }

  bool get workerActive =>
      DynamicLibrary.open(library)
          .lookupFunction<Int32 Function(), int Function()>(
            'en_update_worker_active',
          )() !=
      0;

  Future<AgentObservation?> recoverPending() async {
    final previous = await readReply();
    if (previous == null || !previous.needsRecovery) return null;
    if (!workerActive) {
      // Recovery can only reconcile this protected operation and restore UI.
      // It cannot download/install or authorize a historical target again.
      final response = await _invoke([
        '-Mode',
        'Recover',
        '-Version',
        previous.version,
        '-Operation',
        previous.operation,
        '-Context',
        previous.context,
      ], const Duration(seconds: 30));
      if (response.exitCode != 0) {
        throw UpdateFailure(UpdateFailureReason.processExit, response.exitCode);
      }
    }
    return AgentObservation(AgentPhase.installing, version: previous.version);
  }

  // Owner diagnostics only. The privileged worker never reads this file as
  // authority for an installation, target or retry budget.
  void writeObservation(AgentObservation observation) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) return;
    final file = File('$local\\EndlessNet\\Client\\updates\\agent-status.json');
    try {
      file.parent.createSync(recursive: true);
      final pending = File('${file.path}.pending');
      pending.writeAsStringSync(
        jsonEncode({
          'schema': 1,
          'phase': observation.phase.name,
          'version': observation.version,
          'failure': observation.failure,
          'observed_at': DateTime.now().toUtc().toIso8601String(),
        }),
        flush: true,
      );
      pending.renameSync(file.path);
    } on FileSystemException {
      // Failure to save an owner diagnostic cannot cancel a SYSTEM operation.
      stderr.writeln('Cannot save update agent observation');
    }
  }

  Future<UpdateSelection> readSelection() async {
    final config = await readInstalledWindowsLaunchConfig(library);
    final connection = await connectWindowsEnrollment(
      config: config.pipe,
      expectedContractSha256: config.contractSha256,
      maxFailureBytes: config.failureMaxBytes,
    );
    try {
      final status = await connection.client
          .status(config.rpcTimeout)
          .timeout(config.rpcTimeout);
      return UpdateSelection.fromStatus(status, config.pipe.instanceId);
    } finally {
      await connection.close();
    }
  }

  Future<ProcessResult> _invoke(
    List<String> arguments,
    Duration timeout,
  ) => Process.run(
    '${Platform.environment['SystemRoot']}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe',
    [
      '-NoLogo',
      '-NoProfile',
      '-NonInteractive',
      '-ExecutionPolicy',
      'RemoteSigned',
      '-File',
      script,
      ...arguments,
    ],
  ).timeout(timeout);

  Future<ReleaseVersion> installedVersion() async {
    final result = await _invoke([
      '-Mode',
      'Info',
    ], const Duration(seconds: 30));
    if (result.exitCode != 0) {
      throw UpdateFailure(UpdateFailureReason.processExit, result.exitCode);
    }
    return ReleaseVersion((result.stdout as String).trim());
  }

  Future<int> requestInstall(
    WindowsRelease release,
    UpdateSelection selection,
  ) async {
    final result = await _invoke([
      '-Mode',
      'Request',
      '-Version',
      release.version.text,
      '-Context',
      selection.contextId,
    ], const Duration(seconds: 30));
    if (result.exitCode != 0) {
      throw UpdateFailure(UpdateFailureReason.processExit, result.exitCode);
    }
    final operation = (result.stdout as String).trim();
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(operation)) {
      throw const UpdateFailure();
    }
    final clock = Stopwatch()..start();
    return awaitWorkerInstallation(
      operation: operation,
      version: release.version.text,
      context: selection.contextId,
      readReply: readReply,
      targetStillCurrent: () async =>
          selection.sameTarget(await readSelection()),
      confirm: () async {
        final response = await _invoke([
          '-Mode',
          'Confirm',
          '-Version',
          release.version.text,
          '-Operation',
          operation,
          '-Context',
          selection.contextId,
        ], const Duration(seconds: 30));
        if (response.exitCode != 0) {
          throw UpdateFailure(
            UpdateFailureReason.processExit,
            response.exitCode,
          );
        }
      },
      elapsed: () => clock.elapsed,
      wait: () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
  }

  Future<WorkerReply?> readReply() async {
    final directory = await readWindowsProgramDataDirectory(library);
    try {
      final bytes = await readWindowsAdminFile(
        '$directory\\EndlessNet\\Client\\updates\\status.json',
        library,
      );
      return WorkerReply.decode(utf8.decode(bytes));
    } on UiConfigurationFailure catch (error) {
      if (error.problem == UiConfigurationProblem.missing) return null;
      rethrow;
    }
  }

  Future<UpdateView> readView(ReleaseVersion installed) async {
    final worker = await readReply();
    final active = workerActive;
    String? observation;
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null && local.isNotEmpty) {
      final file = File(
        '$local\\EndlessNet\\Client\\updates\\agent-status.json',
      );
      if (await file.exists()) {
        final handle = await file.open();
        try {
          final bytes = await handle.read(65537);
          if (bytes.length > 65536) throw const UpdateFailure();
          observation = utf8.decode(bytes);
        } finally {
          await handle.close();
        }
      }
    }
    return UpdateView.project(
      installed: installed,
      worker: worker,
      workerActive: active,
      agent: UpdateView.observation(observation, DateTime.now().toUtc()),
      bootId: worker?.phase == 'restart' ? await bootId() : null,
    );
  }
}
