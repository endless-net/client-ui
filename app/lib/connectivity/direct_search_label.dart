import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

Widget? directSearchLabel(api.PeerTransportStatus peer, {TextStyle? style}) {
  if (peer.searchState ==
          api.TransportSearchState.TRANSPORT_SEARCH_STATE_BACKOFF &&
      peer.hasNextSearchAt()) {
    return _DirectCountdown(
      deadline: peer.nextSearchAt.toDateTime(),
      style: style,
    );
  }
  final label = switch (peer.searchState) {
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_SEARCHING =>
      'Поиск Direct выполняется',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_BACKOFF =>
      'Повторный поиск Direct запланирован',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_UNSUPPORTED =>
      'Для предложенного транспорта требуется обновление клиента',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_EXHAUSTED =>
      'Доступный Direct-вариант пока не найден',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_IDLE =>
      peer.selectedPath == api.PathKind.PATH_KIND_DIRECT
          ? null
          : 'Поиск Direct не выполняется',
    _ => 'Состояние поиска Direct неизвестно',
  };
  return label == null ? null : Text(label, style: style);
}

class _DirectCountdown extends StatefulWidget {
  const _DirectCountdown({required this.deadline, this.style});

  final DateTime deadline;
  final TextStyle? style;

  @override
  State<_DirectCountdown> createState() => _DirectCountdownState();
}

class _DirectCountdownState extends State<_DirectCountdown> {
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _timer?.cancel();
    final remaining = widget.deadline.difference(clock.now()).inMicroseconds;
    if (remaining <= 0) {
      return Text('Ожидаем начала попытки Direct', style: widget.style);
    }
    const unit = Duration.microsecondsPerSecond;
    final seconds = (remaining + unit - 1) ~/ unit;
    final untilNextSecond = remaining - (seconds - 1) * unit;
    _timer = Timer(
      Duration(microseconds: untilNextSecond),
      () => setState(() {}),
    );
    final minutes = seconds ~/ 60;
    final remainder = (seconds % 60).toString().padLeft(2, '0');
    return Text('Повтор Direct через $minutes:$remainder', style: widget.style);
  }
}
