import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:endlessnet_client_api/client_api.dart' as api;

import '../client/connectivity_client.dart';
import '../client/remote_access_client.dart';
import '../remote_access/host_trust.dart';
import '../remote_access/rdp_desktop.dart';
import '../remote_access/rdp_engine.dart';
import '../remote_access/view_channel.dart';
import 'protocol.dart' show Json;

/// One controller per live UI service connection. Attempts are private to the
/// creating MCP pipe lifecycle, not merely to a caller-supplied attempt ID.
final class RdpMcpController {
  RdpMcpController(
    this.client,
    this.peers,
    this.timeout, {
    RemotePins? pins,
    RdpEngine Function(String, int)? engine,
    this.admitted,
    this.currentStatus,
  }) : pins = pins ?? WindowsRemotePins(),
       engine = engine ?? WindowsRdpEngine.new;

  final RemoteAccessClient client;
  final PeerClient? peers;
  final Duration timeout;
  final RemotePins pins;
  final RdpEngine Function(String, int) engine;
  final bool Function()? admitted;
  final api.Status? Function()? currentStatus;
  final _attempts = <String, _Attempt>{};
  bool _disposed = false;
  bool live(bool Function() authorized) =>
      !_disposed && authorized() && (admitted?.call() ?? true);

  bool originCurrent(api.Status origin) {
    if (currentStatus == null) return true;
    final s = currentStatus!.call();
    return s != null && sameOrigin(origin, s);
  }

  static bool sameOrigin(api.Status a, api.Status b) =>
      a.activeProfileId == b.activeProfileId &&
      a.nodeId == b.nodeId &&
      a.accountId == b.accountId &&
      a.network.id == b.network.id &&
      a.metadata.instanceId == b.metadata.instanceId;

  void revoke(bool Function() authorized) {
    for (final a in _attempts.values) {
      if (identical(a.authorized, authorized)) a.stop();
    }
  }

  Future<Json> invoke(
    String name,
    Json args,
    bool Function() authorized,
  ) async {
    if (!live(authorized)) return {'error': 'accessRevoked'};
    try {
      final status = await client.status(timeout);
      if (!live(authorized) || !originCurrent(status)) {
        return {'error': 'accessRevoked'};
      }
      if (status.activeProfileId.isEmpty ||
          status.accountId.isEmpty ||
          status.network.id.isEmpty) {
        return {'error': 'profileUnavailable'};
      }
      if (name == 'rdp_targets') {
        return await _targets(args, status, authorized);
      }
      if (name == 'rdp_prepare') {
        return await _prepare(args, status, authorized);
      }
      final a = _attempts[args['attemptId']];
      if (a == null || !identical(a.authorized, authorized)) {
        return {'error': 'attemptUnavailable'};
      }
      if (!a.matches(status)) {
        a.stop();
        return {'error': 'profileChanged'};
      }
      if (name == 'rdp_state') {
        a.update(await client.remoteAccess.state(a.view, timeout));
        return a.current ? a.state() : {'error': 'accessRevoked'};
      }
      if (name == 'rdp_close') return await a.close();
      if (!a.current || a.stopped) return {'error': 'attemptClosed'};
      if (name == 'rdp_start') return await _start(a, args);
      if (name == 'rdp_trust') {
        final pending = a.trust;
        if (pending == null ||
            pending.isCompleted ||
            args['fingerprint'] != a.fingerprint) {
          return {'error': 'fingerprintMismatch'};
        }
        pending.complete(true);
        a.trust = null;
        return {'accepted': true, ...a.state()};
      }
      if (a.snapshot.phase !=
              api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE ||
          a.channel?.closed != false ||
          a.desktop?.active != true) {
        return {'error': 'desktopNotActive', ...a.state()};
      }
      final desktop = a.desktop!;
      if (name == 'rdp_screenshot') {
        final image = desktop.image?.clone();
        if (image == null) return {'error': 'frameUnavailable'};
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          if (!a.current || a.stopped || desktop.image == null) {
            return {'error': 'attemptClosed'};
          }
          if (bytes == null || bytes.lengthInBytes > 5 * 1024 * 1024) {
            return {'error': 'frameTooLarge'};
          }
          return {
            'attemptId': a.view.attemptId,
            'width': image.width,
            'height': image.height,
            'image': {
              'type': 'image',
              'mimeType': 'image/png',
              'data': base64Encode(
                bytes.buffer.asUint8List(
                  bytes.offsetInBytes,
                  bytes.lengthInBytes,
                ),
              ),
            },
          };
        } finally {
          image.dispose();
        }
      }
      if (name == 'rdp_pointer') {
        final frame = desktop.image;
        final x = args['x'] as int, y = args['y'] as int;
        if (frame == null || x >= frame.width || y >= frame.height) {
          return {'error': 'coordinatesOutsideDesktop'};
        }
        final action = args['action'];
        final button = switch (args['button'] ?? 'left') {
          'left' => 0x1000,
          'right' => 0x2000,
          _ => 0x4000,
        };
        if (action == 'move') desktop.send(true, 0x0800, x, y);
        if (action == 'down' || action == 'click') {
          desktop.send(true, button | 0x8000, x, y);
        }
        if (action == 'up' || action == 'click') {
          desktop.send(true, button, x, y);
        }
        if (action == 'scroll') {
          final delta = args['delta'] as int;
          desktop.send(true, 0x0800, x, y);
          desktop.send(true, 0x0200 | (delta & 0x01ff), 0, 0);
        }
      } else if (name == 'rdp_key') {
        final extended = args['extended'] == true ? 0x0100 : 0;
        final code = args['scanCode'] as int;
        final action = args['action'] ?? 'tap';
        if (action != 'up') desktop.send(false, extended, code, 0);
        if (action != 'down') desktop.send(false, extended | 0x8000, code, 0);
      } else if (name == 'rdp_text') {
        for (final unit in (args['text'] as String).codeUnits) {
          // y=1 selects the native Unicode keyboard event, including UTF-16
          // surrogate units. No clipboard redirection or local keyboard input.
          desktop.send(false, 0, unit, 1);
          desktop.send(false, 0x8000, unit, 1);
        }
      } else {
        return {'error': 'unknownTool'};
      }
      return a.stopped || !desktop.active
          ? {'error': 'inputStopped'}
          : {'sent': true, 'attemptId': a.view.attemptId};
    } catch (error) {
      // Neither RPC messages nor input arguments belong in diagnostic output.
      return {
        'error': remoteEnrollmentRequired(error)
            ? 'totpEnrollmentRequired'
            : 'rdpOperationFailed',
      };
    }
  }

  Future<Json> _targets(
    Json args,
    api.Status s,
    bool Function() authorized,
  ) async {
    final node = args['nodeId'] as String?;
    final token = args['pageToken'] as String? ?? '';
    if (node == null) {
      if (peers == null) return {'error': 'peersUnavailable'};
      final page = await peers!.listPeers(
        api.ListPeersRequest(
          profile: api.ProfileRef(profileId: s.activeProfileId),
          page: api.PageRequest(pageToken: token),
        ),
        timeout,
      );
      if (!live(authorized) || !originCurrent(s)) {
        return {'error': 'accessRevoked'};
      }
      if (page.snapshotState !=
              api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT ||
          page.mapRevision != s.agent.mapRevision ||
          page.targetMapRevision != s.agent.targetMapRevision ||
          page.page.metadata.instanceId != s.metadata.instanceId) {
        return {'error': 'peersNotCurrent'};
      }
      return {
        'peers': [
          for (final p in page.peers) {'nodeId': p.id, 'hostname': p.hostname},
        ],
        'nextPageToken': page.page.nextPageToken,
      };
    }
    final page = await client.remoteAccess.options(
      api.ListRemoteAccessOptionsRequest(
        profile: api.ProfileRef(profileId: s.activeProfileId),
        targetNodeId: node,
        pageToken: token,
      ),
      timeout,
    );
    if (!live(authorized) || !originCurrent(s)) {
      return {'error': 'accessRevoked'};
    }
    final targets = page.options
        .where((t) => _validTarget(t, s, node))
        .toList();
    if (page.options.any(
      (t) =>
          t.accountId != s.accountId ||
          t.networkId != s.network.id ||
          t.nodeId != node,
    )) {
      return {'error': 'targetMismatch'};
    }
    return {
      'targets': [
        for (final t in targets)
          {
            'nodeId': t.nodeId,
            'accountId': t.accountId,
            'networkId': t.networkId,
            'port': t.port,
          },
      ],
      'nextPageToken': page.nextPageToken,
    };
  }

  bool _validTarget(api.RemoteAccessTarget t, api.Status s, String node) =>
      t.nodeId == node &&
      t.accountId == s.accountId &&
      t.networkId == s.network.id &&
      t.protocol == api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP &&
      t.port > 0 &&
      t.port <= 65535;

  Future<Json> _prepare(
    Json args,
    api.Status s,
    bool Function() authorized,
  ) async {
    // At most eight live attempts, matching the existing MCP request window.
    _attempts.removeWhere((_, a) {
      if (!a.current) a.stop();
      return a.stopped && !a.starting && a.preparing == null;
    });
    if (_attempts.length >= 8) return {'error': 'closeExistingAttempt'};
    final node = args['nodeId'] as String;
    api.RemoteAccessTarget? target;
    var cursor = '';
    final seen = <String>{};
    do {
      if (!seen.add(cursor)) return {'error': 'repeatedPageToken'};
      final page = await client.remoteAccess.options(
        api.ListRemoteAccessOptionsRequest(
          profile: api.ProfileRef(profileId: s.activeProfileId),
          targetNodeId: node,
          pageToken: cursor,
        ),
        timeout,
      );
      if (!live(authorized) || !originCurrent(s)) {
        return {'error': 'accessRevoked'};
      }
      for (final option in page.options) {
        if (_validTarget(option, s, node) && option.port == args['port']) {
          target = option;
        }
      }
      cursor = page.nextPageToken;
    } while (cursor.isNotEmpty);
    if (target == null) return {'error': 'rdpNotAllowed'};
    if (_attempts.length >= 8) return {'error': 'closeExistingAttempt'};
    final a = _Attempt(this, s, target, authorized);
    _attempts[a.view.attemptId] = a;
    try {
      a.preparing = client.remoteAccess.prepare(
        api.PrepareRemoteAccessRequest(
          view: a.view,
          target: target,
          mutation: api.MutationContext(
            expectedInstanceId: s.metadata.instanceId,
            expectedRevision: s.metadata.revision,
          ),
        ),
        timeout,
      );
      a.update(await a.preparing!);
      if (!a.current) {
        a.stop();
        return {'error': 'accessRevoked'};
      }
      return a.state();
    } catch (_) {
      a.stop();
      rethrow;
    } finally {
      a.preparing = null;
    }
  }

  Future<Json> _start(_Attempt a, Json args) async {
    if (a.starting ||
        a.started ||
        a.snapshot.phase !=
            api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP) {
      return {'error': 'newAttemptRequired'};
    }
    final user = args['username'] as String;
    var password = args['password'] as String;
    if (!validLocalLogin(user, password)) {
      return {'error': 'localWindowsLoginRequired'};
    }
    a.starting = a.started = true;
    try {
      await client.remoteAccess.verify(
        api.SubmitRemoteAccessCodeRequest(
          view: a.view,
          totpCode: args['totp'] as String,
        ),
        timeout,
      );
      if (!a.current || a.stopped) return {'error': 'accessRevoked'};
      api.RemoteAccessSnapshot issued;
      try {
        issued = await client.remoteAccess.activate(a.view, timeout);
      } catch (_) {
        issued = await client.remoteAccess.state(a.view, timeout);
      }
      a.update(issued);
      if (!a.current || a.stopped) return {'error': 'accessRevoked'};
      if (issued.phase !=
              api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED ||
          issued.sessionId.isEmpty ||
          issued.targetServerName.isEmpty) {
        a.stop();
        return {'error': 'authorizationAbsent'};
      }
      a.password = password;
      password = '';
      final channel = a.channel = ViewChannel(
        client.remoteAccess,
        a.view,
        issued,
        (snapshot) {
          a.update(snapshot);
          if (!a.current || a.stopped) {
            a.stop();
            return;
          }
          if (snapshot.phase ==
                  api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN &&
              a.desktop == null) {
            try {
              a.desktop = RdpDesktop(
                engine(issued.targetServerName, issued.target.port),
                (digest) => verifyRemoteFingerprint(
                  pins: pins,
                  scope: remotePinScope(
                    a.view.profile.profileId,
                    issued.target,
                  ),
                  sha256Hex: digest,
                  confirm: (_) {
                    if (!a.current || a.stopped) return Future.value(false);
                    a.fingerprint = digest;
                    return (a.trust = Completer<bool>()).future;
                  },
                  current: () => a.current && !a.stopped && !a.channel!.closed,
                ),
                () {
                  final secret = a.password;
                  a.password = '';
                  return (user, secret);
                },
                a.channel!.write,
                (result) {
                  a.password = '';
                  a.channel!.login(result);
                },
                a.stop,
              )..open(a.channel!.input);
            } catch (_) {
              a.channel!.login(
                api
                    .RemoteAccessLoginResult
                    .REMOTE_ACCESS_LOGIN_RESULT_SERVICE_UNAVAILABLE,
              );
              a.stop();
            }
          }
        },
        a.stop,
        admitted: () => a.current && !a.stopped,
      );
      channel.open();
      return a.state();
    } catch (_) {
      a.stop();
      rethrow;
    } finally {
      password = '';
      a.starting = false;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final a in _attempts.values) {
      a.stop();
    }
    _attempts.clear();
  }
}

final class _Attempt {
  _Attempt(this.owner, this.origin, this.target, this.authorized)
    : view = newRemoteView(origin.activeProfileId) {
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!current) stop();
    });
  }
  final RdpMcpController owner;
  final api.Status origin;
  final api.RemoteAccessTarget target;
  final bool Function() authorized;
  final api.RemoteAccessView view;
  api.RemoteAccessSnapshot snapshot = api.RemoteAccessSnapshot();
  Future<api.RemoteAccessSnapshot>? preparing;
  ViewChannel? channel;
  RdpDesktop? desktop;
  Completer<bool>? trust;
  String? fingerprint;
  String password = '';
  bool stopped = false, started = false, starting = false;
  Timer? _timer;
  Future<Json>? _closing;
  bool get current {
    if (!owner.live(authorized)) return false;
    if (owner.currentStatus == null) return true;
    final status = owner.currentStatus!.call();
    return status != null && matches(status);
  }

  bool matches(api.Status s) =>
      s.activeProfileId == origin.activeProfileId &&
      s.nodeId == origin.nodeId &&
      s.accountId == origin.accountId &&
      s.network.id == origin.network.id &&
      s.metadata.instanceId == origin.metadata.instanceId;
  void update(api.RemoteAccessSnapshot s) {
    if (s.attemptId != view.attemptId ||
        s.target != target ||
        (snapshot.sessionId.isNotEmpty && s.sessionId != snapshot.sessionId)) {
      stop();
      throw StateError('attempt binding');
    }
    snapshot = s;
    if (s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED ||
        s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_CLOSING ||
        s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_DENIED) {
      stop();
    }
  }

  Json state() => {
    'attemptId': view.attemptId,
    'sessionId': snapshot.sessionId,
    'nodeId': target.nodeId,
    'port': target.port,
    'phase': snapshot.phase.name,
    'reason': snapshot.reason.name,
    'localStopped': stopped,
    if (snapshot.hasAccessUntil())
      'accessUntil': snapshot.accessUntil
          .toDateTime()
          .toUtc()
          .toIso8601String(),
    if (trust != null && !trust!.isCompleted) 'pendingFingerprint': fingerprint,
  };
  void stop() {
    if (stopped) return;
    stopped = true;
    _timer?.cancel();
    password = '';
    if (trust case final pending? when !pending.isCompleted) {
      pending.complete(false);
    }
    trust = null;
    desktop?.stop();
    // requestRemoteClose stops transport queues synchronously before its await.
    unawaited(close());
  }

  Future<Json> close() => _closing ??= _close();
  Future<Json> _close() async {
    stopped = true;
    _timer?.cancel();
    password = '';
    if (trust case final pending? when !pending.isCompleted) {
      pending.complete(false);
    }
    trust = null;
    desktop?.stop();
    try {
      final result = await requestRemoteClose(
        owner.client.remoteAccess,
        view,
        owner.timeout,
        preparing: preparing,
        channel: channel,
      );
      update(result);
      return {'closeRequested': true, ...state()};
    } catch (_) {
      return {
        'error': 'closureUnconfirmed',
        'closeRequested': true,
        ...state(),
      };
    }
  }
}
