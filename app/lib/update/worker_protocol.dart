import 'dart:async';
import 'dart:convert';

import 'releases.dart';

final class WorkerReply {
  WorkerReply._(
    this.operation,
    this.version,
    this.context,
    this.phase,
    this.code,
    this.reason,
    this.launchPending,
    this.bootId,
  );
  final String operation, version, context, phase;
  final int? code;
  final String? reason;
  final bool launchPending;
  final String? bootId;
  bool get needsRecovery => code == null || launchPending;

  static WorkerReply? decode(String text) {
    if (text.length > 65536) throw const UpdateFailure();
    final value = jsonDecode(text);
    if (value == null) return null;
    if (value is! Map<String, dynamic> ||
        value['schema'] != 1 ||
        value['operation'] is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(value['operation'] as String) ||
        value['version'] is! String ||
        value['context'] is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(value['context'] as String) ||
        !const {
          'checking',
          'installing',
          'awaitingConfirmation',
          'completed',
          'restart',
          'failed',
        }.contains(value['phase']) ||
        (value['exit_code'] != null && value['exit_code'] is! int) ||
        (value['ui_launch_pending'] != null &&
            value['ui_launch_pending'] is! bool) ||
        (value['boot_id'] != null && value['boot_id'] is! String) ||
        (value['boot_id'] is String &&
            DateTime.tryParse(value['boot_id'] as String) == null) ||
        (value['phase'] == 'restart' && value['boot_id'] == null) ||
        (value['reason'] != null &&
            (value['reason'] is! String ||
                !RegExp(r'^[a-zA-Z]{1,64}$')
                    .hasMatch(value['reason'] as String)))) {
      throw const UpdateFailure();
    }
    final version = ReleaseVersion(value['version'] as String);
    if (version.text != value['version']) throw const UpdateFailure();
    return WorkerReply._(
      value['operation'] as String,
      version.text,
      value['context'] as String,
      value['phase'] as String,
      value['exit_code'] as int?,
      value['reason'] as String?,
      value['ui_launch_pending'] == true,
      value['boot_id'] as String?,
    );
  }
}

// Revalidate after the privileged worker has downloaded and verified the MSI,
// immediately before it is allowed to replace any installed files.
Future<int> awaitWorkerInstallation({
  required String operation,
  required String version,
  required String context,
  required Future<WorkerReply?> Function() readReply,
  required Future<bool> Function() targetStillCurrent,
  required Future<void> Function() confirm,
  required Duration Function() elapsed,
  required Future<void> Function() wait,
}) async {
  var accepted = false, confirmed = false;
  while (elapsed() < const Duration(minutes: 20)) {
    final reply = await readReply();
    if (reply != null && reply.operation == operation) {
      if (reply.context != context || reply.version != version) {
        throw const UpdateFailure(UpdateFailureReason.versionMismatch);
      }
      accepted = true;
      if (reply.code != null) return reply.code!;
      if (reply.phase == 'awaitingConfirmation' && !confirmed) {
        if (!await targetStillCurrent()) {
          throw const UpdateFailure(UpdateFailureReason.versionMismatch);
        }
        await confirm();
        confirmed = true;
      }
    }
    if (!accepted && elapsed() > const Duration(seconds: 10)) {
      throw const UpdateFailure(UpdateFailureReason.processExit);
    }
    await wait();
  }
  // The worker retains its lock and owns any accepted MSI after this timeout.
  throw TimeoutException('Update operation');
}
