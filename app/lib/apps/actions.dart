import 'dart:io';

import 'package:flutter/material.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import '../client/connectivity_client.dart';
import 'registry.dart';

typedef Target = ({String id, String name, String address});
typedef Scope = ({
  String profile,
  String network,
  String node,
  String account,
  String instance,
  String revision,
});
Scope scope(api.Status s) => (
  profile: s.activeProfileId,
  network: s.network.id,
  node: s.nodeId,
  account: s.accountId,
  instance: s.metadata.instanceId,
  revision: s.agent.mapRevision.toString(),
);
Iterable<Target> addresses(api.Peer peer) sync* {
  if (peer.id.isEmpty) return;
  for (final address in peer.overlayAddresses.toSet()) {
    yield (id: peer.id, name: peer.hostname, address: address);
  }
}

bool matches(ActionSpec action, Target t) {
  final ip = InternetAddress.tryParse(t.address);
  return ip != null &&
      ip.address.toLowerCase() == t.address.toLowerCase() &&
      ip != InternetAddress.anyIPv4 &&
      ip != InternetAddress.anyIPv6 &&
      !ip.isLoopback &&
      !ip.isMulticast &&
      !ip.isLinkLocal &&
      (action.condition == 'address' ||
          ip.type == InternetAddressType.IPv4 && action.condition == 'ipv4' ||
          ip.type == InternetAddressType.IPv6 && action.condition == 'ipv6');
}

Future<List<Target>> targets(
  PeerClient client,
  Scope expected,
  Duration limit,
) async {
  final statusClient = client as ConnectivityClient;
  Future<api.Status> check() async {
    final s = await statusClient.status(limit).timeout(limit);
    if (scope(s) != expected ||
        s.controlState == api.ControlState.CONTROL_STATE_NOT_REGISTERED ||
        s.serviceState == api.ServiceState.SERVICE_STATE_NEEDS_ENROLLMENT ||
        s.failures.any(
          (f) =>
              f.reasonKey == 'client.connection.permission_revoked' ||
              f.reasonKey == 'client.connection.registration_revoked',
        ) ||
        s.activeProfileId.isEmpty ||
        s.network.id.isEmpty ||
        s.nodeId.isEmpty ||
        s.agent.nodeId != s.nodeId ||
        s.agent.networkId != s.network.id ||
        s.agent.mapRevision.isZero ||
        s.agent.snapshotState !=
            api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT ||
        s.agent.mapRevision != s.agent.targetMapRevision ||
        s.connectionPhase != api.ConnectionPhase.CONNECTION_PHASE_CONNECTED ||
        s.userDisconnected ||
        s.agent.connectionPaused ||
        s.serviceState == api.ServiceState.SERVICE_STATE_POLICY_BLOCKED ||
        s.controlState == api.ControlState.CONTROL_STATE_POLICY_BLOCKED) {
      throw StateError('stale');
    }
    return s;
  }

  final s = await check();
  final result = <Target>[];
  final seen = <String>{};
  final peerIds = <String>{};
  final byAddress = <InternetAddress, String>{};
  var token = '';
  do {
    if (!seen.add(token)) throw StateError('page');
    final r = await client
        .listPeers(
          api.ListPeersRequest(
            profile: api.ProfileRef(profileId: expected.profile),
            page: api.PageRequest(pageToken: token),
          ),
          limit,
        )
        .timeout(limit);
    if (r.snapshotState != s.agent.snapshotState ||
        r.mapRevision != s.agent.mapRevision ||
        r.targetMapRevision != s.agent.targetMapRevision ||
        r.page.metadata.instanceId != expected.instance ||
        r.page.metadata.revision < s.metadata.revision) {
      throw StateError('stale');
    }
    for (final p in r.peers) {
      if (p.id.isEmpty || !peerIds.add(p.id)) throw StateError('peer');
      for (final t in addresses(p)) {
        final ip = InternetAddress.tryParse(t.address);
        if (ip == null || byAddress.putIfAbsent(ip, () => t.id) != t.id) {
          throw StateError('address');
        }
        result.add(t);
      }
    }
    token = r.page.nextPageToken;
  } while (token.isNotEmpty);
  await check();
  return result;
}

void notice(BuildContext context, String message) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

Future<T?> choose<T extends Object>(
  BuildContext context,
  String title,
  List<T> items,
  String Function(T) label,
) => showDialog<T>(
  context: context,
  builder: (ctx) => SimpleDialog(
    title: Text(title),
    children: [
      if (items.isEmpty)
        const Padding(
          padding: EdgeInsets.all(20),
          child: Text('Нет доступных вариантов'),
        ),
      for (final item in items)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, item),
          child: Text(label(item)),
        ),
    ],
  ),
);
Future<({String executable, List<String> arguments})> checkedInvocation(
  AppRegistry registry,
  DesktopApp app,
  ActionSpec action,
  PeerClient client,
  Scope expected,
  Duration limit,
  Target selected,
) async {
  if (!matches(action, selected) || !app.actions.contains(action)) {
    throw StateError('action');
  }
  final peers = await targets(client, expected, limit).timeout(limit);
  if (!peers.contains(selected) ||
      !await registry.current(app).timeout(limit)) {
    throw StateError('stale');
  }
  return (
    executable: app.binary.absolute.path,
    arguments: [action.id, selected.address],
  );
}

Future<void> launch(
  BuildContext context,
  AppRegistry registry,
  DesktopApp app,
  ActionSpec action,
  PeerClient client,
  Scope expected,
  Duration limit, {
  Target? selected,
}) async {
  try {
    if (selected == null) {
      final options = await targets(client, expected, limit).timeout(limit);
      if (!context.mounted) return;
      selected = await choose(
        context,
        'Выберите устройство',
        options.where((t) => matches(action, t)).toList(),
        (t) => '${t.name} · ${t.address}',
      );
      if (selected == null) return;
    }
    final invocation = await checkedInvocation(
      registry,
      app,
      action,
      client,
      expected,
      limit,
      selected,
    );
    if (!context.mounted) return;
    await Process.start(
      invocation.executable,
      invocation.arguments,
      mode: ProcessStartMode.detached,
      workingDirectory: app.binary.parent.path,
      includeParentEnvironment: false,
      environment: {
        for (final e in Platform.environment.entries)
          if ({
            'SYSTEMROOT',
            'WINDIR',
            'TEMP',
            'TMP',
            'USERPROFILE',
            'APPDATA',
            'LOCALAPPDATA',
            'USERNAME',
            'USERDOMAIN',
            'HOMEDRIVE',
            'HOMEPATH',
            'PROGRAMDATA',
            'PROGRAMFILES',
          }.contains(e.key.toUpperCase()))
            e.key: e.value,
      },
    );
  } catch (_) {
    if (context.mounted) {
      notice(
        context,
        'Запуск не выполнен. Проверьте приложение и выберите устройство заново.',
      );
    }
  }
}

class AppActions extends StatelessWidget {
  const AppActions(
    this.client,
    this.status,
    this.peer,
    this.limit, {
    super.key,
  });
  final PeerClient client;
  final api.Status status;
  final api.Peer peer;
  final Duration limit;
  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(Icons.apps),
    tooltip: 'Действия приложений',
    onPressed: () async {
      final expected = scope(status);
      final options = addresses(peer).toList();
      final registry = AppRegistry.desktop!;
      try {
        final apps = await registry.scan();
        if (!context.mounted) return;
        final choice = await choose(context, 'Действия приложений', [
          for (final app in apps)
            for (final action in app.actions)
              if (options.where((t) => matches(action, t)).firstOrNull
                  case final selected?)
                (app, action, selected),
        ], (pair) => '${pair.$1.name} · ${pair.$2.title} (${pair.$1.id})');
        if (choice != null && context.mounted) {
          await launch(
            context,
            registry,
            choice.$1,
            choice.$2,
            client,
            expected,
            limit,
            selected: choice.$3,
          );
        }
      } catch (_) {
        if (context.mounted) {
          notice(context, 'Не удалось прочитать список приложений.');
        }
      }
    },
  );
}
