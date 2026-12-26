import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:grpc/grpc.dart' as grpc;

import 'package:flutter/material.dart';
import 'package:endlessnet_ui/endlessnet_ui.dart';
import 'package:flutter/services.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import 'app/managed_settings_screen.dart';
import 'dashboard/peer_list.dart';
import 'dashboard/device_name.dart';
import 'client/connectivity_client.dart';
import 'client/grpc_enrollment_client.dart';
import 'session_login/android_recovery.dart';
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
  RemoteAccessRequests get remoteAccess => _rpcClient.remoteAccess;

  GrpcEnrollmentClient get _rpcClient {
    final socket = _remote;
    if (socket == null) throw const grpc.GrpcError.unavailable();
    return GrpcEnrollmentClient(
      api.ClientServiceClient(socket),
      maxFailureBytes: 65536,
    );
  }

  Widget recovery(api.Status status) {
    if (_remote == null) return const Text('Подключитесь к EndlessNet заново.');
    return AndroidSessionRecovery(
      client: _rpcClient,
      channel: channel,
      status: status,
    );
  }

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
  int? downloadPercent;

  Future<void> _onUpdateProgress(MethodCall call) async {
    if (call.method != 'apkProgress') throw MissingPluginException();
    if (!mounted || !checking) return;
    final percent = call.arguments as int?;
    setState(() {
      downloadPercent = percent;
      updateHint = percent == null
          ? 'Проверка APK…'
          : 'Загрузка APK · $percent %';
    });
  }

  Future<Map<String, String?>?> _latestRelease() async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await channel.invokeMapMethod<String, String?>('checkUpdate');
      } on PlatformException catch (error) {
        if (error.code != 'update_unavailable' || attempt >= 2) rethrow;
        await Future<void>.delayed(Duration(seconds: attempt == 0 ? 2 : 5));
        if (!mounted) return null;
      }
    }
  }

  Future<void> checkUpdate({bool install = false}) async {
    if (checking) return;
    setState(() {
      checking = true;
      updateHint = install ? 'Подготовка загрузки…' : 'Проверяем обновления…';
    });
    try {
      if (install) {
        channel.setMethodCallHandler(_onUpdateProgress);
        final state = await channel.invokeMethod<String>('installUpdate', {
          'tag': available,
        });
        updateHint = state == 'permission'
            ? 'Разрешите установку из EndlessNet и повторите загрузку.'
            : 'Подтвердите установку в Android.';
      } else {
        final release = await _latestRelease();
        if (!mounted) return;
        if (release == null) throw StateError('release');
        version = release['current'];
        available = release['tag'];
        updateHint = available == null
            ? 'Установлена последняя версия'
            : 'Доступна версия $available';
      }
    } catch (error) {
      updateHint = switch (error) {
        PlatformException(code: 'update_rate_limited') =>
          'GitHub ограничил число запросов. Повторите проверку позже.',
        PlatformException(code: 'update_tls') =>
          'Не удалось установить защищённое соединение с GitHub.',
        _ when install => 'Не удалось проверить или установить APK.',
        PlatformException(code: 'update_unavailable') => 'Сервис обновлений недоступен. Проверьте соединение и повторите попытку.',
        _ => 'Не удалось проверить данные выпуска.',
      };
      available = null;
    } finally {
      if (mounted) {
        if (install) channel.setMethodCallHandler(null);
        setState(() {
          checking = false;
          downloadPercent = null;
        });
      }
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

  int statusRequest = 0;
  bool showRdp = false;

  Future<void> readStatus() async {
    final request = ++statusRequest;
    Map<String, Object?>? result;
    try {
      result = await channel.invokeMapMethod<String, Object?>('status');
    } on PlatformException {
      // A failed native poll cannot authorize the previous peer list.
    }
    if (!mounted || request != statusRequest) return;
    if (result == null) {
      client.detach();
      epoch++;
      setState(() {
        snapshot = null;
        status = 'ERROR';
        loginReady = false;
      });
      return;
    }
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
    channel.setMethodCallHandler(null);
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
      'QUOTA_EXHAUSTED' => 'Достигнут лимит устройств. Удалите ненужное устройство или увеличьте лимит, затем повторите регистрацию.',
      'ERROR' => 'Операцию не удалось завершить. Повторите попытку.',
      _ =>
        registered ? 'Устройство зарегистрировано' : 'Добавьте это устройство',
    };
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ready = status == 'VPN_INTERFACE_READY';
    final current = ready && registered ? snapshot : null;
    Widget networkMenu(VoidCallback? files, VoidCallback? folders) {
      final hint = switch ((registered, status, current != null)) {
        (false, _, _) =>
          'Добавьте устройство, чтобы пользоваться функциями сети.',
        (_, 'VPN_CONNECTING', _) => 'Ожидаем подключения к сети.',
        (_, 'VPN_INTERFACE_READY', false) =>
          'Нет подтверждённых данных об устройствах. Повторяем запрос…',
        (_, _, false) =>
          showRdp
              ? 'Подключитесь к EndlessNet, чтобы выбрать компьютер для RDP.'
              : 'Подключитесь, чтобы увидеть устройства и открыть доступ к файлам.',
        _ =>
          showRdp
              ? (client._remote == null
                    ? 'RDP сейчас недоступен на этом устройстве.'
                    : 'Нажмите значок справа от компьютера, чтобы проверить доступ к RDP.')
              : null,
      };
      Widget tile(
        String title,
        IconData icon,
        VoidCallback? tap, {
        bool selected = false,
      }) {
        final color = selected ? scheme.primary : scheme.onSurface;
        return Semantics(
          button: true,
          enabled: tap != null,
          selected: selected,
          child: Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            color: selected ? scheme.primaryContainer : scheme.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: selected ? scheme.primary : scheme.outlineVariant,
              ),
            ),
            child: InkWell(
              onTap: tap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          icon,
                          color: tap == null ? scheme.onSurfaceVariant : color,
                        ),
                        const Spacer(),
                        if (tap == null)
                          Icon(
                            Icons.lock_outline,
                            color: scheme.onSurfaceVariant,
                            size: 16,
                          )
                        else if (selected)
                          Icon(
                            Icons.check_circle,
                            color: scheme.primary,
                            size: 18,
                          )
                        else
                          Icon(
                            Icons.chevron_right,
                            color: scheme.onSurfaceVariant,
                            size: 18,
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      style: text.titleSmall?.copyWith(
                        color: selected
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      Widget pair(Widget left, Widget right) => IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: left),
            const SizedBox(width: 10),
            Expanded(child: right),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          pair(
            tile(
              'Устройства',
              Icons.devices_outlined,
              () => setState(() => showRdp = false),
              selected: !showRdp,
            ),
            tile(
              'RDP',
              Icons.desktop_windows_outlined,
              () => setState(() => showRdp = true),
              selected: showRdp,
            ),
          ),
          const SizedBox(height: 10),
          pair(
            tile('Передача файлов', Icons.swap_horiz_rounded, files),
            tile('Общие папки', Icons.folder_shared_outlined, folders),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                hint,
                style: text.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: const Padding(
          padding: EdgeInsets.all(8),
          child: BrandMark(size: 32),
        ),
        title: const Text('EndlessNet', overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.shield_outlined, color: scheme.primary),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              registered && !vpn && status != 'ERROR'
                                  ? 'Туннель отключён'
                                  : label,
                              style: text.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      if (registered && !vpn && status != 'ERROR')
                        Text(label, style: text.bodyMedium),
                      if (current != null)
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
                              if (current.hostname ==
                                  androidEnrollmentPlaceholder)
                                'Имя при регистрации — ${current.hostname}',
                            ].join(' · '),
                          ),
                        ),
                      const SizedBox(height: 16),
                      if (loginReady)
                        FilledButton(
                          onPressed: () => invoke('login'),
                          child: const Text('Войти'),
                        )
                      else if (registered)
                        FilledButton(
                          onPressed: () =>
                              invoke(vpn ? 'disconnect' : 'connect'),
                          child: Text(vpn ? 'Отключиться' : 'Подключиться'),
                        )
                      else
                        FilledButton(
                          onPressed: busy ? null : enroll,
                          child: Text(
                            status == 'QUOTA_EXHAUSTED'
                                ? 'Повторить регистрацию'
                                : 'Добавить устройство',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('Сеть', style: text.titleLarge),
              const SizedBox(height: 4),
              if (current == null)
                Text(
                  'Клиент сам выбирает Direct или Relay.',
                  style: text.bodySmall,
                ),
              const SizedBox(height: 12),
              if (current == null)
                networkMenu(null, null)
              else
                NetworkPeerList(
                  key: ValueKey((
                    current.activeProfileId,
                    current.metadata.instanceId,
                    current.agent.mapRevision,
                  )),
                  client: client,
                  status: current,
                  mobile: true,
                  mobileMenu: networkMenu,
                  showRdp: showRdp,
                  sessionRecovery: (_) => client.recovery(current),
                  remoteProtocols: client._remote == null
                      ? const {}
                      : const {
                          api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP,
                        },
                  timeout: const Duration(seconds: 12),
                ),

              const Divider(height: 28),
              Text('Настройки приложения', style: text.titleMedium),

              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Text('Управляемые настройки'),
                onTap: !registered
                    ? null
                    : () async {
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
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.system_update),
                title: Text(
                  version == null ? 'Обновления' : 'EndlessNet $version',
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(updateHint ?? ''),
                    if (downloadPercent != null)
                      LinearProgressIndicator(value: downloadPercent! / 100),
                  ],
                ),
                trailing: IconButton(
                  tooltip: 'Проверить обновления',
                  icon: checking
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh),
                  onPressed: checking ? null : () => checkUpdate(),
                ),
              ),
              if (available != null)
                OutlinedButton(
                  onPressed: checking ? null : () => checkUpdate(install: true),
                  child: Text('Скачать и установить $available'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
