import 'dart:async';
import 'dart:convert';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/update/agent.dart';
import 'package:endlessnet_client_ui/update/releases.dart';
import 'package:endlessnet_client_ui/update/worker_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

api.Status status({String tag = '', String revision = '4'}) => api.Status(
  metadata: api.SnapshotMetadata()
    ..mergeFromProto3Json({'instanceId': 'instance', 'revision': '42'}),
  activeProfileId: 'profile',
  accountId: 'account',
  windowsUpdatePolicy: api.WindowsUpdatePolicy()
    ..mergeFromProto3Json({'sourceRevision': revision, 'targetTag': tag}),
);

UpdateSelection selection(api.Status status) =>
    UpdateSelection.fromStatus(status, 'instance');

final class Source implements ReleaseSource {
  Future<WindowsRelease> Function(ReleaseVersion?) lookupRelease = (_) async =>
      WindowsRelease(ReleaseVersion('0.2.0'));
  int calls = 0;
  bool closed = false;
  @override
  Future<WindowsRelease> lookup({ReleaseVersion? target}) {
    calls++;
    return lookupRelease(target);
  }

  @override
  void close() => closed = true;
}

final class Fixture {
  Fixture() {
    agent = UpdateAgent(
      source: source,
      readSelection: () async {
        reads++;
        return read();
      },
      installedVersion: () async => ReleaseVersion(installed),
      requestInstall: (release, target) async {
        requests++;
        requested = target;
        return install(release);
      },
      observe: observations.add,
      recoverPending: () async => recovery?.call(),
    );
  }
  final source = Source();
  final observations = <AgentObservation>[];
  late final UpdateAgent agent;
  FutureOr<UpdateSelection> Function() read = () => selection(status());
  String installed = '0.1.0';
  late Future<int> Function(WindowsRelease) install = (release) async {
    installed = release.version.text;
    return 0;
  };
  int requests = 0, reads = 0;
  UpdateSelection? requested;
  FutureOr<AgentObservation?> Function()? recovery;
  AgentObservation get last => observations.last;
}

api.Status beforeEnrollment() => api.Status(
  metadata: status().metadata,
  serviceState: api.ServiceState.SERVICE_STATE_NEEDS_ENROLLMENT,
  controlState: api.ControlState.CONTROL_STATE_NOT_REGISTERED,
);

void main() {
  test('fresh install updates to latest stable before enrollment', () async {
    final f = Fixture()..read = () => selection(beforeEnrollment());
    f.source.lookupRelease = (target) async {
      expect(target, isNull);
      return WindowsRelease(ReleaseVersion('0.2.0'));
    };
    await f.agent.check();
    expect(f.reads, 2);
    expect(f.requests, 1);
    expect(f.last.phase, AgentPhase.completed);
  });

  test('missing or contradictory initial status cannot select latest', () {
    for (final change in <void Function(api.Status)>[
      (s) => s.clearMetadata(),
      (s) => s.metadata.clearRevision(),
      (s) => s.metadata.instanceId = 'other',
      (s) => s.clearServiceState(),
      (s) => s.clearControlState(),
      (s) => s.controlState = api.ControlState.CONTROL_STATE_REGISTERED,
      (s) => s.activeProfileId = 'new',
      (s) => s
        ..activeProfileId = 'new'
        ..accountId = 'account',
      (s) => s.accountId = 'account',
      (s) => s.nodeId = 'node',
      (s) => s.ensureNetwork(),
      (s) => s.ensureSession(),
      (s) => s.ensureStoredState(),
      (s) => s.windowsUpdatePolicy = status().windowsUpdatePolicy,
    ]) {
      final value = beforeEnrollment();
      change(value);
      expect(() => selection(value), throwsA(isA<UpdateFailure>()));
    }
  });

  test(
    'first profile cancels initial offer even for the same version',
    () async {
      final f = Fixture()..read = () => selection(beforeEnrollment());
      f.source.lookupRelease = (_) async {
        f.read = () => selection(status()..clearWindowsUpdatePolicy());
        return WindowsRelease(ReleaseVersion('0.2.0'));
      };
      await f.agent.check();
      expect(f.last.phase, AgentPhase.available);
      expect(f.requests, 0);
      await f.agent.check();
      expect(f.requests, 1);
    },
  );

  test('lost worker outcome is recovered before current-version shortcut or new lookup', () async {
    final f = Fixture()..installed = '0.2.0';
    f.recovery = () =>
        const AgentObservation(AgentPhase.installing, version: '0.2.0');
    await f.agent.check();
    expect(f.source.calls, 0);
    expect(f.reads, 0);
    expect(f.requests, 0);
    expect(f.last.phase, AgentPhase.installing);
    f.recovery = () => null;
    await f.agent.check();
    expect(f.last.phase, AgentPhase.current);
    expect(f.requests, 0);
  });

  test(
    'recovery failure remains observable and never starts another MSI',
    () async {
      final f = Fixture();
      f.recovery = () =>
          throw const UpdateFailure(UpdateFailureReason.processExit, 5);
      await f.agent.check();
      expect(f.last.failure!['operation'], 'recoverUpdateState');
      expect(f.source.calls, 0);
      expect(f.requests, 0);
    },
  );

  test(
    'worker confirmation revalidates the target after package download',
    () async {
      final initial = selection(beforeEnrollment());
      final operation = 'a' * 32, context = initial.contextId;
      WorkerReply reply(String phase, [int? code]) => WorkerReply.decode(
        jsonEncode({
          'schema': 1,
          'operation': operation,
          'context': context,
          'version': '0.2.0',
          'phase': phase,
          'exit_code': code,
        }),
      )!;
      for (final stillCurrent in [true, false]) {
        var tick = 0, confirmations = 0, revalidations = 0;
        final replies = [
          reply('installing'),
          reply('awaitingConfirmation'),
          reply('awaitingConfirmation'),
          reply('completed', 0),
        ];
        final result = awaitWorkerInstallation(
          operation: operation,
          version: '0.2.0',
          context: context,
          readReply: () async => replies[tick],
          targetStillCurrent: () async {
            revalidations++;
            final current = stillCurrent ? beforeEnrollment() : status();
            return initial.sameTarget(selection(current));
          },
          confirm: () async {
            confirmations++;
          },
          elapsed: () => Duration(seconds: tick),
          wait: () async {
            tick++;
          },
        );
        if (stillCurrent) {
          expect(await result, 0);
          expect(confirmations, 1);
        } else {
          await expectLater(result, throwsA(isA<UpdateFailure>()));
          expect(confirmations, 0);
        }
        expect(revalidations, 1);
      }
    },
  );

  test(
    'worker monitor rejects mismatched context and bounds unaccepted requests',
    () async {
      final operation = 'a' * 32, context = 'b' * 64;
      final foreign = WorkerReply.decode(
        jsonEncode({
          'schema': 1,
          'operation': operation,
          'context': 'c' * 64,
          'version': '0.2.0',
          'phase': 'awaitingConfirmation',
          'exit_code': null,
        }),
      );
      for (final reply in [foreign, null]) {
        var tick = 0;
        await expectLater(
          awaitWorkerInstallation(
            operation: operation,
            version: '0.2.0',
            context: context,
            readReply: () async => reply,
            targetStillCurrent: () async =>
                throw StateError('must not validate'),
            confirm: () async => throw StateError('must not confirm'),
            elapsed: () => Duration(seconds: tick),
            wait: () async {
              tick++;
            },
          ),
          throwsA(isA<UpdateFailure>()),
        );
      }
      expect(
        () => WorkerReply.decode('{"schema":1}'),
        throwsA(isA<UpdateFailure>()),
      );
      expect(WorkerReply.decode('null'), isNull);
    },
  );

  test(
    'lost worker response times out without cancelling accepted MSI',
    () async {
      final operation = 'a' * 32, context = 'b' * 64;
      final reply = WorkerReply.decode(
        jsonEncode({
          'schema': 1,
          'operation': operation,
          'context': context,
          'version': '0.2.0',
          'phase': 'installing',
          'exit_code': null,
        }),
      );
      var tick = 0;
      await expectLater(
        awaitWorkerInstallation(
          operation: operation,
          version: '0.2.0',
          context: context,
          readReply: () async => reply,
          targetStillCurrent: () async => false,
          confirm: () async => throw StateError('must not confirm'),
          elapsed: () => Duration(minutes: tick),
          wait: () async {
            tick++;
          },
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(tick, 20);
    },
  );

  test('incomplete owner or malformed policy cannot select latest', () {
    final mutations = <void Function(api.Status)>[
      (s) => s.clearMetadata(),
      (s) => s.metadata.instanceId = 'other',
      (s) => s.metadata.clearRevision(),
      (s) => s.clearActiveProfileId(),
      (s) => s.clearAccountId(),
      (s) => s.windowsUpdatePolicy.clearSourceRevision(),
      (s) => s.windowsUpdatePolicy.targetTag = '0.2.0',
      (s) => s.windowsUpdatePolicy.targetTag = 'v1.0.0',
    ];
    for (final mutate in mutations) {
      final value = status();
      mutate(value);
      expect(() => selection(value), throwsA(isA<UpdateFailure>()));
    }
    expect(selection(status()).target, isNull);
    expect(selection(status(tag: 'v0.2.0')).target!.text, '0.2.0');
  });

  test('snapshot revision changes do not change signed policy context', () {
    final first = selection(status());
    final second = status()..metadata.mergeFromProto3Json({'revision': '43'});
    expect(first.sameTarget(selection(second)), isTrue);
    expect(first.contextId, matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(first.sameTarget(selection(status(revision: '5'))), isFalse);
  });

  test('local owner can update without a tunnel or an accepted map', () async {
    for (final state in [
      api.ServiceState.SERVICE_STATE_DISCONNECTED,
      api.ServiceState.SERVICE_STATE_ERROR,
      api.ServiceState.SERVICE_STATE_RECOVERING,
    ]) {
      final value = status()
        ..clearWindowsUpdatePolicy()
        ..serviceState = state
        ..controlState = api.ControlState.CONTROL_STATE_REGISTERED;
      final f = Fixture()..read = () => selection(value);
      f.source.lookupRelease = (target) async {
        expect(target, isNull);
        value.apiLink = api.LinkObservation(
          state: api.LinkState.LINK_STATE_RECONNECTING,
        );
        value.metadata.mergeFromProto3Json({'revision': '44'});
        return WindowsRelease(ReleaseVersion('0.2.0'));
      };
      await f.agent.check();
      expect(f.reads, 2);
      expect(f.requests, 1);
      expect(f.last.phase, AgentPhase.completed);
    }
  });

  test('an assignment appearing offline cancels the latest offer', () async {
    final value = status()..clearWindowsUpdatePolicy();
    final f = Fixture()..read = () => selection(value);
    f.source.lookupRelease = (_) async {
      value.windowsUpdatePolicy = status(tag: 'v0.2.0').windowsUpdatePolicy;
      return WindowsRelease(ReleaseVersion('0.2.0'));
    };
    await f.agent.check();
    expect(f.requests, 0);
    expect(f.last.phase, AgentPhase.available);
    expect(selection(value).target!.text, '0.2.0');
  });

  test('unassigned needs complete owner metadata and no malformed policy', () {
    final value = status()..clearWindowsUpdatePolicy();
    expect(selection(value).sameTarget(selection(status())), isFalse);
    for (final mutate in <void Function(api.Status)>[
      (s) => s.clearMetadata(),
      (s) => s.metadata.clearRevision(),
      (s) => s.metadata.instanceId = 'other',
      (s) => s.clearActiveProfileId(),
      (s) => s.clearAccountId(),
      (s) => s.windowsUpdatePolicy = api.WindowsUpdatePolicy(),
    ]) {
      final changed = value.deepCopy();
      mutate(changed);
      expect(() => selection(changed), throwsA(isA<UpdateFailure>()));
    }
  });

  test('headless check installs without a window or user action', () async {
    final f = Fixture();
    await f.agent.check();
    expect(f.reads, 2);
    expect(f.requests, 1);
    expect(f.requested!.contextId, selection(status()).contextId);
    expect(f.last.phase, AgentPhase.completed);
    expect(f.installed, '0.2.0');
  });

  test('same and older releases do not request an installer', () async {
    for (final installed in ['0.2.0', '0.3.0']) {
      final f = Fixture()..installed = installed;
      await f.agent.check();
      expect(f.requests, 0);
      expect(f.last.phase, AgentPhase.current);
    }
  });

  test(
    'release lookup uses exact stable target and rejects mismatch',
    () async {
      final f = Fixture()..read = () => selection(status(tag: 'v0.3.0'));
      f.source.lookupRelease = (target) async {
        expect(target!.text, '0.3.0');
        return WindowsRelease(ReleaseVersion('0.2.0'));
      };
      await f.agent.check();
      expect(f.requests, 0);
      expect(f.last.phase, AgentPhase.failed);
      expect(f.last.failure!['reason'], 'versionMismatch');
    },
  );

  test('profile, account, instance or policy change discards offer', () async {
    final mutations = <void Function(api.Status)>[
      (s) => s.activeProfileId = 'another-profile',
      (s) => s.accountId = 'another-account',
      (s) => s.windowsUpdatePolicy.targetTag = 'v0.3.0',
      (s) => s.windowsUpdatePolicy.mergeFromProto3Json({'sourceRevision': '5'}),
    ];
    for (final mutate in mutations) {
      final f = Fixture();
      final changed = status();
      mutate(changed);
      f.source.lookupRelease = (_) async {
        f.read = () => selection(changed);
        return WindowsRelease(ReleaseVersion('0.2.0'));
      };
      await f.agent.check();
      expect(f.requests, 0);
      expect(f.last.phase, AgentPhase.available);
    }
    final f = Fixture();
    f.source.lookupRelease = (_) async {
      f.read = () => selection(status()..metadata.instanceId = 'other');
      return WindowsRelease(ReleaseVersion('0.2.0'));
    };
    await f.agent.check();
    expect(f.requests, 0);
    expect(f.last.phase, AgentPhase.failed);
  });

  test('failed IPC cannot install and next tick can recover', () async {
    final f = Fixture()..read = () => throw const UpdateFailure();
    await f.agent.check();
    expect(f.source.calls, 0);
    expect(f.requests, 0);
    expect(f.last.failure!['operation'], 'readUpdateTarget');
    f.read = () => selection(status());
    await f.agent.check();
    expect(f.last.phase, AgentPhase.completed);
  });

  test(
    'losing IPC after release lookup does not send an install request',
    () async {
      final f = Fixture();
      f.source.lookupRelease = (_) async {
        f.read = () => throw const UpdateFailure();
        return WindowsRelease(ReleaseVersion('0.2.0'));
      };
      await f.agent.check();
      expect(f.requests, 0);
      expect(f.last.failure!['operation'], 'revalidateUpdateTarget');
    },
  );

  test('overlapping ticks cannot submit parallel installer requests', () async {
    final f = Fixture();
    final installed = Completer<int>();
    final requested = Completer<void>();
    f.install = (_) {
      requested.complete();
      return installed.future;
    };
    final first = f.agent.check();
    await requested.future;
    await f.agent.check();
    expect(f.requests, 1);
    f.installed = '0.2.0';
    installed.complete(0);
    await first;
    expect(f.last.phase, AgentPhase.completed);
  });

  test('shutdown during lookup prevents new installation', () async {
    final f = Fixture();
    final pending = Completer<WindowsRelease>();
    f.source.lookupRelease = (_) => pending.future;
    final checking = f.agent.check();
    await Future<void>.delayed(Duration.zero);
    f.agent.close();
    pending.complete(WindowsRelease(ReleaseVersion('0.2.0')));
    await checking;
    expect(f.source.closed, isTrue);
    expect(f.requests, 0);
  });

  test('shutdown does not cancel accepted installation', () async {
    final f = Fixture();
    final pending = Completer<int>();
    final requested = Completer<void>();
    f.install = (_) {
      requested.complete();
      return pending.future;
    };
    final checking = f.agent.check();
    await requested.future;
    f.agent.close();
    pending.complete(0);
    await checking;
    expect(f.requests, 1);
  });

  test(
    'success requires installed version; reboot and failure remain factual',
    () async {
      final f = Fixture()..install = (_) async => 0;
      await f.agent.check();
      expect(f.last.phase, AgentPhase.failed);
      expect(f.last.failure!['operation'], 'verifyInstalledVersion');
      for (final code in [3010, 1641, 1603]) {
        final f = Fixture()..install = (_) async => code;
        await f.agent.check();
        expect(
          f.last.phase,
          code == 1603 ? AgentPhase.failed : AgentPhase.restart,
        );
      }
    },
  );
}
