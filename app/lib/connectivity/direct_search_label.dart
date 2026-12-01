import 'package:endlessnet_client_api/client_api.dart' as api;

String directSearchLabel(api.PeerTransportStatus peer) {
  if (peer.searchState ==
          api.TransportSearchState.TRANSPORT_SEARCH_STATE_BACKOFF &&
      peer.hasNextSearchAt()) {
    final time = peer.nextSearchAt.toDateTime().toLocal();
    String digits(int value) => value.toString().padLeft(2, '0');
    return 'Повтор Direct в ${digits(time.hour)}:${digits(time.minute)}:${digits(time.second)}';
  }
  return switch (peer.searchState) {
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_SEARCHING =>
      'Поиск Direct выполняется',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_BACKOFF =>
      'Повторный поиск Direct запланирован',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_UNSUPPORTED =>
      'Для предложенного транспорта требуется обновление клиента',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_EXHAUSTED =>
      'Доступный Direct-вариант пока не найден',
    api.TransportSearchState.TRANSPORT_SEARCH_STATE_IDLE =>
      'Поиск Direct ожидает',
    _ => 'Состояние поиска Direct неизвестно',
  };
}
