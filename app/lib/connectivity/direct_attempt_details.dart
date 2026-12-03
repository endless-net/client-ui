import 'dart:async';

import 'package:clock/clock.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/material.dart';

class DirectAttemptDetails extends StatefulWidget {
  const DirectAttemptDetails({super.key, required this.attempt});

  final api.DirectAttemptObservation? attempt;

  @override
  State<DirectAttemptDetails> createState() => _DirectAttemptDetailsState();
}

class _DirectAttemptDetailsState extends State<DirectAttemptDetails> {
  Timer? _expiry;

  @override
  void initState() {
    super.initState();
    _scheduleExpiry();
  }

  @override
  void didUpdateWidget(DirectAttemptDetails oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.attempt != oldWidget.attempt) _scheduleExpiry();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final attempt = widget.attempt;
    if (attempt == null || !attempt.hasExpiresAt()) return;
    final delay = attempt.expiresAt.toDateTime().difference(clock.now());
    if (delay > Duration.zero) {
      _expiry = Timer(delay, () => setState(() {}));
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attempt;
    final lines = <String>[];
    if (a != null &&
        a.attemptId.isNotEmpty &&
        a.hasExpiresAt() &&
        a.expiresAt.toDateTime().isAfter(clock.now())) {
      if (a.receivedProbePort > 0 && a.receivedProbePort <= 65535) {
        lines.add('Получена UDP-проба с порта ${a.receivedProbePort}');
      }
      if (a.confirmedReplyPort > 0 && a.confirmedReplyPort <= 65535) {
        lines.add(
          'Подтверждён встречный ответ с порта ${a.confirmedReplyPort}',
        );
      }
      switch (a.encryptedExchange) {
        case api.DirectExchangeState.DIRECT_EXCHANGE_STATE_UNSPECIFIED:
          break;
        case api.DirectExchangeState.DIRECT_EXCHANGE_STATE_AWAITING_REPLY:
          lines.add('Ожидается подтверждение шифрованного обмена');
        case api.DirectExchangeState.DIRECT_EXCHANGE_STATE_CONFIRMED:
          lines.add('Шифрованный обмен подтверждён');
      }
    }
    if (lines.isEmpty) lines.add('Нет актуальных результатов проверки Direct');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        lines.join('\n'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
