import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:endlessnet_client_api/client_api.dart' as api;

import '../mcp/recovery_log.dart';
import 'incident.dart';
import 'trace_id.dart';

typedef ServiceReportEvent = ({
  String kind,
  String label,
  String? traceId,
  String? outcome,
});

typedef ReportContent = ({
  DateTime start,
  DateTime end,
  List<RecoveryRecord> ui,
  bool uiIncomplete,
  List<(DateTime, ServiceReportEvent)> service,
  String serviceCoverage,
  String? uiVersion,
  String? serviceVersion,
  String? osVersion,
  String architecture,
  DiagnosticIncident? incident,
  ({int service, int connection, int control, List<int> failures})? state,
});

String? diagnosticVersion(String value) =>
    RegExp(r'^v?[0-9]{1,6}(\.[0-9]{1,6}){1,3}([+-][A-Za-z0-9.-]{1,24}){0,2}$')
        .hasMatch(value)
    ? value
    : null;

Future<String> prepareReportPreview({
  required RecoveryLog journal,
  required Future<api.ListRecentLogsResponse?> Function(String) servicePage,
  required bool Function() serviceCurrent,
  String? serviceInstanceId,
  String? serviceProfileId,
  DiagnosticIncident? incident,
  String? serviceVersion,
  api.Status? baselineStatus,
  Future<api.Diagnostics?> Function(Duration)? serviceDiagnostics,
  void Function(ReportContent)? onReady,
}) async {
  final end = DateTime.now().toUtc();
  final start = end.subtract(RecoveryLog.reportHistoryWindow);
  final diagnosticProbe =
      serviceDiagnostics != null &&
          serviceInstanceId != null &&
          serviceProfileId != null &&
          serviceCurrent()
      ? _readDiagnostics(serviceDiagnostics)
      : Future<api.Diagnostics?>.value(null);
  final ui = await journal.forReport(end);
  final service = <(DateTime, ServiceReportEvent)>[];
  var serviceCoverage = 'Недоступен';
  var token = '';
  var sourceInvalid = false;
  final seenTokens = <String>{};
  final budget = Stopwatch()..start();
  const timeout = Duration(seconds: 3);
  if (serviceInstanceId != null &&
      serviceInstanceId.isNotEmpty &&
      serviceCurrent()) {
    try {
      for (var index = 0; index < 5; index++) {
        final remaining = timeout - budget.elapsed;
        if (remaining <= Duration.zero || !serviceCurrent()) break;
        final page = await servicePage(token).timeout(remaining);
        if (page == null || !serviceCurrent()) break;
        if (page.page.metadata.instanceId != serviceInstanceId) {
          sourceInvalid = true;
          break;
        }
        if (page.logs.length > 50) break;
        final next = page.page.nextPageToken;
        if (next.isNotEmpty && !seenTokens.add(next)) break;
        serviceCoverage = 'Доступен частично';
        for (final entry in page.logs) {
          if (!entry.hasTimestamp()) continue;
          final stamp = entry.timestamp;
          final seconds = stamp.seconds.toInt();
          if (stamp.nanos < 0 ||
              stamp.nanos >= 1000000000 ||
              seconds < start.millisecondsSinceEpoch ~/ 1000 ||
              seconds > end.millisecondsSinceEpoch ~/ 1000) {
            continue;
          }
          final time = stamp.toDateTime().toUtc();
          if (time.isBefore(start) || time.isAfter(end)) continue;
          final event = _serviceReportEvent(entry.message);
          if (event != null) service.add((time, event));
        }
        if (next.isEmpty) {
          serviceCoverage = 'Доступен';
          break;
        }
        token = next;
      }
    } on Exception {
      // The local journal remains available if IPC cannot supply all pages.
    }
  }
  final observed = await diagnosticProbe;
  final sourceCurrent = !sourceInvalid && serviceCurrent();
  final serviceStatus = sourceCurrent && observed != null
      ? _diagnosticStatus(
          observed,
          serviceInstanceId: serviceInstanceId,
          serviceProfileId: serviceProfileId,
          baseline: baselineStatus,
        )
      : null;
  if (!sourceCurrent) {
    service.clear();
    serviceCoverage = 'Недоступен';
    serviceVersion = null;
  } else if (serviceStatus != null) {
    serviceVersion =
        diagnosticVersion(observed!.client.version) ?? serviceVersion;
  }
  final events = [
    for (final value in ui.records)
      (
        value.time,
        'Интерфейс: ${value.event.name}'
            '${value.cause == null ? '' : ' (${value.cause!.name})'}'
            '${value.traceId == null ? '' : ' [${value.traceId}]'}',
      ),
    for (final (time, event) in service) (time, 'Client: ${event.label}'),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  const uiVersion = String.fromEnvironment(
    'CLIENT_UI_VERSION',
    defaultValue: String.fromEnvironment('FLUTTER_BUILD_NAME'),
  );
  final osVersion = RegExp(r'\b[0-9]{1,6}(?:\.[0-9]{1,6}){1,3}\b')
      .firstMatch(Platform.operatingSystemVersion)
      ?.group(0);
  onReady?.call((
    start: start,
    end: end,
    ui: ui.records,
    uiIncomplete: ui.incomplete,
    service: List.unmodifiable(service),
    serviceCoverage: serviceCoverage,
    uiVersion: diagnosticVersion(uiVersion),
    serviceVersion: diagnosticVersion(serviceVersion ?? ''),
    osVersion: osVersion,
    architecture: Abi.current() == Abi.windowsArm64 ? 'arm64' : 'amd64',
    incident: incident,
    state: serviceStatus == null
        ? null
        : (
            service: serviceStatus.serviceState.value,
            connection: serviceStatus.connectionPhase.value,
            control: serviceStatus.controlState.value,
            failures: List.unmodifiable(
              serviceStatus.failures
                  .map((item) => item.code.value)
                  .toSet()
                  .take(8),
            ),
          ),
  ));
  return [
    'Диагностика EndlessNet',
    if (incident != null) 'Повод для отчёта: ${incident.message}',
    'Период (UTC): ${start.toIso8601String()} — ${end.toIso8601String()}',
    'Версия интерфейса: ${diagnosticVersion(uiVersion) ?? 'Не определена'}',
    'Версия Client: ${diagnosticVersion(serviceVersion ?? '') ?? 'Не определена'}',
    'ОС: ${Platform.operatingSystem} ${osVersion ?? ''}',
    'Архитектура: ${Abi.current()}',
    'Журнал интерфейса: ${ui.incomplete ? 'Доступен частично' : 'Доступен'}',
    'Журнал Client: $serviceCoverage',
    if (serviceStatus == null) 'Снимок состояния Client: Недоступен',
    if (serviceStatus != null)
      'Состояние Client: ${serviceStatus.serviceState.name}, '
          '${serviceStatus.connectionPhase.name}, '
          '${serviceStatus.controlState.name}',
    if (serviceStatus != null)
      for (final code
          in serviceStatus.failures.map((item) => item.code).toSet().take(8))
        'Код ошибки Client: ${code.name}',
    '',
    if (events.isEmpty) 'За этот период нет доступных событий.',
    for (final (time, event) in events) '${time.toIso8601String()} $event',
  ].join('\n');
}

Future<api.Diagnostics?> _readDiagnostics(
  Future<api.Diagnostics?> Function(Duration) probe,
) async {
  const timeout = Duration(seconds: 1);
  try {
    return await probe(timeout).timeout(timeout);
  } on Exception {
    return null;
  }
}

api.Status? _diagnosticStatus(
  api.Diagnostics response, {
  required String? serviceInstanceId,
  required String? serviceProfileId,
  required api.Status? baseline,
}) {
  if (serviceInstanceId == null ||
      serviceInstanceId.isEmpty ||
      serviceProfileId == null ||
      serviceProfileId.isEmpty ||
      !response.hasMetadata() ||
      !response.hasStatus()) {
    return null;
  }
  final status = response.status;
  if (response.metadata.instanceId != serviceInstanceId ||
      response.metadata.revision.isZero ||
      status.metadata != response.metadata ||
      status.activeProfileId != serviceProfileId) {
    return null;
  }
  if (baseline != null &&
      (baseline.accountId != status.accountId ||
          baseline.network.id != status.network.id ||
          baseline.nodeId != status.nodeId ||
          BigInt.parse(baseline.metadata.revision.toStringUnsigned()) >
              BigInt.parse(status.metadata.revision.toStringUnsigned()))) {
    return null;
  }
  return status;
}

/// Never put a server-supplied log line or its arbitrary fields in the report.
String? serviceReportEvent(String line) => _serviceReportEvent(line)?.label;

ServiceReportEvent? _serviceReportEvent(String line) {
  if (line.length > 2048) return null;
  try {
    final event = jsonDecode(line);
    if (event is! Map<String, Object?>) return null;
    if (event['transport'] == 'ipc' &&
        (event['msg'] == 'client.ipc.request_started' ||
            event['msg'] == 'client.request')) {
      final operation = switch (event['operation']) {
        'Connect' => 'Запрос на подключение',
        'Disconnect' => 'Запрос на отключение',
        _ => null,
      };
      final trace = diagnosticTraceId(event['trace_id']);
      final outcome = switch (event['outcome']) {
        'started' => 'поступил',
        'success' => 'обработан',
        'failure' => 'ошибка',
        'denied' => 'отклонён',
        'limited' => 'ограничен',
        'cancelled' => 'отменён',
        'deadline' => 'истёк срок обработки',
        _ => null,
      };
      if (operation != null && outcome != null && trace != null) {
        return (
          kind: event['operation'] == 'Connect' ? 'connect' : 'disconnect',
          label: '$operation: $outcome [$trace]',
          traceId: trace,
          outcome: event['outcome'] as String,
        );
      }
      return null;
    }
    final (String, String)? eventType = switch (event['msg']) {
      'client.connection.attempt_started' => (
        'connecting',
        'Попытка подключения',
      ),
      'client.connection.attempt_failed' => ('failed', 'Ошибка подключения'),
      'client.connection.deadline' => ('timeout', 'Истёк срок подключения'),
      'client.connection.native_failure' => (
        'failed',
        'Ошибка сетевой операции ОС',
      ),
      _ => null,
    };
    return eventType == null
        ? null
        : (
            kind: eventType.$1,
            label: eventType.$2,
            traceId: null,
            outcome: null,
          );
  } on FormatException {
    return null;
  }
}
