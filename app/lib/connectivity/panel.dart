import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/material.dart';
import 'package:endlessnet_ui/endlessnet_ui.dart';

import '../client/connectivity_client.dart';
import '../dashboard/peer_list.dart';
import 'controller.dart';
import 'crypto_suite.dart';
import 'direct_search_label.dart';

class ConnectivityPanel extends StatelessWidget {
  const ConnectivityPanel({
    super.key,
    required this.controller,
    this.reconnect,
    this.simple = false,
    this.peers,
    this.peerTimeout,
  });
  final ConnectivityController controller;
  final Future<void> Function()? reconnect;
  final bool simple;
  final PeerClient? peers;
  final Duration? peerTimeout;

  static String statusLabel(ConnectivityController c, api.Status? s) {
    if (c.link == ConnectivityLink.mismatch) {
      return 'Соединение: несовместимый локальный клиент';
    }
    if (!c.fresh) return 'Соединение: фактическое состояние неизвестно';
    if (!c.supported) return 'Соединение: функция недоступна в этом клиенте';
    if (c.loginRequired) return 'Соединение: требуется вход';
    if (c.retryScheduled) return 'Соединение: повтор подключения запланирован';
    if (s?.serviceState == api.ServiceState.SERVICE_STATE_POLICY_BLOCKED) {
      return 'Соединение: доступ заблокирован';
    }
    if (s?.serviceState == api.ServiceState.SERVICE_STATE_ERROR) {
      return 'Соединение: требуется устранить ошибку';
    }
    if (s?.controlState == api.ControlState.CONTROL_STATE_OFFLINE_CACHE) {
      return 'Соединение: сервер управления недоступен';
    }
    if (s?.serviceState == api.ServiceState.SERVICE_STATE_RECOVERING &&
        s?.connectionPhase == api.ConnectionPhase.CONNECTION_PHASE_CONNECTING) {
      return 'Соединение: подключение или восстановление выполняется';
    }
    final endpointUnconfirmed =
        s?.controlState == api.ControlState.CONTROL_STATE_DEGRADED &&
        (s?.failures.any(
              (f) =>
                  f.reasonKey ==
                  'client.connection.endpoint_refresh_unconfirmed',
            ) ??
            false);
    if (s?.serviceState == api.ServiceState.SERVICE_STATE_LOCAL_READY &&
        s?.connectionPhase ==
            api.ConnectionPhase.CONNECTION_PHASE_LOCAL_READY &&
        (s?.controlState == api.ControlState.CONTROL_STATE_READY ||
            endpointUnconfirmed) &&
        s?.peerCount == 0 &&
        (s?.mapRevision.toStringUnsigned() ?? '0') != '0' &&
        (s?.overlayAddresses.isNotEmpty ?? false) &&
        s?.agent.snapshotState ==
            api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT &&
        s?.agent.directPathCount == 0 &&
        s?.agent.relayPathCount == 0) {
      return 'Туннель готов';
    }
    return switch (s?.connectionPhase) {
      api.ConnectionPhase.CONNECTION_PHASE_UNSPECIFIED
          when s?.serviceState == api.ServiceState.SERVICE_STATE_RECOVERING =>
        'Соединение: служба восстанавливает состояние',
      api.ConnectionPhase.CONNECTION_PHASE_CONNECTING =>
        'Соединение: подключение выполняется',
      api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTING =>
        'Соединение: отключение выполняется',
      api.ConnectionPhase.CONNECTION_PHASE_CONNECTED =>
        s?.serviceState == api.ServiceState.SERVICE_STATE_CONNECTED &&
                (s?.controlState == api.ControlState.CONTROL_STATE_READY ||
                    endpointUnconfirmed)
            ? 'Туннель готов'
            : 'Соединение: ограничено',
      api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTED =>
        'Соединение: отключено',
      _ => 'Соединение: фактическое состояние неизвестно',
    };
  }

  String? _mapReport(api.Status s) {
    final agent = s.agent;
    if (s.nodeId.isEmpty ||
        agent.nodeId != s.nodeId ||
        s.network.id.isEmpty ||
        agent.networkId != s.network.id ||
        agent.targetMapRevision.isZero) {
      return null;
    }
    final target = agent.targetMapRevision.toStringUnsigned();
    final applied = agent.mapRevision.toStringUnsigned();
    if (agent.snapshotState ==
            api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT &&
        agent.mapRevision == agent.targetMapRevision) {
      return 'На этом устройстве применена карта ревизии $target.';
    }
    if (agent.snapshotState ==
            api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_PREVIOUS &&
        !agent.mapRevision.isZero) {
      if (agent.mapRevision == agent.targetMapRevision) {
        return 'Карта ревизии $target применялась ранее. Служба пока не подтвердила её применение для текущего подключения.';
      }
      return 'Получена карта ревизии $target. Последнее подтверждение на устройстве относится к предыдущей карте ревизии $applied.';
    }
    return 'Получена карта ревизии $target. Применение на этом устройстве пока не подтверждено.';
  }

  String _dnsReport(api.DnsDiagnostics dns) {
    if (!dns.hasApplication()) {
      return 'Служба ещё не сообщила результат применения DNS.';
    }
    final a = dns.application;
    final target = a.targetMapRevision.toStringUnsigned();
    return switch (a.state) {
      api.DnsApplyState.DNS_APPLY_STATE_PENDING =>
        'Применяются настройки DNS ревизии $target.',
      api.DnsApplyState.DNS_APPLY_STATE_APPLIED =>
        'Настройки DNS ревизии $target применены.',
      api.DnsApplyState.DNS_APPLY_STATE_WITHDRAWN =>
        'Настройки DNS ревизии $target сняты.',
      api.DnsApplyState.DNS_APPLY_STATE_FAILED => [
        switch (a.failure) {
          api.DnsApplyFailure.DNS_APPLY_FAILURE_INVALID_ASSIGNMENT =>
            'Ошибка в назначении DNS ревизии $target.',
          api.DnsApplyFailure.DNS_APPLY_FAILURE_OS_CLEANUP =>
            'Не удалось снять настройки DNS ревизии $target.',
          api.DnsApplyFailure.DNS_APPLY_FAILURE_UNSUPPORTED =>
            'Служба не поддерживает назначение DNS ревизии $target.',
          _ => 'Не удалось применить настройки DNS ревизии $target.',
        },
        if (a.hasLastAppliedMapRevision())
          'Последняя подтверждённая ревизия — ${a.lastAppliedMapRevision.toStringUnsigned()}.',
      ].join(' '),
      _ => 'Результат применения DNS неизвестен.',
    };
  }

  static String failureDescription(
    api.Failure f, {
    required bool retryScheduled,
  }) {
    final operation = switch (f.reasonKey) {
      'client.connection.refresh_state' => 'При обновлении карты сети не удалось прочитать или сохранить состояние подключения. Туннель остановлен.',
      'client.connection.refresh_authorization' => 'При обновлении карты сети не удалось подтвердить разрешение на применение карты. Туннель остановлен.',
      'client.connection.refresh_address' => 'При обновлении карты сети не удалось подготовить или проверить IP-адрес туннеля. Туннель остановлен.',
      'client.connection.refresh_routes' => 'При обновлении карты сети не удалось обновить маршруты Windows. Туннель остановлен.',
      'client.connection.refresh_filters' => 'При обновлении карты сети не удалось обновить правила сетевой фильтрации Windows. Туннель остановлен.',
      'client.connection.refresh_paths' => 'При обновлении карты сети не удалось применить пути к другим устройствам. Туннель остановлен.',
      'client.connection.refresh_dns' => 'При обновлении карты сети не удалось применить настройки DNS. Туннель остановлен.',
      'client.connection.refresh_context' => 'При обновлении карты сети не удалось начать применение карты сети. Туннель остановлен.',
      'client.connection.signed_map_expired' => 'Срок приёма подписанной карты истёк. Для применения требуется свежая карта. (client.connection.signed_map_expired)',
      'client.connection.permission_revoked' => 'Разрешение на передачу трафика через туннель отозвано. (client.connection.permission_revoked)',
      'client.connection.access_denied' => 'Доступ к подключению запрещён. За уточнением причины обратитесь к администратору доступа. (client.connection.access_denied)',
      'client.connection.map_revision_rollback' =>
        'Получена карта с ревизией ниже уже подтверждённой.',
      'client.connection.map_issue_time_rollback' => 'Время выпуска полученной карты раньше времени выпуска уже подтверждённой карты.',
      'client.connection.map_content_conflict' => 'Для одной ревизии и времени выпуска получены карты с разным содержимым.',
      'client.connection.control_conflict' => 'Сервер управления отклонил запрос из-за конфликта состояния (ABORTED).',
      'client.connection.session_create_failed' =>
        'Служба не смогла создать локальный сеанс туннеля.',
      'client.connection.session_connect_failed' =>
        'Сеанс создан, но служба не смогла завершить настройку туннеля.',
      'client.connection.session_interrupted' =>
        'После подключения рабочий цикл туннеля завершился с ошибкой.',
      'client.connection.endpoint_announcement_failed' =>
        'Не удалось завершить публикацию сетевого адреса устройства.',
      'client.connection.map_queue_full' => 'Очередь карт сети заполнена. Служба остановила туннель, чтобы не пропустить смену сетевого состояния.',
      'client.connection.state_capacity' =>
        'Достигнут предел размера локального состояния клиента.',
      'client.connection.state_unavailable' => 'Локальное состояние клиента отсутствует, повреждено или недоступно для чтения.',
      'client.connection.state_write_unconfirmed' =>
        'Служба не смогла подтвердить запись локального состояния клиента.',
      'client.connection.failed' => 'Туннель остановлен. Служба не сообщила, какая операция завершилась ошибкой (client.connection.failed).',
      _ => null,
    };
    if (operation != null) return operation;
    if (f.reasonKey == 'client.connection.registration_revoked') {
      return 'Регистрация устройства отозвана. Для возврата нужен новый авторизованный допуск; переподключение не восстанавливает прежнее право.';
    }
    if (f.reasonKey == 'client.connection.trust_required') {
      return 'Не удалось подтвердить подпись сервера. Проверьте адрес сервера и установленную версию EndlessNet; повтор подключения не принимает новый ключ.';
    }
    if (f.reasonKey == 'client.connection.checkpoint_unavailable') {
      return 'Не удалось прочитать или сохранить доверенную версию bootstrap на устройстве.';
    }
    if (f.reasonKey == 'client.connection.protocol_rejected') {
      return 'Сервер управления сообщил об ошибке протокола или конфигурации.';
    }
    if (f.reasonKey == 'client.connection.dns_assignment_invalid') {
      return 'В назначении DNS есть ошибка. Проверьте настройки DNS этой сети.';
    }
    if (f.reasonKey == 'client.connection.dns_unsupported') {
      return 'Эта версия службы не поддерживает назначенные настройки DNS.';
    }
    if (f.reasonKey == 'client.connection.map_rejected') {
      return 'Карта сети отклонена при проверке.';
    }
    if (f.reasonKey == 'client.connection.configuration_invalid') {
      return 'Конфигурация подключения на устройстве некорректна.';
    }
    if (f.reasonKey == 'client.connection.endpoint_refresh_unconfirmed') {
      return 'Сервер не подтвердил обновление сетевого адреса устройства. Служба повторит запрос.';
    }
    if (f.reasonKey == 'client.connection.credential_rejected') {
      return 'Не удалось проверить учётные данные устройства.';
    }
    if (f.reasonKey == 'client.connection.credential_expired') {
      return 'Право устройства истекло или его срок неизвестен. Нажмите «Подключить»: служба проверит возможность продления для того же устройства. Если срок запроса истёк, повтор не гарантирует продление; требуется восстановить авторизованный вход.';
    }
    if (f.reasonKey == 'client.connection.login_required') {
      return 'Войдите снова, чтобы возобновить подключение. Регистрация устройства сохранена.';
    }
    if (f.reasonKey == 'client.connection.deadline') {
      return retryScheduled
          ? 'Время предыдущей попытки истекло.'
          : 'Время подключения или восстановления истекло. Проверьте связь с сервером управления и повторите попытку.';
    }
    if (f.reasonKey == 'client.connection.cleanup_unconfirmed') {
      return 'Очистка сетевых ресурсов не подтверждена.';
    }
    if (f.reasonKey == 'client.connection.path_unconfirmed') {
      return 'Не удалось подтвердить сетевые параметры туннеля.';
    }
    if (f.reasonKey == 'client.connection.control_unavailable') {
      return 'Не удалось подтвердить результат через сервер управления.';
    }
    if (f.reasonKey == 'client.connection.discovery_unconfirmed') {
      return 'Локальное отключение завершено; уведомление сервера не подтверждено.';
    }
    if (f.reasonKey == 'client.connection.clock_unsafe') {
      return 'Безопасное время выполнения не подтверждено. Проверьте службу и часы устройства.';
    }
    return switch (f.code) {
      api.ErrorCode.ERROR_CODE_POLICY_BLOCKED => 'Политика доступа заблокировала подключение. Подробная причина неизвестна (ERROR_CODE_POLICY_BLOCKED).',
      api.ErrorCode.ERROR_CODE_PERMISSION_REQUIRED =>
        'Недостаточно локальных разрешений.',
      api.ErrorCode.ERROR_CODE_RESOURCE_CONFLICT =>
        'Сетевая настройка конфликтует с настройками ОС на этом устройстве.',
      api.ErrorCode.ERROR_CODE_APPLY_FAILED =>
        'Применение или очистка сетевых настроек не завершены.',
      api.ErrorCode.ERROR_CODE_DEADLINE_EXCEEDED =>
        'Время ожидания истекло. Проверьте текущее состояние.',
      api.ErrorCode.ERROR_CODE_STALE_STATE =>
        'Состояние изменилось. Показан результат повторного чтения.',
      api.ErrorCode.ERROR_CODE_OWNER_REQUIRED =>
        'Управление доступно владельцу локального клиента.',
      api.ErrorCode.ERROR_CODE_NEEDS_ENROLLMENT =>
        'Сначала зарегистрируйте устройство.',
      _ => 'Не удалось подтвердить результат. Обновите состояние.',
    };
  }

  String _actor(api.ActionOwner actor) => switch (actor) {
    api.ActionOwner.ACTION_OWNER_DEVICE_ADMINISTRATOR =>
      'Следующий шаг: обратитесь к администратору устройства.',
    api.ActionOwner.ACTION_OWNER_ACCESS_ADMINISTRATOR =>
      'Следующий шаг: обратитесь к администратору доступа.',
    api.ActionOwner.ACTION_OWNER_SUPPORT =>
      'Следующий шаг: обратитесь в поддержку.',
    _ => 'Следующий шаг: проверьте состояние перед повторной командой.',
  };

  Widget _heading(BuildContext context, String title) =>
      Text(title, style: Theme.of(context).textTheme.titleMedium);

  String _time(BuildContext context, DateTime value) {
    final local = value.toLocal();
    final date = MaterialLocalizations.of(context).formatShortDate(local);
    String two(int n) => n.toString().padLeft(2, '0');
    return '$date ${two(local.hour)}:${two(local.minute)}:${two(local.second)}';
  }

  Widget _linkStatus(
    BuildContext context,
    String name,
    api.LinkObservation? link,
    bool fresh,
  ) {
    final state = fresh ? link?.state : null;
    final label = switch (state) {
      api.LinkState.LINK_STATE_CONNECTED => 'подключено',
      api.LinkState.LINK_STATE_CONNECTING => 'подключение',
      api.LinkState.LINK_STATE_CHECKING => 'проверка',
      api.LinkState.LINK_STATE_RECONNECTING => 'переподключение',
      api.LinkState.LINK_STATE_DISCONNECTED => 'отключено',
      _ => 'нет свежих данных',
    };
    final reason = switch (link?.reasonKey) {
      'client.api.awaiting_heartbeat' => 'Ожидается ответ API.',
      'client.relay.awaiting_heartbeat' => 'Ожидается ответ Relay.',
      'client.relay.disconnected' => 'Соединение с Relay закрыто.',
      'client.connection.control_unavailable' =>
        'Связь с сервером управления прервана.',
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$name: $label'),
        if (link != null && link.hasLastConfirmedAt())
          Text(
            'Последний ответ $name: ${_time(context, link.lastConfirmedAt.toDateTime())}',
          ),
        if (fresh && reason != null) Text(reason),
      ],
    );
  }

  String _serverStatus(bool fresh, api.Status? status) {
    if (!fresh || status == null) return 'Состояние связи неизвестно';
    if (status.controlState == api.ControlState.CONTROL_STATE_OFFLINE_CACHE) {
      return 'Сервер управления недоступен';
    }
    final exchange = status.endpointExchange;
    if (!status.hasEndpointExchange()) return 'Нет данных о подтверждении';
    final confirmationActive =
        exchange.hasExpiresAt() &&
        exchange.expiresAt.toDateTime().isAfter(DateTime.now());
    if (!exchange.acknowledged) {
      if (exchange.hasLastConfirmedAt() && confirmationActive) return 'Онлайн';
      return exchange.hasDispatchedAt()
          ? 'Ожидаем подтверждения'
          : 'Подготовка отправки';
    }
    if (!exchange.announcedOnline) return 'Сервер подтвердил отключение';
    if (!confirmationActive) {
      return 'Срок подтверждения истёк';
    }
    return 'Онлайн';
  }

  String _endpointLabel(api.EndpointExchange exchange, String endpoint) {
    final roles = [
      if (endpoint == exchange.endpoints.first) 'основной адрес объявления',
      if (exchange.interfaceEndpoints.contains(endpoint)) 'локальный интерфейс',
      if (exchange.stunMappedEndpoints.contains(endpoint))
        'адрес по данным STUN (для обхода NAT)',
    ];
    return roles.isEmpty ? 'источник не указан' : roles.join(' · ');
  }

  Widget _transport(api.PeerTransportStatus peer, bool fresh) {
    // Render only the producer's public projection. Never echo raw diagnostics.
    final path = switch (peer.selectedPath) {
      api.PathKind.PATH_KIND_DIRECT => 'Direct',
      api.PathKind.PATH_KIND_RELAY => 'Relay',
      _ => null,
    };
    final searchLabel = fresh
        ? directSearchLabel(peer)
        : const Text('Состояние поиска Direct устарело');
    final engine = switch (peer.engine) {
      'wireguard' => 'WireGuard',
      'amneziawg' => 'AmneziaWG',
      _ => 'неизвестен',
    };
    // IDs/version strings are bounded labels, never interpreted configuration.
    String label(String value) =>
        RegExp(r'^[A-Za-z0-9._-]{1,128}$').hasMatch(value)
        ? value
        : 'неизвестен';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Устройство: ${label(peer.peerId)}'),
        Text(
          fresh
              ? (path == null ? 'Нет подтверждённого пути' : 'Путь: $path')
              : (path == null
                    ? 'Состояние пути неизвестно'
                    : 'Последний известный путь: $path (не подтверждён)'),
        ),
        if (!simple) ...[
          Text('Транспорт: $engine; версия: ${label(peer.protocolVersion)}'),
          Text(
            'Профиль транспорта: ${label(peer.transportProfileId)}; ревизия: ${peer.transportProfileRevision.toStringUnsigned()}',
          ),
          Text(cryptoSuiteLabel(peer, fresh: fresh)),
          ?searchLabel,
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final c = controller;
      if (!c.hasDeviceContext) return const SizedBox.shrink();
      final s = c.snapshot;
      final mapReport = c.fresh && s != null ? _mapReport(s) : null;
      final applied =
          c.fresh &&
          s != null &&
          mapReport != null &&
          s.agent.snapshotState ==
              api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT &&
          s.agent.mapRevision == s.agent.targetMapRevision;
      final disconnected =
          c.fresh &&
          s?.connectionPhase ==
              api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTED;
      final failures = <api.Failure>[if (c.fresh) ...?s?.failures, ?c.failure]
          .where(
            (failure) =>
                failure.reasonKey != 'client.connection.retry_scheduled',
          );
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                statusLabel(c, s),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (c.canReadDNS) ...[
                TextButton(
                  onPressed: c.dnsLoading ? null : c.readDNS,
                  child: Text(c.dnsLoading ? 'Чтение DNS…' : 'Проверить DNS'),
                ),
                if (c.dns case final dns?) Text(_dnsReport(dns)),
                if (c.dnsUnavailable)
                  const Text('Не удалось прочитать диагностику DNS.'),
              ],
              if (c.busy) const LinearProgressIndicator(),
              if (!simple)
                Text(
                  'Намерение${c.fresh ? '' : ' (последнее известное)'}: ${switch (s?.intent.desiredState) {
                    api.DesiredState.DESIRED_STATE_CONNECTED => 'подключить',
                    api.DesiredState.DESIRED_STATE_DISCONNECTED => 'отключить',
                    _ => 'неизвестно',
                  }}',
                ),
              if (mapReport != null)
                Text(mapReport)
              else if (!simple)
                Text(
                  'Локальное применение: ${disconnected ? 'отключено' : 'неизвестно'}',
                ),
              if (!simple)
                for (final peer
                    in s?.peerTransports ?? <api.PeerTransportStatus>[])
                  _transport(peer, c.fresh),
              if (c.fresh && applied)
                for (final address in s.overlayAddresses)
                  SelectableText(
                    simple
                        ? 'Мой адрес EndlessNet: $address'
                        : 'Адрес EndlessNet: $address',
                  ),
              if (simple) ...[
                const Divider(),
                _heading(context, 'Связь с сервисами'),
                _linkStatus(context, 'API', s?.apiLink, c.fresh),
                _linkStatus(context, 'Relay', s?.relayLink, c.fresh),
                const Divider(),
                _heading(context, 'Отправленные эндпоинты'),
                Text(
                  _serverStatus(c.fresh, s),
                  key: const ValueKey('endpoint-presence'),
                ),
                if (c.fresh &&
                    s != null &&
                    s.endpointExchange.hasLastConfirmedAt())
                  Text(
                    'Последнее подтверждение: ${_time(context, s.endpointExchange.lastConfirmedAt.toDateTime())}',
                  ),
                if (!c.fresh || s == null || !s.hasEndpointExchange())
                  const Text('Данные об отправке недоступны.')
                else ...[
                  if (s.endpointExchange.hasDispatchedAt())
                    Text(
                      'Отправка: ${_time(context, s.endpointExchange.dispatchedAt.toDateTime())}',
                    ),
                  if (s.endpointExchange.endpoints.isEmpty)
                    const Text('Нет данных об отправленных адресах.')
                  else
                    for (final endpoint in s.endpointExchange.endpoints)
                      SelectableText(
                        '$endpoint — ${_endpointLabel(s.endpointExchange, endpoint)}',
                      ),
                ],
                const Divider(),
                _heading(context, 'Устройства сети'),
                if (peers != null &&
                    peerTimeout != null &&
                    applied &&
                    !disconnected)
                  NetworkPeerList(
                    key: ValueKey((
                      peers,
                      s.metadata.instanceId,
                      s.activeProfileId,
                      s.accountId,
                      s.network.id,
                      s.nodeId,
                      s.agent.mapRevision,
                      s.agent.targetMapRevision,
                    )),
                    client: peers!,
                    timeout: peerTimeout!,
                    status: s,
                    remoteProtocols: c.remoteProtocols,
                    table: true,
                    fresh: c.fresh,
                  )
                else
                  const Text('Актуальный список устройств недоступен.'),
              ],
              if (c.fresh &&
                  s?.controlState ==
                      api.ControlState.CONTROL_STATE_OFFLINE_CACHE)
                const Text(
                  'До восстановления связи с сервером действуют правила последней применённой карты.',
                ),
              if (!simple &&
                  c.fresh &&
                  s?.session.state == api.SessionState.SESSION_STATE_EXPIRED)
                const Text(
                  'Сеанс пользователя истёк. Для действий учётной записи войдите снова; это не продлевает право устройства.',
                ),
              if (c.link == ConnectivityLink.unavailable)
                Text(
                  c.readFailure?.problem == ConnectivityReadProblem.timeout
                      ? 'Истекло время чтения состояния локальной службы.'
                      : 'Не удалось прочитать состояние локальной службы.',
                ),
              if (c.uncertain)
                const Text(
                  'Ответ на команду не подтверждён. Фактическое состояние требует проверки.',
                ),
              if (reconnect != null &&
                  (c.link == ConnectivityLink.unavailable ||
                      c.link == ConnectivityLink.mismatch))
                TextButton(
                  onPressed: c.busy ? null : reconnect,
                  child: const Text('Переподключиться к локальному клиенту'),
                ),
              for (final failure in failures) ...[
                Text(
                  failureDescription(
                    failure,
                    retryScheduled: controller.retryScheduled,
                  ),
                ),
                if (!simple) Text(_actor(failure.actionOwner)),
              ],
              if (c.supported &&
                  c.restriction?.availability !=
                      api.Availability.AVAILABILITY_AVAILABLE)
                const Text(
                  'Управление соединением недоступно текущему пользователю.',
                ),
              if (!simple)
                const Text(
                  'Работа приложения второго устройства проверяется отдельно от сетевого пути.',
                ),
              Wrap(
                spacing: 8,
                children: [
                  EnButton(
                    enabled: c.canConnect,
                    onPressed: c.connect,
                    label: 'Подключить',
                  ),
                  EnButton(
                    kind: EnButtonKind.secondary,
                    enabled: c.canDisconnect,
                    onPressed: c.disconnect,
                    label: 'Отключить',
                  ),
                  EnButton(
                    kind: EnButtonKind.text,
                    enabled: !c.busy,
                    onPressed: c.refresh,
                    label: 'Обновить состояние',
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
