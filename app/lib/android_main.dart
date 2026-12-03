import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import 'app/managed_settings_screen.dart';
import 'client/connectivity_client.dart';

class _AndroidSettings implements SettingsClient {
  const _AndroidSettings(this.channel);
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
  late final Timer timer;
  String status = 'IDLE';
  bool registered = false;
  bool loginReady = false;

  Future<void> readStatus() async {
    final result = await channel.invokeMapMethod<String, Object?>('status');
    if (!mounted || result == null) return;
    final next = result['state'] as String;
    final nextRegistered = result['registered'] == true;
    final nextLoginReady = result['loginReady'] == true;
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
    timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(readStatus()),
    );
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final busy = status == 'ENROLLING' || status == 'AWAITING_LOGIN';
    final vpn = status == 'VPN_CONNECTING' || status == 'VPN_INTERFACE_READY';
    final label = switch (status) {
      'VPN_INTERFACE_READY' => 'VPN-интерфейс активен',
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
          if (registered)
            ListTile(
              leading: const Icon(Icons.admin_panel_settings_outlined),
              title: const Text('Управляемые настройки'),
              onTap: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const ManagedSettingsScreen(
                      client: _AndroidSettings(channel),
                      profileId: '',
                      instanceId: null,
                      timeout: Duration(seconds: 15),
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
              child: Text(vpn ? 'Отключить VPN' : 'Подключить VPN'),
            )
          else
            FilledButton(
              onPressed: busy ? null : () => invoke('enroll'),
              child: const Text('Добавить устройство'),
            ),
        ],
      ),
    );
  }
}
