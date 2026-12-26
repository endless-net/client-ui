import 'dart:async';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../client/contract_identity.dart';
import '../client/session_login_client.dart';
import '../client/session_login_correlation.dart';
import 'controller.dart';
import 'panel.dart';

class _AndroidCorrelation implements SessionLoginCorrelationStore {
  _AndroidCorrelation(this.channel);
  final MethodChannel channel;

  @override
  Future<SessionLoginCorrelation?> readSessionLogin(
    String profile,
    String origin,
  ) async {
    final bytes = await channel.invokeMethod<Uint8List>('readSessionRequest');
    if (bytes == null) return null;
    final value = SessionLoginCorrelation.decode(bytes);
    return value.profileId == profile && value.controlOrigin == origin
        ? value
        : null;
  }

  @override
  Future<void> saveSessionLogin(SessionLoginCorrelation value) =>
      channel.invokeMethod<void>('saveSessionRequest', value.encode());
}

class AndroidSessionRecovery extends StatefulWidget {
  const AndroidSessionRecovery({
    super.key,
    required this.client,
    required this.channel,
    required this.status,
  });
  final SessionLoginClient client;
  final MethodChannel channel;
  final api.Status status;

  @override
  State<AndroidSessionRecovery> createState() => _AndroidSessionRecoveryState();
}

class _AndroidSessionRecoveryState extends State<AndroidSessionRecovery> {
  late final SessionLoginController login;

  @override
  void initState() {
    super.initState();
    login = SessionLoginController(
      client: widget.client,
      store: _AndroidCorrelation(widget.channel),
      expectedContractSha256: clientContractSha256,
      expectedInstanceId: widget.status.metadata.instanceId,
      timeout: const Duration(seconds: 12),
      now: DateTime.now,
    );
    // Identity may reject a bearer before its local expiration time.
    login.observeConnectionLoginRequired(true);
    unawaited(
      login.bind(
        api.Profile(
          id: widget.status.activeProfileId,
          controlOrigin: 'https://api.endlessnet.ru',
        ),
      ),
    );
  }

  @override
  void dispose() {
    login.dispose();
    super.dispose();
  }

  Future<bool> openBrowser(Uri url) async {
    if (login.browserAction != url) return false;
    try {
      await widget.channel.invokeMethod<void>(
        'openSessionLogin',
        url.toString(),
      );
      return true;
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Не удалось открыть подтверждение входа.'),
          ),
        );
      }
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: login,
    builder: (context, _) {
      if (!login.registered) {
        return Text(
          login.problem.isEmpty ? 'Проверяем сессию…' : login.problem,
        );
      }
      if (login.sessionActive &&
          !login.canStart &&
          login.attempt?.phase ==
              api.SessionLoginPhase.SESSION_LOGIN_PHASE_SUCCEEDED) {
        return const Text('Вход подтверждён. Проверьте доступ снова.');
      }
      return SessionLoginPanel(controller: login, openBrowser: openBrowser);
    },
  );
}
