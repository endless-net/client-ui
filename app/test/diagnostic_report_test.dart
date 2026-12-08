import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/diagnostics/report_preview.dart';
import 'package:endlessnet_client_ui/diagnostics/report_queue.dart';
import 'package:endlessnet_client_ui/diagnostics/report_screen.dart';
import 'package:endlessnet_client_ui/diagnostics/report_submission.dart';
import 'package:endlessnet_client_ui/mcp/recovery_log.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';

void main() {
  test('service event projection never copies free text', () {
    expect(
      serviceReportEvent(
        '{"msg":"client.connection.attempt_failed","reason_key":"raw-private-data"}',
      ),
      'Ошибка подключения',
    );
    expect(serviceReportEvent('{"msg":"raw-private-data"}'), isNull);
    expect(serviceReportEvent('not JSON'), isNull);
  });

  test('only validated Client IPC trace IDs appear in an exported event', () {
    const trace = '0123456789abcdef0123456789abcdef';
    const fixture =
        '{"msg":"client.request","transport":"ipc",'
        '"operation":"Connect","outcome":"success","trace_id":"$trace",'
        '"description":"private text"}';
    expect(
      serviceReportEvent(fixture),
      'Запрос на подключение: обработан [$trace]',
    );
    expect(
      serviceReportEvent(fixture.replaceFirst(trace, 'private text')),
      isNull,
    );
    expect(
      serviceReportEvent(fixture.replaceFirst('Connect', 'Enroll')),
      isNull,
    );
  });

  test('report remains available without the local service', () async {
    final journal = RecoveryLog()..record(RecoveryEvent.uiStarted);
    addTearDown(journal.close);
    final report = await prepareReportPreview(
      journal: journal,
      servicePage: (_) async => throw StateError('service called'),
      serviceCurrent: () => false,
    );
    expect(report, contains('Журнал Client: Недоступен'));
    expect(report, contains('Интерфейс: uiStarted'));
  });

  test('verified state snapshot exposes only the permitted fields', () async {
    final journal = RecoveryLog();
    addTearDown(journal.close);
    final metadata = api.SnapshotMetadata(instanceId: 'private-instance');
    metadata.revision += 2;
    final status = api.Status(
      metadata: metadata,
      activeProfileId: 'private-profile',
      accountId: 'private-account',
      nodeId: 'private-node',
      hostname: 'private-host',
      overlayAddresses: ['192.0.2.9'],
      serviceState: api.ServiceState.SERVICE_STATE_ERROR,
      failures: [
        api.Failure(
          code: api.ErrorCode.ERROR_CODE_POLICY_BLOCKED,
          reasonKey: 'private-reason',
        ),
      ],
    );
    final reply = api.Diagnostics(
      metadata: metadata,
      client: api.BuildIdentity(version: 'v0.2.3', commit: 'private-commit'),
      status: status,
    );
    Future<String> report({
      String profileId = 'private-profile',
      api.Status? baseline,
    }) => prepareReportPreview(
      journal: journal,
      servicePage: (_) async => null,
      serviceCurrent: () => true,
      serviceInstanceId: 'private-instance',
      serviceProfileId: profileId,
      baselineStatus: baseline,
      serviceDiagnostics: (_) async => reply,
    );
    final visible = await report();
    expect(visible, contains('Версия Client: v0.2.3'));
    expect(visible, contains('SERVICE_STATE_ERROR'));
    expect(visible, contains('ERROR_CODE_POLICY_BLOCKED'));
    expect(visible, isNot(contains('private-')));
    expect(visible, isNot(contains('192.0.2.9')));

    final wrongProfile = await report(profileId: 'another-profile');
    expect(wrongProfile, contains('Снимок состояния Client: Недоступен'));
    expect(wrongProfile, isNot(contains('v0.2.3')));
    final newer = status.deepCopy();
    newer.metadata.revision += 1;
    final stale = await report(baseline: newer);
    expect(stale, contains('Снимок состояния Client: Недоступен'));
    expect(stale, isNot(contains('ERROR_CODE_POLICY_BLOCKED')));
  });

  api.ListRecentLogsResponse page(String instance, String next) =>
      api.ListRecentLogsResponse(
        page: api.PageResponse(
          metadata: api.SnapshotMetadata(instanceId: instance),
          nextPageToken: next,
        ),
        logs: [
          api.LogEntry(
            timestamp: Timestamp.fromDateTime(
              DateTime.now().toUtc().subtract(const Duration(minutes: 1)),
            ),
            message: '{"msg":"client.connection.attempt_failed"}',
          ),
        ],
      );

  test(
    'a page from another Client instance invalidates the service data',
    () async {
      final journal = RecoveryLog()..record(RecoveryEvent.uiStarted);
      addTearDown(journal.close);
      final report = await prepareReportPreview(
        journal: journal,
        servicePage: (cursor) async =>
            cursor.isEmpty ? page('session', 'next') : page('other', ''),
        serviceCurrent: () => true,
        serviceInstanceId: 'session',
        serviceVersion: '1.2.3',
      );
      expect(report, contains('Журнал Client: Недоступен'));
      expect(report, isNot(contains('Версия Client: 1.2.3')));
      expect(report, isNot(contains('Ошибка подключения')));
      expect(report, contains('Интерфейс: uiStarted'));
    },
  );

  test(
    'a profile change discards even already collected service events',
    () async {
      final journal = RecoveryLog();
      addTearDown(journal.close);
      var sameScope = true;
      final report = await prepareReportPreview(
        journal: journal,
        servicePage: (cursor) async {
          if (cursor.isEmpty) return page('session', 'next');
          sameScope = false;
          return page('session', '');
        },
        serviceCurrent: () => sameScope,
        serviceInstanceId: 'session',
      );
      expect(report, contains('Журнал Client: Недоступен'));
      expect(report, isNot(contains('Ошибка подключения')));
    },
  );

  test(
    'a repeated continuation is marked partial without adding its page',
    () async {
      final journal = RecoveryLog();
      addTearDown(journal.close);
      final report = await prepareReportPreview(
        journal: journal,
        servicePage: (_) async => page('session', 'next'),
        serviceCurrent: () => true,
        serviceInstanceId: 'session',
      );
      expect(report, contains('Журнал Client: Доступен частично'));
      expect(RegExp('Ошибка подключения').allMatches(report), hasLength(1));
    },
  );

  testWidgets('export uses the previewed text and edits require preview', (
    tester,
  ) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticReportScreen(
          prepare: () async => 'Отчёт без службы',
          save: (report) async {
            saved.add(report);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Сохранить в файл');
    final preview = find.text('Просмотреть отчёт');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ошибка при запуске');
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(save).onPressed, isNull);
    expect(saved, isEmpty);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    final visible = tester.widget<SelectableText>(find.byType(SelectableText));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved, [visible.data]);
    expect(find.text('Отчёт сохранён.'), findsOneWidget);
  });

  testWidgets(
    'explicit send reuses reviewed bytes and confirms only a receipt',
    (tester) async {
      final attempts = <ReviewedReport>[];
      final end = DateTime.utc(2026, 12, 8);
      await tester.pumpWidget(
        MaterialApp(
          home: DiagnosticReportScreen(
            prepare: () async => 'Локальная диагностика',
            save: (_) async => true,
            createSubmission: (description) => ReviewedReport.prepare((
              start: end.subtract(const Duration(hours: 24)),
              end: end,
              ui: const [],
              uiIncomplete: false,
              service: const [],
              serviceCoverage: 'Недоступен',
              uiVersion: '0.1.0',
              serviceVersion: null,
              osVersion: '10.0.26300',
              architecture: 'amd64',
              incident: null,
              state: null,
            ), description),
            submit: (entry) async {
              attempts.add(entry);
              return attempts.length == 1
                  ? (outcome: ReportAttemptOutcome.unknown, number: null)
                  : (
                      outcome: ReportAttemptOutcome.accepted,
                      number: 'fixture-42',
                    );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      final send = find.widgetWithText(FilledButton, 'Отправить отчёт');
      final review = find.text('Просмотреть отчёт');
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      await tester.tap(review);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Проверка');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
      expect(attempts, isEmpty);
      await tester.tap(review);
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(find.textContaining('Номер:'), findsNothing);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(attempts, hasLength(2));
      expect(identical(attempts.first, attempts.last), isTrue);
      expect(find.text('Отчёт принят. Номер: fixture-42'), findsOneWidget);
      expect(tester.widget<FilledButton>(send).onPressed, isNull);
    },
  );
}
