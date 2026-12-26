import 'dart:async';

import 'package:clock/clock.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:grpc/grpc.dart' as grpc;

import '../client/remote_access_client.dart';
import 'view_channel.dart';

enum LaunchFailure {
  changed,
  expired,
  rejected,
  unavailable,
  signedOut,
  unknown,
}

LaunchFailure _failure(Object error, {bool verifying = false}) {
  if (error is LaunchFailure) return error;
  if (error is grpc.GrpcError) {
    switch (error.code) {
      case grpc.StatusCode.unauthenticated:
        // Identity uses the same status for a rejected factor and an expired session.
        return verifying ? LaunchFailure.rejected : LaunchFailure.signedOut;
      case grpc.StatusCode.unavailable:
      case grpc.StatusCode.deadlineExceeded:
        return LaunchFailure.unavailable;
      case grpc.StatusCode.permissionDenied:
      case grpc.StatusCode.failedPrecondition:
        if (verifying) return LaunchFailure.rejected;
    }
  }
  return LaunchFailure.unknown;
}

/// One immutable view per launch. The input surface never decides which
/// checks to perform or whether a code may be omitted.
final class RemoteLaunch {
  RemoteLaunch(
    this.client,
    api.Status status,
    api.RemoteAccessTarget target,
    this.timeout,
  ) : target = target.deepCopy(),
      view = newRemoteView(status.activeProfileId),
      _instance = status.metadata.instanceId,
      _source = status.nodeId;

  final RemoteAccessClient client;
  final api.RemoteAccessTarget target;
  final api.RemoteAccessView view;
  final Duration timeout;
  final String _instance, _source;
  RemoteAccessRequests get rpc => client.remoteAccess;
  Future<api.RemoteAccessSnapshot>? _preparing, _closing;
  api.RemoteAccessSnapshot? _prepared;
  Timer? _expiry;
  bool _started = false;

  bool get requiresCode =>
      _prepared?.phase ==
      api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP;
  bool get canStart =>
      !_started &&
      _closing == null &&
      (requiresCode ||
          _prepared?.phase ==
              api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_START);

  bool matches(api.RemoteAccessSnapshot s) =>
      s.attemptId == view.attemptId && s.target == target;

  bool sameProfile(api.Status s) =>
      s.activeProfileId == view.profile.profileId &&
      s.metadata.instanceId == _instance &&
      s.nodeId == _source &&
      s.accountId == target.accountId &&
      s.network.id == target.networkId;

  void _checkProfile(api.Status status) {
    if (_closing != null || !sameProfile(status)) throw LaunchFailure.changed;
  }

  DateTime get _deadline {
    final expires = _prepared!.challengeExpiresAt.toDateTime();
    final until = _prepared!.accessUntil.toDateTime();
    return expires.isBefore(until) ? expires : until;
  }

  Future<api.RemoteAccessSnapshot> prepare(void Function() onExpired) async {
    final fresh = await client.status(timeout);
    _checkProfile(fresh);
    final pending = _preparing = rpc.prepare(
      api.PrepareRemoteAccessRequest(
        view: view,
        target: target.deepCopy(),
        mutation: api.MutationContext(
          expectedInstanceId: fresh.metadata.instanceId,
          expectedRevision: fresh.metadata.revision,
        ),
      ),
      timeout,
    );
    try {
      final result = await pending;
      if (_closing != null || !matches(result)) throw LaunchFailure.changed;
      _prepared = result.deepCopy();
      if (canStart) {
        _expiry = Timer(_deadline.difference(clock.now()), onExpired);
      }
      return result;
    } finally {
      _preparing = null;
    }
  }

  void checkReady() {
    if (!canStart || _prepared!.targetServerName.isEmpty) {
      throw LaunchFailure.changed;
    }
    if (!clock.now().isBefore(_deadline)) throw LaunchFailure.expired;
  }

  // Refresh only at a mutation boundary. Neither read depends on the other.
  Future<void> _validate() async {
    late api.RemoteAccessSnapshot state;
    await Future.wait<void>([
      rpc.state(view, timeout).then((value) {
        state = value;
      }),
      client.status(timeout).then(_checkProfile),
    ]);
    if (_closing != null) throw LaunchFailure.changed;
    final s = _prepared!;
    if (!clock.now().isBefore(_deadline) ||
        state.reason == api.RemoteAccessReason.REMOTE_ACCESS_REASON_EXPIRED) {
      throw LaunchFailure.expired;
    }
    if (!matches(state) ||
        state.phase != s.phase ||
        state.targetServerName != s.targetServerName ||
        state.challengeExpiresAt != s.challengeExpiresAt ||
        state.accessUntil != s.accessUntil) {
      throw LaunchFailure.changed;
    }
  }

  Future<void> _verify(String code) async {
    final request = api.SubmitRemoteAccessCodeRequest(
      view: view,
      totpCode: code,
    );
    try {
      await rpc.verify(request, timeout);
    } catch (error) {
      throw _failure(error, verifying: true);
    } finally {
      request.clearTotpCode();
    }
  }

  Future<api.RemoteAccessSnapshot> authorize(String? code) async {
    checkReady();
    _started = true;
    if (requiresCode != (code != null) ||
        (code != null && !RegExp(r'^[0-9]{6}$').hasMatch(code))) {
      throw LaunchFailure.changed;
    }
    try {
      if (code != null) {
        await _validate();
        await _verify(code);
        if (_closing != null) throw LaunchFailure.changed;
      }
      await _validate();
      api.RemoteAccessSnapshot issued;
      try {
        issued = await rpc.activate(view, timeout);
      } catch (error) {
        // A lost reply may conceal success. Never replay activation.
        if (_closing != null ||
            (error is grpc.GrpcError &&
                _failure(error) != LaunchFailure.unavailable)) {
          rethrow;
        }
        issued = await rpc.state(view, timeout);
        if (issued.phase !=
            api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED) {
          rethrow;
        }
      }
      if (_closing != null) throw LaunchFailure.changed;
      _checkProfile(await client.status(timeout));
      if (!clock.now().isBefore(_deadline)) throw LaunchFailure.expired;
      if (!matches(issued) ||
          issued.phase !=
              api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED ||
          issued.sessionId.isEmpty ||
          issued.targetServerName != _prepared!.targetServerName) {
        throw LaunchFailure.changed;
      }
      _expiry?.cancel();
      return issued;
    } catch (error) {
      throw _failure(error);
    }
  }

  Future<api.RemoteAccessSnapshot> close(ViewChannel? channel) {
    _expiry?.cancel();
    return _closing ??= requestRemoteClose(
      rpc,
      view,
      timeout,
      preparing: _preparing,
      channel: channel,
    );
  }
}
