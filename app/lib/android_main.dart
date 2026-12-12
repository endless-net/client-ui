import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:grpc/grpc.dart' as grpc;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import 'app/managed_settings_screen.dart';
import 'dashboard/peer_list.dart';
import 'dashboard/device_name.dart';
import 'client/connectivity_client.dart';
import 'client/remote_access_client.dart';
import 'client/file_transfer_client.dart';

class _AndroidSettings
    implements
        SettingsClient,
        PeerClient,
        FileTransferClient,
        RemoteAccessClient,
        SharedFolderClient {
  grpc.ClientChannel? _remote;
  @override
  RemoteAccessRequests get remoteAccess =>
      PipeRemoteAccess(api.ClientServiceClient(_remote!));

  Future<void> attach() async {
    if (_remote != null) return;
    final path = await channel.invokeMethod<String>('remoteSocket');
    if (path == null) return;
    _remote ??= grpc.ClientChannel(
      InternetAddress(path, type: InternetAddressType.unix),
      port: 0,
      options: const grpc.ChannelOptions(
        credentials: grpc.ChannelCredentials.insecure(),
      ),
    );
  }

  void detach() {
    final old = _remote;
    _remote = null;
    if (old != null) unawaited(old.terminate());
  }

  _AndroidSettings(this.channel);
  final MethodChannel channel;
  Future<Uint8List> _rpc(
    String method,
    List<int> bytes,
    Duration timeout,
  ) async {
    final result = await channel
        .invokeMethod<Uint8List>('settingsRpc', {
          'method': method,
          'data': Uint8List.fromList(bytes),
        })
        .timeout(timeout);
    if (result == null) throw StateError('unconfirmed');
    return result;
  }

  @override
  Future<api.FileDelivery> getFile(
    api.GetFileTransferRequest request,
    Duration timeout,
  ) async => api.GetFileTransferResponse.fromBuffer(
    await _rpc('getFile', request.writeToBuffer(), timeout),
  ).transfer;
  @override
  Future<api.ListFileTransfersResponse> listFileTransfers(
    api.ListFileTransfersRequest request,
    Duration timeout,
  ) async => api.ListFileTransfersResponse.fromBuffer(
    await _rpc('listFileTransfers', request.writeToBuffer(), timeout),
  );
  @override
  Future<api.FileDelivery> sendFile(
    api.StartFileTransferRequest request,
    Duration timeout,
  ) async => api.StartFileTransferResponse.fromBuffer(
    await _rpc('sendFile', request.writeToBuffer(), timeout),
  ).transfer;
  @override
  Future<api.FileDelivery> acceptFile(
    api.AcceptFileTransferRequest request,
    Duration timeout,
  ) async => api.AcceptFileTransferResponse.fromBuffer(
    await _rpc('acceptFile', request.writeToBuffer(), timeout),
  ).transfer;
  @override
  Future<api.FileDelivery> cancelFile(
    api.CancelFileTransferRequest request,
    Duration timeout,
  ) async => api.CancelFileTransferResponse.fromBuffer(
    await _rpc('cancelFile', request.writeToBuffer(), timeout),
  ).transfer;
  @override
  Future<api.SharedFileResult> operateOnFile(
    api.StartSharedFileOperationRequest request,
    Duration timeout,
  ) async => api.StartSharedFileOperationResponse.fromBuffer(
    await _rpc('operateOnFile', request.writeToBuffer(), timeout),
  ).result;
  @override
  Future<api.SharedFileResult> sharedFileResult(
    api.GetSharedFileResultRequest request,
    Duration timeout,
  ) async => api.GetSharedFileResultResponse.fromBuffer(
    await _rpc('sharedFileResult', request.writeToBuffer(), timeout),
  ).result;
  @override
  Future<api.ListSharedFolderEntriesResponse> browseFolder(
    api.ListSharedFolderEntriesRequest request,
    Duration timeout,
  ) async => api.ListSharedFolderEntriesResponse.fromBuffer(
    await _rpc('browseFolder', request.writeToBuffer(), timeout),
  );
  @override
  Future<api.ListSharedFolderGrantsResponse> listFolders(
    api.ListSharedFolderGrantsRequest request,
    Duration timeout,
  ) async => api.ListSharedFolderGrantsResponse.fromBuffer(
    await _rpc('listFolders', request.writeToBuffer(), timeout),
  );
  @override
  Future<api.SharedFolderGrant> setFolder(
    api.SetSharedFolderGrantRequest request,
    Duration timeout,
  ) async => api.SetSharedFolderGrantResponse.fromBuffer(
    await _rpc('setFolder', request.writeToBuffer(), timeout),
  ).grant;
  @override
  Future<api.SharedFolderGrant> revokeFolder(
    api.RevokeSharedFolderGrantRequest request,
    Duration timeout,
  ) async => api.RevokeSharedFolderGrantResponse.fromBuffer(
    await _rpc('revokeFolder', request.writeToBuffer(), timeout),
  ).grant;
  @override
  Future<api.Status> status([
    Duration timeout = const Duration(seconds: 12),
  ]) async => api.GetStatusResponse.fromBuffer(
    await _rpc('status', api.GetStatusRequest().writeToBuffer(), timeout),
  ).status;

  @override
  Future<api.ListPeersResponse> listPeers(
    api.ListPeersRequest r,
    Duration timeout,
  ) async {
    final request = r.deepCopy();
    request.page.pageSize = 4;
    return api.ListPeersResponse.fromBuffer(
      await _rpc('peers', request.writeToBuffer(), timeout),
    );
  }

  @override
  Future<api.ListManagedSettingsResponse> listSettings(
    api.ListManagedSettingsRequest r,
    Duration timeout,
  ) async => api.ListManagedSettingsResponse.fromBuffer(
    await _rpc('list', r.writeToBuffer(), timeout),
  );
  @override
  Future<void> setPreferences(
    api.SetPreferencesRequest r,
    Duration timeout,
  ) async {
    final result = api.SetPreferencesResponse.fromBuffer(
      await _rpc('set', r.writeToBuffer(), timeout),
    );
    if (!result.hasChange()) throw StateError('unconfirmed');
  }

  @override
  Future<void> resetPreferences(
    api.ResetPreferencesRequest r,
    Duration timeout,
  ) async {
    final result = api.ResetPreferencesResponse.fromBuffer(
      await _rpc('reset', r.writeToBuffer(), timeout),
    );
    if (!result.hasChange()) throw StateError('unconfirmed');
  }
}

class AndroidClient extends StatefulWidget {
  const AndroidClient({super.key});

  @override
  State<AndroidClient> createState() => _AndroidClientState();
}

class _AndroidClientState extends State<AndroidClient> {
  static const channel = MethodChannel('net.endlessnet/client');
  final client = _AndroidSettings(channel);
  api.Status? snapshot;
  bool reading = false;
  int epoch = 0;

  Future<void> readPeers() async {
    if (reading) return;
    reading = true;
    final token = epoch;
    api.Status? next;
    try {
      final current = await client.status();
      if (current.hostname == androidEnrollmentPlaceholder &&
          model == 'Android') {
        final value = (await channel.invokeMethod<String>('deviceName'))
            ?.trim();
        if (value != null && value.isNotEmpty) model = value;
      }
      try {
        await client.attach();
        if (!mounted || token != epoch) {
          client.detach();
          return;
        }
      } on PlatformException {
        // The peer directory is still usable if RDP is unavailable.
        client.detach();
      }
      if (current.agent.snapshotState ==
          api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT) {
        next = current;
      }
    } catch (_) {
      // A stale directory must never remain actionable.
    } finally {
      reading = false;
      if (mounted && token == epoch) setState(() => snapshot = next);
    }
  }

  String? available;
  String? version;
  String? updateHint;
  bool checking = false;

  Future<void> checkUpdate({bool install = false}) async {
    if (checking) return;
    setState(() {
      checking = true;
      updateHint = install
          ? 'Загрузка и проверка APK…'
          : 'Проверяем обновления…';
    });
    try {
      if (install) {
        final state = await channel.invokeMethod<String>('installUpdate', {
          'tag': available,
        });
        updateHint = state == 'permission'
            ? 'Разрешите установку из EndlessNet и повторите загрузку.'
            : 'Подтвердите установку в Android.';
      } else {
        final release = await channel.invokeMapMethod<String, String?>(
          'checkUpdate',
        );
        if (release == null) throw StateError('release');
        version = release['current'];
        available = release['tag'];
        updateHint = available == null
            ? 'Установлена последняя версия'
            : 'Доступна версия $available';
      }
    } catch (_) {
      updateHint = install
          ? 'Не удалось проверить или установить APK.'
          : 'Не удалось проверить обновления.';
      available = null;
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  late final Timer timer;
  String model = 'Android';
  String status = 'IDLE';
  bool registered = false;
  bool loginReady = false;

  Future<void> enroll() async {
    final model =
        (await channel.invokeMethod<String>('deviceName'))?.trim() ?? '';
    if (!mounted) return;
    var name = model.isEmpty ? 'Android' : model;
    final form = GlobalKey<FormState>();
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Имя устройства'),
        content: Form(
          key: form,
          child: TextFormField(
            initialValue: name,
            autofocus: true,
            onChanged: (value) => name = value.trim(),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty ||
                  RegExp(r'[\x00-\x1f\x7f-\x9f]').hasMatch(text)) {
                return 'Введите имя устройства';
              }
              if (utf8.encode(text).length > 128) {
                return 'Сократите имя устройства';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(context, name);
            },
            child: const Text('Продолжить'),
          ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    await channel.invokeMethod<void>('enroll', {'name': chosen});
    if (mounted) await readStatus();
  }

  Future<void> readStatus() async {
    final result = await channel.invokeMapMethod<String, Object?>('status');
    if (!mounted || result == null) return;
    final next = result['state'] as String;
    final nextRegistered = result['registered'] == true;
    final nextLoginReady = result['loginReady'] == true;
    if (next == 'VPN_INTERFACE_READY' && nextRegistered) {
      unawaited(readPeers());
    } else {
      client.detach();
      epoch++;
      snapshot = null;
    }
    if (status == next &&
        registered == nextRegistered &&
        loginReady == nextLoginReady) {
      return;
    }
    setState(() {
      status = next;
      registered = nextRegistered;
      loginReady = nextLoginReady;
    });
  }

  Future<void> invoke(String method) async {
    await channel.invokeMethod<void>(method);
    await readStatus();
  }

  @override
  void initState() {
    super.initState();
    unawaited(readStatus());
    unawaited(checkUpdate());
    timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(readStatus()),
    );
  }

  @override
  void dispose() {
    client.detach();
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final busy = status == 'ENROLLING' || status == 'AWAITING_LOGIN';
    final vpn = status == 'VPN_CONNECTING' || status == 'VPN_INTERFACE_READY';
    final label = switch (status) {
      'VPN_INTERFACE_READY' => 'Сетевой интерфейс активен',
      'VPN_CONNECTING' => 'Подключение…',
      'AWAITING_LOGIN' => 'Подтвердите вход в браузере',
      'ENROLLING' => 'Регистрация устройства…',
      'ERROR' => 'Операцию не удалось завершить. Повторите попытку.',
      _ =>
        registered ? 'Устройство зарегистрировано' : 'Добавьте это устройство',
    };
    return Scaffold(
      appBar: AppBar(title: const Text('EndlessNet')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(label, style: Theme.of(context).textTheme.titleLarge),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.system_update),
            title: Text(version == null ? 'Обновления' : 'EndlessNet $version'),
            subtitle: Text(updateHint ?? ''),
            trailing: IconButton(
              tooltip: 'Проверить обновления',
              icon: const Icon(Icons.refresh),
              onPressed: checking ? null : () => checkUpdate(),
            ),
          ),
          if (available != null)
            OutlinedButton(
              onPressed: checking ? null : () => checkUpdate(install: true),
              child: Text('Скачать и установить $available'),
            ),
          if (registered)
            ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('Управляемые настройки'),
              onTap: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => ManagedSettingsScreen(
                      client: client,
                      profileId: '',
                      instanceId: null,
                      timeout: const Duration(seconds: 15),
                    ),
                  ),
                );
                await channel.invokeMethod<void>('settingsClose');
              },
            ),
          const SizedBox(height: 16),
          if (loginReady)
            FilledButton(
              onPressed: () => invoke('login'),
              child: const Text('Войти'),
            )
          else if (registered)
            FilledButton(
              onPressed: () => invoke(vpn ? 'disconnect' : 'connect'),
              child: Text(vpn ? 'Отключиться' : 'Подключиться'),
            )
          else
            FilledButton(
              onPressed: busy ? null : enroll,
              child: const Text('Добавить устройство'),
            ),
          if (status == 'VPN_INTERFACE_READY') ...[
            const SizedBox(height: 16),
            if (snapshot case final current?) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.smartphone),
                title: Text(
                  current.hostname == androidEnrollmentPlaceholder
                      ? model
                      : current.hostname,
                ),
                subtitle: Text(
                  [
                    'Это устройство',
                    ...current.overlayAddresses,
                    if (current.hostname == androidEnrollmentPlaceholder)
                      'Имя при регистрации — ${current.hostname}',
                  ].join(' · '),
                ),
              ),
              NetworkPeerList(
                key: ValueKey((
                  current.activeProfileId,
                  current.metadata.instanceId,
                  current.agent.mapRevision,
                )),
                client: client,
                status: current,
                mobile: true,
                remoteProtocols: client._remote == null
                    ? const {}
                    : const {
                        api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
                      },
                timeout: const Duration(seconds: 12),
              ),
            ] else
              const Text(
                'Нет подтверждённых данных об устройствах. Повторяем запрос…',
              ),
          ],
        ],
      ),
    );
  }
}
