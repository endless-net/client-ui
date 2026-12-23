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
import '../remote_access/rfb_viewer.dart';
import 'protocol.dart' show Json;

String? _mode(api.RemoteAccessTarget t) => switch (t.protocol) {
  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL => 'control',
  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW => 'view',
  _ => null,
};

/// One controller per live UI service connection. Attempts are private to the
/// creating MCP pipe lifecycle, not merely to a caller-supplied attempt ID.
final class RemoteMcpController {
  RemoteMcpController(
    this.client,
    this.peers,
    this.timeout, {
    RemotePins? pins,
    RdpEngine Function(String, int)? engine,
    this.admitted,
    this.currentStatus,
    this.available,
  }) : pins = pins ?? WindowsRemotePins(),
       engine = engine ?? WindowsRdpEngine.new;

  final bool Function(api.RemoteAccessProtocol)? available;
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
    final vnc = name.startsWith('vnc_');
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
      if (name == 'rdp_targets' || name == 'vnc_targets') {
        return await _targets(args, status, authorized, vnc);
      }
      if (name == 'rdp_prepare' || name == 'vnc_prepare') {
        return await _prepare(args, status, authorized, vnc);
      }
      final a = _attempts[args['attemptId']];
      if (a == null || a.vnc != vnc || !identical(a.authorized, authorized)) {
        return {'error': 'attemptUnavailable'};
      }
      if (!a.matches(status)) {
        a.stop();
        return {'error': 'profileChanged'};
      }
      if (name == 'rdp_state' || name == 'vnc_state') {
        a.update(await client.remoteAccess.state(a.view, timeout));
        return a.current ? a.state() : {'error': 'accessRevoked'};
      }
      if (name == 'rdp_close' || name == 'vnc_close') return await a.close();
      if (!a.current || a.stopped) return {'error': 'attemptClosed'};
      if (name == 'rdp_start' || name == 'vnc_start') {
        return await _start(a, args);
      }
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
          (vnc ? a.viewer?.isClosed != false : a.desktop?.active != true)) {
        return {'error': 'desktopNotActive', ...a.state()};
      }
      if (name == 'rdp_screenshot' || name == 'vnc_screenshot') {
        final image = a.image?.clone();
        if (image == null) return {'error': 'frameUnavailable'};
        try {
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          if (!a.current ||
              a.stopped ||
              a.image == null ||
              a.channel!.closed ||
              a.snapshot.phase !=
                  api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE) {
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
      if (vnc) return a.input(name, args);
      final desktop = a.desktop!;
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
            : vnc
            ? 'vncOperationFailed'
            : 'rdpOperationFailed',
      };
    }
  }

  Future<Json> _targets(
    Json args,
    api.Status s,
    bool Function() authorized,
    bool vnc,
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
        .where((t) => _validTarget(t, s, node, vnc))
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
            if (vnc) 'mode': _mode(t) else 'port': t.port,
          },
      ],
      'nextPageToken': page.nextPageToken,
    };
  }

  bool _validTarget(
    api.RemoteAccessTarget t,
    api.Status s,
    String node,
    bool vnc,
  ) =>
      t.nodeId == node &&
      t.accountId == s.accountId &&
      t.networkId == s.network.id &&
      (vnc
          ? _mode(t) != null &&
                t.port == 0 &&
                (available?.call(t.protocol) ?? true)
          : t.protocol == api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP &&
                t.port > 0 &&
                t.port <= 65535);

  Future<Json> _prepare(
    Json args,
    api.Status s,
    bool Function() authorized,
    bool vnc,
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
        if (_validTarget(option, s, node, vnc) &&
            (vnc
                ? _mode(option) == args['mode']
                : option.port == args['port'])) {
          target = option;
        }
      }
      cursor = page.nextPageToken;
    } while (cursor.isNotEmpty);
    if (target == null) {
      return {'error': vnc ? 'vncNotAllowed' : 'rdpNotAllowed'};
    }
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
    if (a.starting || a.started || !a.canStart) {
      return {'error': 'newAttemptRequired'};
    }
    if (available?.call(a.target.protocol) == false) {
      a.stop();
      return {'error': a.vnc ? 'vncUnavailable' : 'rdpUnavailable'};
    }
    final user = a.vnc ? '' : args['username'] as String;
    var password = a.vnc ? '' : args['password'] as String;
    if (!a.vnc && !validLocalLogin(user, password)) {
      return {'error': 'localWindowsLoginRequired'};
    }
    if (a.requiresCode != args.containsKey('totp')) {
      return {'error': a.requiresCode ? 'totpRequired' : 'unexpectedTotp'};
    }
    a.starting = a.started = true;
    try {
      if (a.requiresCode) {
        await client.remoteAccess.verify(
          api.SubmitRemoteAccessCodeRequest(
            view: a.view,
            totpCode: args['totp'] as String,
          ),
          timeout,
        );
        if (!a.current || a.stopped) return {'error': 'accessRevoked'};
      }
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
      if (a.vnc) {
        final until = issued.accessUntil.toDateTime();
        final remaining = until.difference(DateTime.now());
        if (!issued.hasAccessUntil() || remaining <= Duration.zero) {
          a.stop();
          return {'error': 'authorizationAbsent'};
        }
        a.until = until;
        a._expiry = Timer(remaining, a.stop);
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
          if (a.vnc) {
            if (snapshot.phase ==
                    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE &&
                a.viewer == null) {
              unawaited(a.watch());
            }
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
  final RemoteMcpController owner;
  final api.Status origin;
  final api.RemoteAccessTarget target;
  final bool Function() authorized;
  final api.RemoteAccessView view;
  api.RemoteAccessSnapshot snapshot = api.RemoteAccessSnapshot();
  Future<api.RemoteAccessSnapshot>? preparing;
  ViewChannel? channel;
  RdpDesktop? desktop;
  bool get vnc => _mode(target) != null;
  RfbViewer? viewer;
  ui.Image? frame;
  ui.Image? get image => vnc ? frame : desktop?.image;
  int buttons = 0;

  Future<void> watch() async {
    final attached = channel!;
    final rfb = viewer = RfbViewer(
      attached.input,
      attached.write,
      control: _mode(target) == 'control',
    );
    try {
      await rfb.run((width, height, pixels) async {
        final decoded = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          pixels,
          width,
          height,
          ui.PixelFormat.bgra8888,
          decoded.complete,
        );
        final next = await decoded.future;
        if (!current || stopped || rfb.isClosed) {
          next.dispose();
          return;
        }
        frame?.dispose();
        frame = next;
      });
    } catch (_) {
      // Malformed or interrupted RFB closes only this attempt.
    } finally {
      stop();
    }
  }

  Json input(String name, Json args) {
    final rfb = viewer!;
    if (!rfb.control) return {'error': 'viewOnly'};
    final screen = frame;
    if (screen == null) return {'error': 'frameUnavailable'};
    final action = args['action'];
    switch (name) {
      case 'vnc_pointer':
        final x = args['x'] as int, y = args['y'] as int;
        if (x >= screen.width || y >= screen.height) {
          return {'error': 'coordinatesOutsideDesktop'};
        }
        final bit = switch (args['button']) {
          'middle' => 2,
          'right' => 4,
          _ => 1,
        };
        if (action == 'click' || action == 'down') {
          buttons |= bit;
          rfb.pointer(x, y, buttons);
        }
        if (action == 'click' || action == 'up') buttons &= ~bit;
        if (action == 'scroll') {
          rfb.pointer(x, y, buttons | ((args['delta'] as int) > 0 ? 8 : 16));
        }
        if (action != 'down') rfb.pointer(x, y, buttons);
      case 'vnc_key':
        final key = args['keysym'] as int;
        if (action != 'up') rfb.key(key, down: true);
        if (action != 'down') rfb.key(key, down: false);
      case 'vnc_text':
        for (final rune in (args['text'] as String).runes) {
          final key = switch (rune) {
            10 || 13 => 0xff0d,
            9 => 0xff09,
            _ => rune <= 255 ? rune : 0x01000000 | rune,
          };
          rfb.key(key, down: true);
          rfb.key(key, down: false);
        }
      default:
        return {'error': 'unknownTool'};
    }
    return stopped || rfb.isClosed || channel!.closed
        ? {'error': 'inputStopped'}
        : {'sent': true, 'attemptId': view.attemptId};
  }

  Completer<bool>? trust;
  String? fingerprint;
  String password = '';
  bool stopped = false, started = false, starting = false;
  Timer? _timer, _expiry;
  DateTime? until;
  Future<Json>? _closing;
  bool get current {
    if (!owner.live(authorized)) return false;
    if (!stopped && until != null && !DateTime.now().isBefore(until!)) {
      return false;
    }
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

  bool get requiresCode =>
      snapshot.phase ==
      api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP;
  bool get canStart =>
      requiresCode ||
      snapshot.phase ==
          api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_START;
  Json state() => {
    if (canStart) 'totpRequired': requiresCode,
    'attemptId': view.attemptId,
    'sessionId': snapshot.sessionId,
    'nodeId': target.nodeId,
    if (vnc) 'mode': _mode(target) else 'port': target.port,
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
    // requestRemoteClose stops transport queues synchronously before its await.
    unawaited(close());
  }

  Future<Json> close() => _closing ??= _close();
  Future<Json> _close() async {
    stopped = true;
    _timer?.cancel();
    _expiry?.cancel();
    password = '';
    if (trust case final pending? when !pending.isCompleted) {
      pending.complete(false);
    }
    trust = null;
    desktop?.stop();
    unawaited(viewer?.close());
    frame?.dispose();
    frame = null;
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
