import '../mcp/protocol.dart' show recordUiFailure;

import 'dart:async';
import 'dart:io';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/material.dart';

import '../client/call_failure.dart';
import '../client/connectivity_client.dart';
import '../client/file_transfer_client.dart';
import '../client/remote_access_client.dart';
import '../remote_access/remote_page.dart';
import '../connectivity/direct_search_label.dart';
import '../connectivity/direct_attempt_details.dart';

import 'overlay_ping.dart';
import 'file_transfers.dart';
import 'shared_folders.dart';

class NetworkPeerList extends StatefulWidget {
  const NetworkPeerList({
    super.key,
    required this.client,
    required this.timeout,
    required this.status,
    this.remoteProtocols = const {},
    this.table = false,
    this.probePing = probeOverlayPing,
  });

  final Future<String?> Function(String) probePing;
  final bool table;
  final PeerClient client;
  final Duration timeout;
  final api.Status status;
  final Set<api.RemoteAccessProtocol> remoteProtocols;

  @override
  State<NetworkPeerList> createState() => _NetworkPeerListState();
}

class _NetworkPeerListState extends State<NetworkPeerList> {
  final _peers = <api.Peer>[];
  final _expanded = <String>{};
  final _uiPings = <(String, String), String?>{};
  final _pingCounts = <(String, String), ({int sent, int lost})>{};
  final _pendingPings = <(String, String)>{};
  final _inFlightPings = <(String, String)>{};
  int _pingRefresh = 0;
  int _pingScope = 0;
  bool _autoPingAllowed = false;
  bool _probing = false;
  api.Status? _listSnapshot;

  bool _samePingScope(api.Status left, api.Status right) =>
      left.activeProfileId == right.activeProfileId &&
      left.network.id == right.network.id &&
      left.metadata.instanceId == right.metadata.instanceId;

  RemoteMachineActions? _remoteActions(api.Peer peer) {
    final client = widget.client;
    if (!Platform.isWindows ||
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
    _pingCounts.removeWhere((key, _) => !targets.contains(key));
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
          refresh != _pingRefresh ||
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
    if (_inFlightPings.contains(target)) return;
    final scope = _pingScope;
    setState(() => _inFlightPings.add(target));
    String? ping;
    var measured = false;
    try {
      ping = await widget.probePing(target.$2);
      measured = true;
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
        if (measured) {
          final counts = _pingCounts[target] ?? (sent: 0, lost: 0);
          _pingCounts[target] = (
            sent: counts.sent + 1,
            lost: counts.lost + (ping == null ? 1 : 0),
          );
        }
      }
    });
  }

  var _nextPage = '';
  var _loading = true;
  var _failed = false;
  int _loadedPages = 0;

  @override
  void didUpdateWidget(NetworkPeerList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scopeChanged = !_samePingScope(oldWidget.status, widget.status);
    if (scopeChanged) {
      _pingScope++;
      _uiPings.clear();
      _pingCounts.clear();
      _pendingPings.clear();
      _inFlightPings.clear();
    }
    if (widget.table &&
        !_loading &&
        (scopeChanged ||
            oldWidget.status.metadata.generatedAt !=
                widget.status.metadata.generatedAt)) {
      _loading = true;
      unawaited(_load('', pages: _loadedPages));
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load(''));
  }

  Future<void> _load(String token, {int pages = 1}) async {
    final refresh = ++_pingRefresh;
    _autoPingAllowed = false;
    final snapshot = widget.status;
    bool superseded() =>
        widget.table &&
        (!_samePingScope(snapshot, widget.status) ||
            snapshot.metadata.generatedAt !=
                widget.status.metadata.generatedAt);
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
        if (!mounted) return;
        if (response.snapshotState !=
            api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT) {
          throw ClientCallFailure.protocol('listPeers', 'snapshotNotCurrent');
        }
        final latest = widget.status;
        if (response.mapRevision != latest.agent.mapRevision ||
            response.targetMapRevision != latest.agent.targetMapRevision) {
          throw ClientCallFailure.protocol('listPeers', 'mapRevisionMismatch');
        }
        if (response.page.metadata.instanceId != latest.metadata.instanceId) {
          throw ClientCallFailure.protocol('listPeers', 'wrongInstance');
        }
        if (BigInt.parse(response.page.metadata.revision.toStringUnsigned()) <
            BigInt.parse(latest.metadata.revision.toStringUnsigned())) {
          throw ClientCallFailure.protocol('listPeers', 'staleRevision');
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
        _peers.addAll(peers);
        if (replace && !superseded()) {
          _expanded.retainAll(peers.map((peer) => peer.id));
        }
        _loadedPages = replace ? readPages : _loadedPages + readPages;
        _nextPage = token;
        _failed = false;
        _loading = false;
      });
      if (!superseded()) unawaited(_refreshPings(snapshot, refresh));
    } catch (error) {
      if (!mounted || superseded()) return;
      recordUiFailure('peers.list', error);
      setState(() {
        _peers.clear();
        _listSnapshot = null;
        _expanded.clear();
        _uiPings.clear();
        _pendingPings.clear();
        _nextPage = '';
        _loading = false;
        _failed = true;
      });
    } finally {
      if (mounted && superseded()) {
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

  @override
  Widget build(BuildContext context) {
    final transports = {
      if (widget.table)
        for (final transport in widget.status.peerTransports)
          transport.peerId: transport,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!widget.table && widget.client is SharedFolderClient)
          TextButton.icon(
            icon: const Icon(Icons.folder_shared_outlined),
            label: const Text('Общие папки'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => SharedFolders(
                  client: widget.client as SharedFolderClient,
                  status: widget.status,
                  timeout: widget.timeout,
                  peers: List.of(_peers),
                ),
              ),
            ),
          ),
        if (!widget.table && widget.client is FileTransferClient)
          TextButton.icon(
            icon: const Icon(Icons.folder_copy_outlined),
            label: const Text('Передача файлов'),
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => FileTransfers(
                  client: widget.client as FileTransferClient,
                  status: widget.status,
                  timeout: widget.timeout,
                  peers: List.of(_peers),
                ),
              ),
            ),
          ),
        if (!widget.table)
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
                  label: Text('Потери ICMP'),
                  tooltip:
                      'Доля ICMP-проверок без ответа и их число / всего проверок '
                      'до устройства за время открытия таблицы. Включает смены Direct/Relay. '
                      'Ошибки запуска проверки не учитываются.',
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
        else if (!widget.table)
          for (final peer in _peers)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const Icon(Icons.devices_outlined),
                title: Text(peer.hostname.isEmpty ? peer.id : peer.hostname),
                trailing: _remoteActions(peer),
                subtitle: peer.overlayAddresses.isEmpty
                    ? null
                    : Text(peer.overlayAddresses.join(', ')),
              ),
            ),
        if (_loading)
          const LinearProgressIndicator()
        else if (_failed) ...[
          const Text('Не удалось получить список устройств сети.'),
          TextButton(
            onPressed: () => _request(''),
            child: const Text('Повторить'),
          ),
        ] else if (_peers.isEmpty)
          const Text('Вам пока недоступны другие устройства в этой сети.')
        else if (_nextPage.isNotEmpty)
          TextButton(
            onPressed: () => _request(_nextPage),
            child: const Text('Показать ещё'),
          ),
      ],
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
    final expanded = _expanded.contains(peer.id);
    final name = peer.hostname.isEmpty ? peer.id : peer.hostname;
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
                  onPressed: toggle,
                  icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
                ),
              ),
              Text(name),
              ?_remoteActions(peer),
            ],
          ),
          onTap: toggle,
        ),
        DataCell(
          Text(
            !freshPage
                ? 'Неизвестно'
                : peer.selectionReasonKey == 'client.transport.no_endpoint'
                ? 'Офлайн'
                : 'Онлайн',
          ),
        ),
        DataCell(
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(switch (path) {
                api.PathKind.PATH_KIND_DIRECT => 'Direct',
                api.PathKind.PATH_KIND_RELAY => 'Relay',
                _
                    when peer.selectionReasonKey ==
                        'client.transport.no_endpoint' =>
                  'Нет актуального эндпоинта',
                _ => 'Не подтверждён',
              }),
              if (freshPage &&
                  path == api.PathKind.PATH_KIND_DIRECT &&
                  peer.selectedPath == path &&
                  peer.selectedEndpoint.isNotEmpty)
                SelectableText('К ${peer.selectedEndpoint}'),
              ?searchLabel,
              if (expanded)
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
        DataCell(Text(_ping(peer, path))),
        DataCell(Text(_protocol(observation, path))),
        DataCell(
          target == null
              ? const Text('—')
              : Tooltip(
                  message: 'Измерить пинг — $name',
                  child: TextButton(
                    onPressed: !freshPage || _inFlightPings.contains(target)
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
        DataCell(Text(_packetLoss(target))),
        DataCell(
          SelectableText(
            peer.overlayAddresses.isEmpty
                ? '—'
                : peer.overlayAddresses.join(', '),
          ),
        ),
        DataCell(SelectableText(_endpoints(peer))),
      ],
    );
  }

  String _packetLoss((String, String)? target) {
    final counts = _pingCounts[target];
    if (counts == null) return '—';
    final percent = (100 * counts.lost / counts.sent).toStringAsFixed(1);
    return '$percent% (${counts.lost}/${counts.sent})';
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

  String _ping(api.Peer peer, api.PathKind path) {
    if (path != peer.selectedPath ||
        (path != api.PathKind.PATH_KIND_DIRECT &&
            path != api.PathKind.PATH_KIND_RELAY)) {
      return '—';
    }
    for (final candidate in peer.candidates) {
      if (candidate.kind != path || !candidate.hasRtt()) continue;
      if (path == api.PathKind.PATH_KIND_DIRECT &&
          (peer.selectedEndpoint.isEmpty ||
              candidate.endpoint != peer.selectedEndpoint)) {
        continue;
      }
      final rtt = candidate.rtt;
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
