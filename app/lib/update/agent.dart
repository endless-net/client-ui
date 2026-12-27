import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import 'releases.dart';

// Selection is UI-owned operation context, never a replacement for the producer
// status model. The adapter supplies a fresh, authenticated GetStatus response.
final class UpdateSelection {
  UpdateSelection._(
    this.instance,
    this.profile,
    this.account,
    this.policyRevision,
    this.tag,
  );

  factory UpdateSelection.fromStatus(api.Status status, String instance) {
    if (!status.hasMetadata() ||
        status.metadata.instanceId != instance ||
        status.metadata.revision.isZero) {
      throw const UpdateFailure();
    }
    // A redacted status can also lack both IDs. Only the explicit initial
    // state permits latest before the first profile exists.
    if (status.serviceState ==
            api.ServiceState.SERVICE_STATE_NEEDS_ENROLLMENT &&
        status.controlState == api.ControlState.CONTROL_STATE_NOT_REGISTERED) {
      if (status.activeProfileId.isNotEmpty ||
          status.accountId.isNotEmpty ||
          status.nodeId.isNotEmpty ||
          status.hasNetwork() ||
          status.hasSession() ||
          status.hasStoredState() ||
          status.hasWindowsUpdatePolicy()) {
        throw const UpdateFailure();
      }
      return UpdateSelection._(instance, '', '', 'pre-enrollment', '');
    }
    if (status.activeProfileId.isEmpty || status.accountId.isEmpty) {
      throw const UpdateFailure();
    }
    // The local owner snapshot carries the saved assignment. A rejected
    // network map must not prevent installing a client that can read it.
    if (!status.hasWindowsUpdatePolicy()) {
      return UpdateSelection._(
        instance,
        status.activeProfileId,
        status.accountId,
        'unassigned',
        '',
      );
    }
    final policy = status.windowsUpdatePolicy;
    if (policy.sourceRevision.isZero) throw const UpdateFailure();
    final tag = policy.targetTag;
    if (tag.isNotEmpty && tag != 'v${ReleaseVersion(tag).text}') {
      throw const UpdateFailure(UpdateFailureReason.invalidVersion);
    }
    return UpdateSelection._(
      instance,
      status.activeProfileId,
      status.accountId,
      policy.sourceRevision.toStringUnsigned(),
      tag,
    );
  }

  final String instance, profile, account, policyRevision, tag;
  ReleaseVersion? get target => tag.isEmpty ? null : ReleaseVersion(tag);

  // Only an opaque bounded context identifier crosses the SCM boundary.
  String get contextId => sha256
      .convert(
        utf8.encode(
          jsonEncode([instance, profile, account, policyRevision, tag]),
        ),
      )
      .toString();

  bool sameTarget(UpdateSelection other) => contextId == other.contextId;
}

enum AgentPhase {
  checking,
  current,
  available,
  installing,
  completed,
  restart,
  failed,
}

final class AgentObservation {
  const AgentObservation(this.phase, {this.version, this.failure});
  final AgentPhase phase;
  final String? version;
  final Map<String, Object?>? failure;
}

// No Flutter lifecycle, enrollment, dashboard, window state or MCP listener.
// The privileged worker owns installation, durable deduplication and retry
// budget. Closing this process must never cancel an accepted MSI transaction.
final class UpdateAgent {
  UpdateAgent({
    required this.source,
    required this.readSelection,
    required this.installedVersion,
    required this.requestInstall,
    required this.observe,
    this.recoverPending,
  });

  final ReleaseSource source;
  final Future<UpdateSelection> Function() readSelection;
  final Future<ReleaseVersion> Function() installedVersion;
  final Future<int> Function(WindowsRelease, UpdateSelection) requestInstall;
  final void Function(AgentObservation) observe;
  final Future<AgentObservation?> Function()? recoverPending;
  bool _busy = false, _closed = false;

  Future<void> check() async {
    if (_closed || _busy) return;
    _busy = true;
    var operation = 'recoverUpdateState';
    void show(
      AgentPhase phase, {
      String? version,
      Map<String, Object?>? failure,
    }) {
      if (!_closed) {
        observe(AgentObservation(phase, version: version, failure: failure));
      }
    }

    try {
      show(AgentPhase.checking);
      final recovery = await recoverPending?.call();
      if (_closed) return;
      if (recovery != null) {
        observe(recovery);
        return;
      }
      operation = 'readUpdateTarget';
      final selection = await readSelection();
      if (_closed) return;
      operation = 'lookupRelease';
      final release = await source.lookup(target: selection.target);
      if (_closed) return;
      // Enforce an exact target even when using a test/custom source adapter.
      if (selection.tag.isNotEmpty &&
          selection.tag != 'v${release.version.text}') {
        throw const UpdateFailure(UpdateFailureReason.versionMismatch);
      }
      operation = 'readInstalledVersion';
      final installed = await installedVersion();
      if (_closed) return;
      if (release.version.compareTo(installed) <= 0) {
        show(AgentPhase.current, version: installed.text);
        return;
      }
      operation = 'revalidateUpdateTarget';
      final latestSelection = await readSelection();
      if (_closed) return;
      if (!selection.sameTarget(latestSelection)) {
        show(AgentPhase.available);
        return;
      }
      operation = 'requestInstall';
      show(AgentPhase.installing, version: release.version.text);
      final code = await requestInstall(release, latestSelection);
      if (_closed) return;
      if (code == 0) {
        operation = 'verifyInstalledVersion';
        if ((await installedVersion()).compareTo(release.version) < 0) {
          throw const UpdateFailure(UpdateFailureReason.versionMismatch);
        }
        show(AgentPhase.completed, version: release.version.text);
      } else if (code == 3010 || code == 1641) {
        show(AgentPhase.restart, version: release.version.text);
      } else {
        throw UpdateFailure(UpdateFailureReason.processExit, code);
      }
    } catch (error) {
      show(AgentPhase.failed, failure: updateFailureDetails(operation, error));
    } finally {
      _busy = false;
    }
  }

  void close() {
    _closed = true;
    source.close();
  }
}
