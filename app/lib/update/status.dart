import 'dart:convert';

import 'releases.dart';
import 'worker_protocol.dart';

enum UpdateStatus {
  checking,
  current,
  available,
  installing,
  completed,
  restart,
  failed,
}

final class UpdateView {
  const UpdateView(this.status, {this.version, this.failure});
  final UpdateStatus status;
  final String? version;
  final Map<String, Object?>? failure;

  static UpdateView? observation(String? text, DateTime now) {
    if (text == null) return null;
    if (text.length > 65536) throw const UpdateFailure();
    final value = jsonDecode(text);
    if (value is! Map<String, dynamic> ||
        value['schema'] != 1 ||
        value['phase'] is! String ||
        value['observed_at'] is! String) {
      throw const UpdateFailure();
    }
    final status = UpdateStatus.values
        .where((s) => s.name == value['phase'])
        .single;
    final at = DateTime.parse(value['observed_at'] as String);
    if (now.difference(at) > const Duration(minutes: 2) ||
        at.difference(now) > const Duration(seconds: 5)) {
      return null;
    }
    final version = value['version'];
    if (version != null &&
        (version is! String || ReleaseVersion(version).text != version)) {
      throw const UpdateFailure();
    }
    Map<String, Object?>? failure;
    final details = value['failure'];
    if (details != null) {
      if (details is! Map<String, dynamic> ||
          details['operation'] is! String ||
          details['reason'] is! String ||
          !RegExp(r'^[a-zA-Z]{1,64}$')
              .hasMatch(details['operation'] as String) ||
          !RegExp(r'^[a-zA-Z]{1,64}$').hasMatch(details['reason'] as String) ||
          (details['code'] != null && details['code'] is! int)) {
        throw const UpdateFailure();
      }
      failure = {
        'operation': details['operation'],
        'reason': details['reason'],
        if (details['code'] != null) 'code': details['code'],
      };
    }
    return UpdateView(status, version: version as String?, failure: failure);
  }

  static UpdateView project({
    required ReleaseVersion installed,
    required WorkerReply? worker,
    required bool workerActive,
    required UpdateView? agent,
    String? bootId,
  }) {
    final rebootResolved =
        worker?.phase == 'restart' &&
        bootId != null &&
        bootId != worker?.bootId;
    if (workerActive && worker != null && worker.code == null) {
      return UpdateView(UpdateStatus.installing, version: worker.version);
    }
    if (worker?.phase == 'restart' &&
        (bootId == null || bootId == worker?.bootId)) {
      return UpdateView(UpdateStatus.restart, version: worker!.version);
    }
    if (rebootResolved) {
      if (installed.compareTo(ReleaseVersion(worker!.version)) < 0) {
        throw const UpdateFailure(UpdateFailureReason.versionMismatch);
      }
    }
    UpdateView workerFailure(WorkerReply reply) => UpdateView(
      UpdateStatus.failed,
      version: reply.version,
      failure: {
        'operation': 'runInstaller',
        'reason': reply.reason ?? 'processExit',
        if (reply.code != null) 'code': reply.code,
      },
    );
    if (agent != null) {
      if (worker?.phase == 'failed' &&
          agent.status == UpdateStatus.failed &&
          agent.failure?['operation'] == 'requestInstall') {
        return workerFailure(worker!);
      }
      if ((worker?.phase == 'completed' && worker?.code == 0 ||
              rebootResolved) &&
          (agent.status == UpdateStatus.installing ||
              rebootResolved && agent.status == UpdateStatus.restart) &&
          agent.version == worker?.version &&
          installed.compareTo(ReleaseVersion(worker!.version)) >= 0) {
        return UpdateView(UpdateStatus.completed, version: worker.version);
      }
      if (agent.status == UpdateStatus.completed &&
          (agent.version == null ||
              installed.compareTo(ReleaseVersion(agent.version!)) < 0)) {
        throw const UpdateFailure(UpdateFailureReason.versionMismatch);
      }
      return agent;
    }
    if (worker?.phase == 'failed') return workerFailure(worker!);
    if ((worker?.phase == 'completed' && worker?.code == 0 || rebootResolved) &&
        installed.compareTo(ReleaseVersion(worker!.version)) >= 0) {
      return UpdateView(UpdateStatus.completed, version: worker.version);
    }
    return const UpdateView(
      UpdateStatus.failed,
      failure: {'operation': 'readAgentState', 'reason': 'agentUnavailable'},
    );
  }
}
