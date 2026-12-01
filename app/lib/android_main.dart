import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
