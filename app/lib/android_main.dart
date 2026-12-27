import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:endlessnet_ui/endlessnet_ui.dart';
import 'package:flutter/services.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import 'app/managed_settings_screen.dart';
import 'dashboard/peer_list.dart';
import 'dashboard/device_name.dart';
import 'client/connectivity_client.dart';

class _AndroidSettings implements SettingsClient, PeerClient {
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
    Widget networkMenu() {
      final hint = switch ((registered, status, current != null)) {
        (false, _, _) =>
          'Добавьте устройство, чтобы пользоваться функциями сети.',
        (_, 'VPN_CONNECTING', _) => 'Ожидаем подключения к сети.',
        (_, 'VPN_INTERFACE_READY', false) =>
          'Нет подтверждённых данных об устройствах. Повторяем запрос…',
        (_, _, false) => 'Подключитесь, чтобы увидеть устройства сети.',
        _ => null,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Устройства', style: text.titleMedium),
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
              networkMenu(),
              if (current != null)
                NetworkPeerList(
                  key: ValueKey((
                    current.activeProfileId,
                    current.metadata.instanceId,
                    current.agent.mapRevision,
                  )),
                  client: client,
                  status: current,
                  mobile: true,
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
