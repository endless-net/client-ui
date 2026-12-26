import 'device_name.dart';
import '../mcp/protocol.dart' show recordUiFailure;

import 'dart:async';
import 'dart:io';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_ui/endlessnet_ui.dart';
import 'package:flutter/material.dart';

import '../client/call_failure.dart';
import '../client/connectivity_client.dart';
import '../client/file_transfer_client.dart';
import '../client/remote_access_client.dart';
import '../remote_access/remote_page.dart';
import '../connectivity/crypto_suite.dart';
import '../connectivity/direct_search_label.dart';
import '../connectivity/direct_attempt_details.dart';

import 'overlay_ping.dart';
import 'file_transfers.dart';
import 'shared_folders.dart';

bool canShowPeerDirectory(api.Status s) {
  final a = s.agent;
  if (s.userDisconnected ||
      a.connectionPaused ||
      s.connectionPhase == api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTED ||
      s.connectionPhase == api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTING ||
      s.controlState == api.ControlState.CONTROL_STATE_NOT_REGISTERED ||
      s.controlState == api.ControlState.CONTROL_STATE_POLICY_BLOCKED ||
      s.serviceState == api.ServiceState.SERVICE_STATE_NEEDS_ENROLLMENT ||
      s.serviceState == api.ServiceState.SERVICE_STATE_POLICY_BLOCKED ||
      s.failures.any(
        (f) =>
            f.reasonKey == 'client.connection.permission_revoked' ||
            f.reasonKey == 'client.connection.registration_revoked',
      ) ||
      s.nodeId.isEmpty ||
      a.nodeId != s.nodeId ||
      s.network.id.isEmpty ||
      a.networkId != s.network.id ||
      a.targetMapRevision.isZero ||
      a.mapRevision.isZero) {
    return false;
  }
  if (a.snapshotState == api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT) {
    return a.mapRevision == a.targetMapRevision;
  }
  return a.snapshotState ==
          api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_PREVIOUS &&
      s.connectionPhase == api.ConnectionPhase.CONNECTION_PHASE_CONNECTED;
}

Key peerDirectoryKey(PeerClient client, api.Status s) => ValueKey((
  client,
  s.metadata.instanceId,
  s.activeProfileId,
  s.nodeId,
  s.network.id,
  s.accountId,
  s.connectionPhase,
  s.intent.desiredState,
  s.intent.updatedAt.seconds,
  s.intent.updatedAt.nanos,
));

enum _Presence {
  online('Онлайн'),
  offline('Офлайн'),
  unknown('Неизвестно');

  const _Presence(this.label);
  final String label;
}

class NetworkPeerList extends StatefulWidget {
  const NetworkPeerList({
    super.key,
    required this.client,
    required this.timeout,
    required this.status,
    this.remoteProtocols = const {},
    this.sessionRecovery,
    this.table = false,
    this.mobile = false,
    this.mobileMenu,
    this.showRdp = false,
    this.fresh = true,
    this.probePing = probeOverlayPing,
  });

  final Future<String?> Function(String) probePing;
  final bool table;
  final bool mobile;
  final bool showRdp;
  final Widget Function(VoidCallback? files, VoidCallback? folders)? mobileMenu;
  final bool fresh;
  final PeerClient client;
  final Duration timeout;
  final api.Status status;
  final Set<api.RemoteAccessProtocol> remoteProtocols;
  final WidgetBuilder? sessionRecovery;

  @override
  State<NetworkPeerList> createState() => _NetworkPeerListState();
}

class _NetworkPeerListState extends State<NetworkPeerList> {
  final _peers = <api.Peer>[];
  final _expanded = <String>{};
  final _uiPings = <(String, String), String?>{};
  final _pendingPings = <(String, String)>{};
  final _inFlightPings = <(String, String)>{};
  int _requestGeneration = 0;
  int _pingScope = 0;
  bool _autoPingAllowed = false;
  bool _probing = false;
  api.Status? _listSnapshot;

  bool _samePingScope(api.Status left, api.Status right) =>
      left.activeProfileId == right.activeProfileId &&
      left.network.id == right.network.id &&
      left.metadata.instanceId == right.metadata.instanceId;

  // A new telemetry timestamp does not revoke the confirmed peer directory.
  // Transport attempts still use the exact snapshot below, independently.
  bool get _hasCurrentPeerList {
    final previous = _listSnapshot;
    final current = widget.status;
    return previous != null &&
        _samePingScope(previous, current) &&
        previous.accountId == current.accountId &&
        previous.nodeId == current.nodeId &&
        previous.agent.mapRevision == current.agent.mapRevision &&
        previous.agent.targetMapRevision == current.agent.targetMapRevision &&
        previous.agent.peerCount == current.agent.peerCount &&
        previous.peerCount == current.peerCount &&
        previous.agent.snapshotState == current.agent.snapshotState &&
        previous.agent.connectionPaused == current.agent.connectionPaused &&
        previous.connectionPhase == current.connectionPhase &&
        previous.intent.desiredState == current.intent.desiredState &&
        previous.intent.updatedAt == current.intent.updatedAt &&
        previous.userDisconnected == current.userDisconnected;
  }

  _Presence _presence(api.Peer peer) {
    if (!widget.fresh || !_hasCurrentPeerList) return _Presence.unknown;
    return peer.selectionReasonKey == 'client.transport.no_endpoint'
        ? _Presence.offline
        : _Presence.online;
  }

  Widget _deviceTitle(BuildContext context, api.Peer peer) {
    final presence = _presence(peer);
    final theme = Theme.of(context);
    final color = presence == _Presence.online
        ? theme.extension<BrandColors>()?.success ?? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    return Wrap(
      spacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(deviceName(peer)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              switch (presence) {
                _Presence.online => Icons.circle,
                _Presence.offline => Icons.circle_outlined,
                _Presence.unknown => Icons.help_outline,
              },
              size: 12,
              color: color,
            ),
            const SizedBox(width: 4),
            Text(
              presence.label,
              style: theme.textTheme.labelLarge?.copyWith(color: color),
            ),
          ],
        ),
      ],
    );
  }

  RemoteMachineActions? _remoteActions(api.Peer peer) {
    final client = widget.client;
    if (!_hasCurrentPeerList ||
        !(Platform.isWindows || Platform.isAndroid) ||
        client is! RemoteAccessClient ||
        widget.remoteProtocols.isEmpty) {
      return null;
    }
    return RemoteMachineActions(
      client: client as RemoteAccessClient,
      peer: peer,
      status: widget.status,
      timeout: widget.timeout,
      protocols: widget.remoteProtocols,
      sessionRecovery: widget.sessionRecovery,
    );
  }

  Future<void> _refreshPings(api.Status snapshot, int refresh) async {
    if (!widget.table) return;
    final targets = {
      for (final peer in _peers)
        if (peer.overlayAddresses.isNotEmpty)
          (peer.id, peer.overlayAddresses.first),
    };
    _uiPings.removeWhere((key, _) => !targets.contains(key));
    _pendingPings.retainAll(targets);
    final client = widget.client;
    if (targets.isEmpty || client is! SettingsClient) return;
    // An overlay echo is application traffic. Only an explicitly eager
    // effective mode permits the table to generate it in the background.
    try {
      final settings = await (client as SettingsClient)
          .listSettings(
            api.ListManagedSettingsRequest(
              profile: api.ProfileRef(profileId: snapshot.activeProfileId),
            ),
            widget.timeout,
          )
          .timeout(widget.timeout);
      if (!mounted ||
          refresh != _requestGeneration ||
          !_samePingScope(snapshot, widget.status) ||
          snapshot.metadata.generatedAt != widget.status.metadata.generatedAt ||
          settings.metadata.instanceId != snapshot.metadata.instanceId ||
          BigInt.parse(settings.metadata.revision.toStringUnsigned()) <
              BigInt.parse(snapshot.metadata.revision.toStringUnsigned())) {
        return;
      }
      final mode = settings.settings
          .where(
            (row) =>
                row.key == api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS,
          )
          .singleOrNull;
      if (mode == null || !mode.hasBooleanValue() || mode.booleanValue) return;
    } catch (error) {
      recordUiFailure('peers.pingSettings', error);
      return;
    }
    _autoPingAllowed = true;
    _pendingPings.addAll(
      targets.where((target) => !_inFlightPings.contains(target)),
    );
    if (!_probing) unawaited(_measurePings());
  }

  Future<void> _measurePings() async {
    _probing = true;
    try {
      while (mounted && _autoPingAllowed && _pendingPings.isNotEmpty) {
        final target = _pendingPings.first;
        _pendingPings.remove(target);
        await _measurePeerPing(target);
      }
    } finally {
      _probing = false;
    }
  }

  Future<void> _measurePeerPing((String, String) target) async {
    if (!_hasCurrentPeerList || _inFlightPings.contains(target)) return;
    final scope = _pingScope;
    setState(() => _inFlightPings.add(target));
    String? ping;
    try {
      ping = await widget.probePing(target.$2);
    } catch (error) {
      recordUiFailure('peers.ping', error);
    }
    if (!mounted || scope != _pingScope) return;
    setState(() {
      _inFlightPings.remove(target);
      if (_peers.any(
        (peer) =>
            peer.id == target.$1 &&
            peer.overlayAddresses.firstOrNull == target.$2,
      )) {
        _uiPings[target] = ping;
      }
    });
  }

  var _nextPage = '';
  var _loading = true;
  var _failed = false;
  int _loadedPages = 0;

  bool _telemetryChanged(api.Status before, api.Status after) =>
      before.metadata.revision != after.metadata.revision ||
      before.metadata.generatedAt != after.metadata.generatedAt ||
      before.agent.generatedAt != after.agent.generatedAt ||
      before.peerCount != after.peerCount ||
      before.agent.peerCount != after.agent.peerCount;

  @override
  void didUpdateWidget(NetworkPeerList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.status;
    final after = widget.status;
    final changed =
        peerDirectoryKey(oldWidget.client, before) !=
        peerDirectoryKey(widget.client, after);
    if (changed ||
        before.agent.snapshotState != after.agent.snapshotState ||
        before.agent.mapRevision != after.agent.mapRevision ||
        before.agent.targetMapRevision != after.agent.targetMapRevision ||
        oldWidget.fresh != widget.fresh) {
      _invalidate();
      if (changed) {
        _peers.clear();
        _expanded.clear();
        _loadedPages = 0;
      }
      _start();
    } else if (!_loading && _telemetryChanged(before, after)) {
      _start();
    }
  }

  bool get _previous =>
      widget.status.agent.snapshotState ==
      api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_PREVIOUS;

  void _invalidate() {
    _requestGeneration++;
    _pingScope++;
    _autoPingAllowed = false;
    _uiPings.clear();
    _pendingPings.clear();
    _inFlightPings.clear();
    _listSnapshot = null;
    _nextPage = '';
    _failed = false;
  }

  void _start() {
    _loading = !_previous && widget.fresh;
    if (_loading) unawaited(_load('', pages: _loadedPages));
  }

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _load(String token, {int pages = 1}) async {
    final refresh = ++_requestGeneration;
    _autoPingAllowed = false;
    final snapshot = widget.status;
    bool telemetryChanged() => _telemetryChanged(snapshot, widget.status);
    final replace = token.isEmpty;
    final peers = <api.Peer>[];
    var readPages = 0;
    try {
      do {
        final response = await widget.client
            .listPeers(
              api.ListPeersRequest(
                profile: api.ProfileRef(profileId: snapshot.activeProfileId),
                page: api.PageRequest(pageToken: token),
              ),
              widget.timeout,
            )
            .timeout(widget.timeout);
        if (!mounted || refresh != _requestGeneration || telemetryChanged()) {
          return;
        }
        final latest = widget.status;
        if (response.page.metadata.instanceId != latest.metadata.instanceId) {
          throw ClientCallFailure.protocol('listPeers', 'wrongInstance');
        }
        if (BigInt.parse(response.page.metadata.revision.toStringUnsigned()) <
            BigInt.parse(latest.metadata.revision.toStringUnsigned())) {
          throw ClientCallFailure.protocol('listPeers', 'staleRevision');
        }
        // ListPeers may observe the transition before the status stream.
        if (response.snapshotState ==
                api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_PREVIOUS &&
            latest.connectionPhase ==
                api.ConnectionPhase.CONNECTION_PHASE_CONNECTED &&
            response.mapRevision == latest.agent.mapRevision &&
            !response.targetMapRevision.isZero) {
          setState(() {
            _invalidate();
            _loading = false;
          });
          return;
        }
        if (response.snapshotState !=
            api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT) {
          throw ClientCallFailure.protocol('listPeers', 'snapshotNotCurrent');
        }
        if (response.mapRevision != latest.agent.mapRevision ||
            response.targetMapRevision != latest.agent.targetMapRevision) {
          throw ClientCallFailure.protocol('listPeers', 'mapRevisionMismatch');
        }
        if (token.isNotEmpty && response.page.nextPageToken == token) {
          throw ClientCallFailure.protocol('listPeers', 'repeatedPageToken');
        }
        peers.addAll(response.peers);
        token = response.page.nextPageToken;
        readPages++;
      } while (token.isNotEmpty && readPages < pages);
      setState(() {
        if (replace) _peers.clear();
        if (replace) _listSnapshot = snapshot;
        if (widget.mobile) {
          // A peer can move across the page boundary between two reads.
          // Preserve row order while preferring its most recent observation.
          final unique = {for (final peer in _peers) peer.id: peer};
          for (final peer in peers) {
            unique[peer.id] = peer;
          }
          _peers
            ..clear()
            ..addAll(unique.values);
        } else {
          _peers.addAll(peers);
        }
        if (replace) {
          _expanded.retainAll(peers.map((peer) => peer.id));
        }
        _loadedPages = replace ? readPages : _loadedPages + readPages;
        _nextPage = token;
        _failed = false;
        _loading = false;
      });
      unawaited(_refreshPings(snapshot, refresh));
    } catch (error) {
      if (!mounted || refresh != _requestGeneration || telemetryChanged()) {
        return;
      }
      recordUiFailure('peers.list', error);
      setState(() {
        _peers.clear();
        _invalidate();
        _expanded.clear();
        _loading = false;
        _failed = true;
      });
    } finally {
      if (mounted && refresh == _requestGeneration && telemetryChanged()) {
        _loading = true;
        unawaited(_load('', pages: _loadedPages));
      }
    }
  }

  void _request(String token) {
    setState(() {
      _failed = false;
      _loading = true;
    });
    unawaited(_load(token));
  }

  void _folders() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SharedFolders(
          client: widget.client as SharedFolderClient,
          status: widget.status,
          timeout: widget.timeout,
          peers: List.of(_peers),
        ),
      ),
    );
  }

  void _files() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => FileTransfers(
          client: widget.client as FileTransferClient,
          status: widget.status,
          timeout: widget.timeout,
          peers: List.of(_peers),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final transports = {
      if (_hasCurrentPeerList)
        for (final transport in widget.status.peerTransports)
          transport.peerId: transport,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.mobileMenu case final menu?)
          menu(
            _hasCurrentPeerList && widget.client is FileTransferClient
                ? _files
                : null,
            _hasCurrentPeerList && widget.client is SharedFolderClient
                ? _folders
                : null,
          )
        else ...[
          if (!widget.table && widget.client is SharedFolderClient)
            TextButton.icon(
              icon: const Icon(Icons.folder_shared_outlined),
              label: const Text('Общие папки'),
              onPressed: _hasCurrentPeerList ? _folders : null,
            ),
          if (!widget.table && widget.client is FileTransferClient)
            TextButton.icon(
              icon: const Icon(Icons.folder_copy_outlined),
              label: const Text('Передача файлов'),
              onPressed: _hasCurrentPeerList ? _files : null,
            ),
        ],
        if (!widget.table && widget.mobileMenu == null)
          Text(
            'Устройства активной сети EndlessNet',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        const SizedBox(height: 8),
        if (widget.table && _peers.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              dataRowMaxHeight: double.infinity,
              columns: const [
                DataColumn(label: Text('Устройство')),
                DataColumn(
                  label: Text('Статус'),
                  tooltip:
                      'Присутствие устройства по актуальному списку службы. '
                      'Онлайн не гарантирует готовность пути.',
                ),
                DataColumn(
                  label: Text('Путь'),
                  tooltip:
                      'Маршрут, выбранный службой для трафика к устройству',
                ),
                DataColumn(
                  label: Text('Пинг'),
                  tooltip: 'Последний RTT выбранного пути по измерению службы',
                ),
                DataColumn(
                  label: Text('Протокол туннеля'),
                  tooltip: 'Движок и версия протокола выбранного пути по данным службы',
                ),
                DataColumn(
                  label: Text('Пинг из UI'),
                  tooltip: 'Измерить ICMP до выбранного устройства',
                ),
                DataColumn(
                  label: Text('Потери проб'),
                  tooltip:
                      'Таймауты / завершённые служебные проверки текущего пути до устройства. '
                      'Источником служит Client, как и для RTT. При смене пути выборка сбрасывается. '
                      'Это не счётчик потерь всего трафика или отдельного ICMP из UI.',
                ),
                DataColumn(label: Text('Адрес EndlessNet')),
                DataColumn(label: Text('Полученные IP:порт')),
              ],
              rows: [
                for (final peer in _peers)
                  _peerRow(context, peer, transports[peer.id]),
              ],
            ),
          )
        else if (widget.mobile && widget.showRdp)
          for (final peer in _peers)
            Card(
              child: ListTile(
                leading: const Icon(Icons.desktop_windows_outlined),
                title: Text(deviceName(peer)),
                subtitle: Text(peer.overlayAddresses.join(', ')),
                trailing: _remoteActions(peer),
              ),
            )
        else if (widget.mobile)
          for (final peer in _peers) _mobileCard(peer, transports[peer.id])
        else if (!widget.table)
          for (final peer in _peers)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.devices_outlined),
                title: _deviceTitle(context, peer),
                trailing: _remoteActions(peer),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (peer.overlayAddresses.isNotEmpty)
                      Text(peer.overlayAddresses.join(', ')),
                    if (transports[peer.id] case final observation?)
                      Text(cryptoSuiteLabel(observation, fresh: widget.fresh)),
                  ],
                ),
              ),
            ),
        if (!_hasCurrentPeerList &&
            !_failed &&
            (!_loading || _peers.isNotEmpty))
          const Text('Список устройств обновляется…'),
        if (_loading && !_hasCurrentPeerList)
          const LinearProgressIndicator()
        else if (_failed) ...[
          const Text('Не удалось получить список устройств сети.'),
          TextButton(
            onPressed: () => _request(''),
            child: const Text('Повторить'),
          ),
        ] else if (_peers.isEmpty && _hasCurrentPeerList && _nextPage.isEmpty)
          const Text('Список устройств пуст.')
        else if (_nextPage.isNotEmpty)
          TextButton(
            onPressed: _loading || !_hasCurrentPeerList
                ? null
                : () => _request(_nextPage),
            child: const Text('Показать ещё'),
          ),
      ],
    );
  }

  Widget _mobileCard(api.Peer peer, api.PeerTransportStatus? observation) {
    final path =
        observation?.selectedPath ?? api.PathKind.PATH_KIND_UNSPECIFIED;
    final selected =
        observation != null &&
            observation.hasSelectedCandidate() &&
            observation.selectedCandidate.kind == path
        ? observation.selectedCandidate
        : null;
    final route = switch (path) {
      api.PathKind.PATH_KIND_DIRECT => 'Direct',
      api.PathKind.PATH_KIND_RELAY => 'Relay',
      _ => 'Путь не подтверждён',
    };
    final online = _presence(peer).label;
    return Card(
      child: ExpansionTile(
        key: PageStorageKey(peer.id),
        title: Text(deviceName(peer)),
        subtitle: Text([online, route, ...peer.overlayAddresses].join(' · ')),
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          if (observation != null) ?directSearchLabel(observation),
          Text('Протокол  ${_protocol(observation, path)}'),
          if (observation != null)
            Text(cryptoSuiteLabel(observation, fresh: widget.fresh)),
          Text('Задержка  ${_ping(selected)}'),
          Text('Потери  ${_packetLoss(selected)}'),
          if (selected != null && selected.endpoint.isNotEmpty)
            SelectableText(selected.endpoint),
          if (observation != null && observation.hasDirectAttempt())
            DirectAttemptDetails(attempt: observation.directAttempt),
          ?_remoteActions(peer),
          if (_hasCurrentPeerList && widget.client is FileTransferClient)
            TextButton.icon(
              icon: const Icon(Icons.send_outlined),
              label: const Text('Передать файл'),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => FileTransfers(
                    client: widget.client as FileTransferClient,
                    status: widget.status,
                    timeout: widget.timeout,
                    peers: [peer],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  DataRow _peerRow(
    BuildContext context,
    api.Peer peer,
    api.PeerTransportStatus? status,
  ) {
    final freshPage = identical(_listSnapshot, widget.status);
    final observation =
        status ??
        (freshPage && peer.hasTransport() && peer.transport.peerId == peer.id
            ? peer.transport
            : null);
    final path =
        observation?.selectedPath ??
        (freshPage ? peer.selectedPath : api.PathKind.PATH_KIND_UNSPECIFIED);
    final selected =
        observation != null &&
            observation.hasSelectedCandidate() &&
            observation.selectedCandidate.kind == path &&
            (path == api.PathKind.PATH_KIND_DIRECT ||
                path == api.PathKind.PATH_KIND_RELAY)
        ? observation.selectedCandidate
        : null;
    final expanded = _expanded.contains(peer.id);
    final name = deviceName(peer);
    final address = peer.overlayAddresses.firstOrNull;
    final target = address == null ? null : (peer.id, address);
    void toggle() => setState(() {
      if (expanded) {
        _expanded.remove(peer.id);
      } else {
        _expanded.add(peer.id);
      }
    });
    final searchLabel = observation == null
        ? null
        : directSearchLabel(
            observation,
            style: Theme.of(context).textTheme.bodySmall,
          );
    return DataRow(
      key: ValueKey(peer.id),
      cells: [
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                expanded: expanded,
                child: IconButton(
                  tooltip:
                      '${expanded ? 'Свернуть' : 'Раскрыть'} диагностику Direct — $name',
                  onPressed: _hasCurrentPeerList ? toggle : null,
                  icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
                ),
              ),
              Text(name),
              ?_remoteActions(peer),
            ],
          ),
          onTap: _hasCurrentPeerList ? toggle : null,
        ),
        DataCell(Text(_presence(peer).label)),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(switch (path) {
                api.PathKind.PATH_KIND_DIRECT => 'Direct',
                api.PathKind.PATH_KIND_RELAY => 'Relay',
                _
                    when _hasCurrentPeerList &&
                        peer.selectionReasonKey ==
                            'client.transport.no_endpoint' =>
                  'Нет актуального эндпоинта',
                _ => 'Не подтверждён',
              }),
              if (path == api.PathKind.PATH_KIND_DIRECT &&
                  selected != null &&
                  selected.endpoint.isNotEmpty)
                SelectableText('К ${selected.endpoint}'),
              ?searchLabel,
              if (expanded && observation != null)
                Text(cryptoSuiteLabel(observation, fresh: widget.fresh)),
              if (expanded && _hasCurrentPeerList)
                DirectAttemptDetails(
                  attempt:
                      observation != null &&
                          observation.searchState ==
                              api
                                  .TransportSearchState
                                  .TRANSPORT_SEARCH_STATE_SEARCHING &&
                          observation.hasDirectAttempt()
                      ? observation.directAttempt
                      : null,
                ),
            ],
          ),
        ),
        DataCell(Text(_ping(selected))),
        DataCell(Text(_protocol(observation, path))),
        DataCell(
          target == null
              ? const Text('—')
              : Tooltip(
                  message: 'Измерить пинг — $name',
                  child: TextButton(
                    onPressed:
                        !_hasCurrentPeerList || _inFlightPings.contains(target)
                        ? null
                        : () => _measurePeerPing(target),
                    child: Text(
                      _inFlightPings.contains(target)
                          ? 'Замер…'
                          : _uiPings.containsKey(target)
                          ? _uiPings[target] ?? '—'
                          : 'Проверить',
                    ),
                  ),
                ),
        ),
        DataCell(Text(_packetLoss(selected))),
        DataCell(
          SelectableText(
            peer.overlayAddresses.isEmpty
                ? '—'
                : peer.overlayAddresses.join(', '),
          ),
        ),
        DataCell(SelectableText(_hasCurrentPeerList ? _endpoints(peer) : '—')),
      ],
    );
  }

  String _packetLoss(api.PathCandidate? selected) {
    if (selected == null || !selected.hasProbeStatistics()) {
      return 'Нет замеров';
    }
    final stats = selected.probeStatistics;
    final total = BigInt.parse(stats.completed.toStringUnsigned());
    final lost = BigInt.parse(stats.timedOut.toStringUnsigned());
    if (total == BigInt.zero || lost > total) return 'Нет замеров';
    final tenths = (lost * BigInt.from(1000) + total ~/ BigInt.two) ~/ total;
    return '${tenths ~/ BigInt.from(10)}.${tenths % BigInt.from(10)}% ($lost/$total)';
  }

  String _protocol(api.PeerTransportStatus? observation, api.PathKind path) {
    if (observation == null ||
        (path != api.PathKind.PATH_KIND_DIRECT &&
            path != api.PathKind.PATH_KIND_RELAY) ||
        observation.engine.isEmpty ||
        observation.protocolVersion.isEmpty) {
      return '—';
    }
    final engine = switch (observation.engine) {
      'wireguard' => 'WireGuard',
      'amneziawg' => 'AmneziaWG',
      final name => name,
    };
    return '$engine ${observation.protocolVersion}';
  }

  String _ping(api.PathCandidate? selected) {
    if (selected != null && selected.hasRtt()) {
      final rtt = selected.rtt;
      final ms = rtt.seconds.toInt() * 1000 + (rtt.nanos / 1000000).round();
      return ms == 0 && rtt.nanos > 0 ? '<1 мс' : '$ms мс';
    }
    return '—';
  }

  String _endpoints(api.Peer peer) {
    final endpoints = {
      for (final candidate in peer.candidates)
        if (candidate.kind == api.PathKind.PATH_KIND_DIRECT &&
            candidate.endpoint.isNotEmpty)
          candidate.endpoint,
    };
    return endpoints.isEmpty ? '—' : endpoints.join('\n');
  }
}
