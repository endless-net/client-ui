import '../mcp/protocol.dart' show recordUiFailure;

import 'dart:async';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/foundation.dart';

import '../client/call_failure.dart';
import '../client/connectivity_client.dart';
import '../client/remote_access_client.dart';

enum _DnsValidation { invalidFailureState, invalidApplicationState }

enum ConnectivityLink { detached, loading, available, unavailable, mismatch }

enum ConnectivityReadStage { runtimeInfo, status }

enum ConnectivityReadProblem {
  timeout,
  rpc,
  runtimeMismatch,
  missingMetadata,
  wrongInstance,
  invalidRevision,
  staleRevision,
  wrongProfile,
  unknown,
}

typedef ConnectivityReadFailure = ({
  ConnectivityReadStage stage,
  ConnectivityReadProblem problem,
  int? rpcCode,
});

final class ConnectivityController extends ChangeNotifier {
  ConnectivityController({
    required this._client,
    required String expectedContractSha256,
    required String expectedInstanceId,
    required Duration readTimeout,
  }) : _digest = expectedContractSha256,
       _instance = expectedInstanceId,
       _timeout = readTimeout {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(_digest) ||
        _digest == '0' * 64 ||
        _instance.isEmpty ||
        _timeout <= Duration.zero ||
        _timeout > const Duration(seconds: 30)) {
      throw ArgumentError('Invalid connectivity configuration');
    }
  }

  final ConnectivityClient _client;
  final String _digest, _instance;
  final Duration _timeout;
  StreamSubscription<api.WatchEventsResponse>? _subscription;
  Completer<void>? _firstSnapshot;
  api.Profile? _profile;
  api.RuntimeInfo? _runtime;
  api.Status? _snapshot;
  api.Failure? _failure;
  Timer? _timer;
  var _epoch = 0;
  var _readVersion = 0;
  var _disposed = false;
  var _mutating = false;
  var _fresh = false;
  var _uncertain = false;
  var _hadDeviceContext = false;
  var _link = ConnectivityLink.detached;
  ConnectivityReadFailure? _readFailure;

  ConnectivityLink get link => _link;
  ConnectivityReadFailure? get readFailure => _readFailure;
  bool get busy => _mutating || _link == ConnectivityLink.loading;
  bool get fresh => _fresh && !_mutating;
  Set<api.RemoteAccessProtocol> get remoteProtocols =>
      availableRemoteProtocols(fresh ? _runtime : null);
  bool get uncertain => _uncertain;
  bool get hasDeviceContext => _hadDeviceContext;
  String? get serviceVersion => fresh ? _runtime?.build.version : null;
  api.Status? get snapshot => _snapshot == null
      ? null
      : api.Status.fromBuffer(_snapshot!.writeToBuffer());
  api.Failure? get failure => _failure == null
      ? null
      : api.Failure.fromBuffer(_failure!.writeToBuffer());
  api.Restriction? get restriction {
    final capabilities = _runtime?.capabilities
        .where((v) => v.capability == api.Capability.CAPABILITY_CONNECTION)
        .toList();
    if (capabilities == null || capabilities.length != 1) return null;
    return api.Restriction.fromBuffer(
      capabilities.single.restriction.writeToBuffer(),
    );
  }

  var _dnsRead = 0;
  bool dnsLoading = false;
  bool dnsUnavailable = false;
  api.DnsDiagnostics? _dns;
  api.DnsDiagnostics? get dns => _dns == null
      ? null
      : api.DnsDiagnostics.fromBuffer(_dns!.writeToBuffer());
  bool get canReadDNS =>
      fresh &&
      _client is DiagnosticsClient &&
      _runtime?.callerAccess == api.Access.ACCESS_OWNER &&
      _snapshot?.activeProfileId == _profile?.id &&
      (_snapshot?.accountId.isNotEmpty ?? false) &&
      (_snapshot?.network.id.isNotEmpty ?? false) &&
      (_snapshot?.nodeId.isNotEmpty ?? false);

  void _clearDNS() {
    _dnsRead++;
    dnsLoading = false;
    dnsUnavailable = false;
    _dns = null;
  }

  void _validateDNSResult(api.DnsApplication result, api.Status current) {
    if (result.nodeId != current.nodeId ||
        result.accountId != current.accountId ||
        result.networkId != current.network.id) {
      throw ConnectivityReadProblem.wrongProfile;
    }
    final target = BigInt.parse(result.targetMapRevision.toStringUnsigned());
    final applied = BigInt.parse(
      result.lastAppliedMapRevision.toStringUnsigned(),
    );
    if (target == BigInt.zero ||
        (result.hasLastAppliedMapRevision() &&
            (applied == BigInt.zero || applied > target))) {
      throw ConnectivityReadProblem.invalidRevision;
    }
    final failed = result.state == api.DnsApplyState.DNS_APPLY_STATE_FAILED;
    if (failed !=
        (result.failure != api.DnsApplyFailure.DNS_APPLY_FAILURE_UNSPECIFIED)) {
      throw _DnsValidation.invalidFailureState;
    }
    final valid = switch (result.state) {
      api.DnsApplyState.DNS_APPLY_STATE_APPLIED =>
        result.hasLastAppliedMapRevision() && applied == target,
      api.DnsApplyState.DNS_APPLY_STATE_WITHDRAWN =>
        !result.hasLastAppliedMapRevision(),
      api.DnsApplyState.DNS_APPLY_STATE_PENDING ||
      api.DnsApplyState.DNS_APPLY_STATE_FAILED => true,
      _ => false,
    };
    if (!valid) throw _DnsValidation.invalidApplicationState;
  }

  Future<void> readDNS() async {
    if (!canReadDNS || dnsLoading) return;
    final token = ++_dnsRead;
    final profile = _profile!.id;
    dnsLoading = true;
    dnsUnavailable = false;
    _dns = null;
    _emit();
    try {
      final reply = await (_client as DiagnosticsClient)
          .diagnostics(profile, _timeout)
          .timeout(_timeout);
      if (_disposed || token != _dnsRead || !canReadDNS) return;
      final current = _snapshot!;
      final observed = reply.status;
      final application = reply.dns.application;
      if (!reply.hasMetadata()) throw ConnectivityReadProblem.missingMetadata;
      if (reply.metadata.instanceId != _instance) {
        throw ConnectivityReadProblem.wrongInstance;
      }
      if (observed.metadata != reply.metadata) {
        throw ConnectivityReadProblem.invalidRevision;
      }
      if (BigInt.parse(reply.metadata.revision.toStringUnsigned()) <
          BigInt.parse(current.metadata.revision.toStringUnsigned())) {
        throw ConnectivityReadProblem.staleRevision;
      }
      if (observed.activeProfileId != profile ||
          observed.nodeId != current.nodeId ||
          observed.network.id != current.network.id ||
          observed.accountId != current.accountId) {
        throw ConnectivityReadProblem.wrongProfile;
      }
      if (reply.dns.hasApplication()) _validateDNSResult(application, current);
      _dns = api.DnsDiagnostics.fromBuffer(reply.dns.writeToBuffer());
    } catch (error) {
      if (!_disposed && token == _dnsRead) {
        recordUiFailure('dns.getDiagnostics', error);
        dnsUnavailable = true;
      }
    } finally {
      if (!_disposed && token == _dnsRead) {
        dnsLoading = false;
        _emit();
      }
    }
  }

  bool get supported => restriction != null;
  bool get _eligible =>
      !_disposed &&
      _fresh &&
      _link == ConnectivityLink.available &&
      restriction?.availability == api.Availability.AVAILABILITY_AVAILABLE &&
      (_runtime?.callerAccess == api.Access.ACCESS_OWNER ||
          _runtime?.callerAccess == api.Access.ACCESS_ADMINISTRATOR) &&
      _snapshot?.activeProfileId == _profile?.id &&
      (_snapshot?.nodeId.isNotEmpty ?? false) &&
      (_snapshot?.network.id.isNotEmpty ?? false) &&
      (_snapshot?.storedState.identityPrivateKeyPresent ?? false) &&
      (_snapshot?.storedState.tunnelPrivateKeyPresent ?? false);
  bool _hasReason(String reason) =>
      _fresh &&
      (_snapshot?.failures.any((failure) => failure.reasonKey == reason) ??
          false);

  bool get loginRequired => _hasReason('client.connection.login_required');
  bool get retryScheduled => _hasReason('client.connection.retry_scheduled');

  bool get canConnect => !_mutating && _connectAllowed;
  bool get _connectAllowed =>
      _eligible &&
      !loginRequired &&
      _snapshot?.serviceState !=
          api.ServiceState.SERVICE_STATE_POLICY_BLOCKED &&
      (_snapshot?.intent.desiredState !=
              api.DesiredState.DESIRED_STATE_CONNECTED ||
          _snapshot?.serviceState == api.ServiceState.SERVICE_STATE_ERROR);
  bool get canDisconnect => !_mutating && _disconnectAllowed;
  bool get _disconnectAllowed =>
      _eligible &&
      (_snapshot?.intent.desiredState ==
              api.DesiredState.DESIRED_STATE_CONNECTED ||
          _snapshot?.connectionPhase !=
              api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTED);

  bool _current(int epoch) => !_disposed && _epoch == epoch;
  bool _currentRead(int epoch, int version) =>
      _current(epoch) && _readVersion == version;
  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> bind(api.Profile profile) async {
    if (_disposed) return;
    _clearDNS();
    final epoch = ++_epoch;
    _stopWatch();
    _profile = api.Profile.fromBuffer(profile.writeToBuffer());
    _runtime = null;
    _snapshot = null;
    _failure = null;
    _readFailure = null;
    _fresh = false;
    _uncertain = false;
    _mutating = false;
    _hadDeviceContext = false;
    _link = ConnectivityLink.loading;
    _emit();
    await _read(epoch);
  }

  Future<void> refresh() {
    if (_disposed || _profile == null || _mutating) return Future.value();
    return _read(_epoch);
  }

  Future<void> resume() async {
    if (_disposed) return Future.value();
    _stopWatch();
    _fresh = false;
    _emit();
    await refresh();
  }

  Future<void> _read(int epoch) {
    return _firstSnapshot?.future ?? _watch(epoch);
  }

  bool _acceptRuntime(api.RuntimeInfo runtime) {
    if (runtime.instanceId != _instance ||
        runtime.contractSha256 != _digest ||
        runtime.protocol != 'endlessnet-client-ipc' ||
        runtime.ipcVersion != 0) {
      _clearDNS();
      recordUiFailure(
        'connectivity.watchEvents',
        ClientCallFailure.protocol(
          'WatchEvents',
          runtime.instanceId != _instance
              ? 'wrongInstance'
              : runtime.contractSha256 != _digest
              ? 'contractMismatch'
              : runtime.protocol != 'endlessnet-client-ipc'
              ? 'protocolMismatch'
              : 'ipcVersionMismatch',
        ),
      );
      _link = ConnectivityLink.mismatch;
      _readFailure = (
        stage: ConnectivityReadStage.runtimeInfo,
        problem: ConnectivityReadProblem.runtimeMismatch,
        rpcCode: null,
      );
      _runtime = null;
      _snapshot = null;
      _fresh = false;
      return false;
    }
    return true;
  }

  void _acceptStatus(api.RuntimeInfo runtime, api.Status value) {
    final revision = BigInt.parse(value.metadata.revision.toStringUnsigned());
    final previous = _snapshot?.metadata;
    if (!value.hasMetadata()) throw ConnectivityReadProblem.missingMetadata;
    if (value.metadata.instanceId != _instance) {
      throw ConnectivityReadProblem.wrongInstance;
    }
    if (revision == BigInt.zero) {
      throw ConnectivityReadProblem.invalidRevision;
    }
    if (previous != null &&
        revision < BigInt.parse(previous.revision.toStringUnsigned())) {
      throw ConnectivityReadProblem.staleRevision;
    }
    if (value.activeProfileId != _profile!.id) {
      throw ConnectivityReadProblem.wrongProfile;
    }
    final old = _snapshot;
    if (runtime.callerAccess != api.Access.ACCESS_OWNER ||
        old?.metadata.revision != value.metadata.revision ||
        old?.mapRevision != value.mapRevision ||
        old?.connectionPhase != value.connectionPhase ||
        old?.accountId != value.accountId ||
        old?.nodeId != value.nodeId ||
        old?.network.id != value.network.id) {
      _clearDNS();
    }
    _runtime = api.RuntimeInfo.fromBuffer(runtime.writeToBuffer());
    _snapshot = api.Status.fromBuffer(value.writeToBuffer());
    _hadDeviceContext = _hadDeviceContext || value.nodeId.isNotEmpty;
    _fresh = true;
    _link = ConnectivityLink.available;
    _readFailure = null;
    _uncertain = false;
  }

  void _readFailed(Object error) {
    _fresh = false;
    _clearDNS();
    _link = ConnectivityLink.unavailable;
    _readFailure = (
      stage: ConnectivityReadStage.status,
      problem: switch (error) {
        TimeoutException() => ConnectivityReadProblem.timeout,
        ClientCallFailure() => ConnectivityReadProblem.rpc,
        ConnectivityReadProblem() => error,
        _ => ConnectivityReadProblem.unknown,
      },
      rpcCode: error is ClientCallFailure ? error.transportCode : null,
    );
  }

  void _stopWatch() {
    ++_readVersion;
    _timer?.cancel();
    _timer = null;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _firstSnapshot?.complete();
    _firstSnapshot = null;
  }

  Future<void> _watch(int epoch) {
    _stopWatch();
    final version = _readVersion;
    final first = _firstSnapshot = Completer<void>();
    _clearDNS();
    var sequence = BigInt.zero;
    void failed(Object error) {
      if (!_currentRead(epoch, version)) return;
      recordUiFailure('connectivity.watchEvents', error);
      _stopWatch();
      _readFailed(error);
      _emit();
    }

    _timer = Timer(_timeout, () => failed(TimeoutException('WatchEvents')));
    try {
      _subscription = _client.watchEvents().listen(
        (event) {
          if (!_currentRead(epoch, version)) return;
          try {
            final next = BigInt.parse(event.sequence.toStringUnsigned());
            if (next != sequence + BigInt.one) {
              throw ClientCallFailure.protocol('WatchEvents', 'sequenceGap');
            }
            if (sequence == BigInt.zero && !event.hasSnapshot()) {
              throw ClientCallFailure.protocol(
                'WatchEvents',
                'missingInitialSnapshot',
              );
            }
            if (!event.hasMetadata()) {
              throw ConnectivityReadProblem.missingMetadata;
            }
            if (event.metadata.instanceId != _instance) {
              throw ConnectivityReadProblem.wrongInstance;
            }
            sequence = next;
            if (event.hasInvalidated() || event.hasSessionChanged()) return;
            if (!event.hasSnapshot() && !event.hasStatusChanged()) {
              throw ClientCallFailure.protocol(
                'WatchEvents',
                'unexpectedEvent',
              );
            }
            final runtime = event.hasSnapshot()
                ? event.snapshot.runtime
                : _runtime!;
            if (!_acceptRuntime(runtime)) {
              _stopWatch();
              _emit();
              return;
            }
            final value = event.hasSnapshot()
                ? event.snapshot.status
                : event.statusChanged;
            if (event.metadata != value.metadata) {
              throw ClientCallFailure.protocol(
                'WatchEvents',
                'metadataMismatch',
              );
            }
            _acceptStatus(runtime, value);
            _timer?.cancel();
            _firstSnapshot?.complete();
            _firstSnapshot = null;
            _emit();
          } catch (error) {
            failed(error);
          }
        },
        onError: failed,
        onDone: () =>
            failed(ClientCallFailure.protocol('WatchEvents', 'streamClosed')),
      );
    } catch (error) {
      failed(error);
    }
    return first.future;
  }

  Future<void> connect() async => await requestConnection(true);
  Future<void> disconnect() async => await requestConnection(false);

  Future<String> requestConnection(
    bool connect, {
    bool Function()? admitted,
  }) async {
    if ((connect ? !canConnect : !canDisconnect) || admitted?.call() == false) {
      return 'notAdmitted';
    }
    final epoch = _epoch;
    _mutating = true;
    _failure = null;
    _uncertain = false;
    _emit();
    try {
      // Wait for any pending subscription handshake before capturing the CAS revision.
      await _firstSnapshot?.future;
      if (!_current(epoch) ||
          admitted?.call() == false ||
          !(connect ? _connectAllowed : _disconnectAllowed)) {
        return 'notAdmitted';
      }
      final mutation = api.MutationContext(
        expectedInstanceId: _instance,
        expectedRevision: _snapshot!.metadata.revision,
      );
      final profile = api.ProfileRef(profileId: _profile!.id);
      _fresh = false;
      final timeout = Duration(seconds: connect ? 30 : 10);
      if (connect) {
        await _client
            .connect(
              api.ConnectRequest(
                mutation: mutation,
                profile: profile,
                async: true,
              ),
              timeout,
            )
            .timeout(timeout);
      } else {
        await _client
            .disconnect(
              api.DisconnectRequest(mutation: mutation, profile: profile),
              timeout,
            )
            .timeout(timeout);
      }
      return 'acknowledged';
    } on ClientCallFailure catch (error) {
      recordUiFailure(
        connect ? 'connectivity.connect' : 'connectivity.disconnect',
        error,
      );
      if (_current(epoch)) {
        _failure = error.failure;
        _uncertain = !error.definiteRejection;
        _emit();
      }
      return error.definiteRejection ? 'rejected' : 'outcomeUnknown';
    } catch (error) {
      recordUiFailure(
        connect ? 'connectivity.connect' : 'connectivity.disconnect',
        error,
      );
      if (_current(epoch)) {
        _uncertain = true;
        _emit();
      }
      return 'outcomeUnknown';
    } finally {
      if (_current(epoch)) {
        // ACK/timeout/stale never invents an outcome or retries a mutation.
        await _read(epoch);
        if (_current(epoch)) {
          _mutating = false;
          _emit();
        }
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    ++_epoch;
    _stopWatch();
    super.dispose(); // Closing the UI never sends Disconnect.
  }
}
