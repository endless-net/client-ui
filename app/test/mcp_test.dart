import 'dart:io';

import 'package:endlessnet_client_ui/mcp/protocol.dart';
import 'package:endlessnet_client_ui/mcp/recovery_log.dart';
import 'package:endlessnet_client_ui/mcp/service_events.dart';
import 'package:flutter_test/flutter_test.dart';

Json request(String method, {Object? id, Json? params}) => {
  'jsonrpc': '2.0',
  'method': method,
  'id': ?id,
  'params': ?params,
};

void main() {
  test('offline failure snapshot expires and respects the requested limit', () {
    const data =
        '[{"msg":"client.worker.failed","time":"2026-12-26T20:07:28Z","reason":"recovery_deadline"},'
        '{"msg":"client.lifecycle","time":"2026-12-26T20:05:00Z"}]';
    final now = DateTime.utc(2026, 12, 27, 19);
    expect(
      failureEntries(data, now, 1).single['message'],
      contains('recovery_deadline'),
    );
    expect(failureEntries(data, now, 100), hasLength(2));
    expect(
      failureEntries(data, now.add(const Duration(hours: 2)), 100),
      isEmpty,
    );
    expect(
      failureEntries(
        data.replaceFirst('client.worker.failed', 'other'),
        now,
        1,
      ),
      isEmpty,
    );
  });
  test(
    'SCM reports only allowed service fields and distinguishes exit codes',
    () {
      const xml =
          '<EventID Qualifiers="49152">7024</EventID>'
          '<TimeCreated SystemTime="2026-12-26T20:07:38.8561506Z"/>'
          '<Computer>private</Computer><Data Name="param1">EndlessNet Client</Data>'
          '<Data Name="param2">%%8</Data>';
      expect(serviceEvent(xml), {
        'time': '2026-12-26T20:07:38.856150Z',
        'eventId': 7024,
        'service': 'endlessnet-client',
        'serviceExitCode': 8,
      });
      expect(
        serviceEvent(xml.replaceFirst('7024', '7023'))?['win32ExitCode'],
        8,
      );
      expect(
        serviceEvent(xml.replaceFirst('Client', 'Updater'))?['service'],
        'endlessnet-updater',
      );
      expect(serviceEvent(xml.replaceFirst('Client', 'Other')), isNull);
      expect(serviceEvent(xml.replaceFirst('7024', '7045')), isNull);
    },
  );

  test('offline logs survive event failure and respect revocation', () async {
    final recovery = [
      {'sequence': 1},
      {'sequence': 2},
    ];
    final page = await offlineClientLogs(
      1,
      recovery,
      () => true,
      read: (_) => throw Exception('private'),
    );
    expect(page['source'], 'windows_scm');
    expect(page['clientServiceLogsAvailable'], false);
    expect(page['eventsUnavailable'], true);
    expect(page['recentRecovery'], [recovery.last]);
    var allowed = true;
    expect(
      await offlineClientLogs(
        1,
        recovery,
        () => allowed,
        read: (_) async {
          allowed = false;
          return {
            'entries': [
              {'eventId': 7024},
            ],
          };
        },
      ),
      {'error': 'accessRevoked'},
    );
  });
  test('recovery keeps valid slots around gaps and a truncated tail', () async {
    final directory = await Directory.systemTemp.createTemp('recovery-batch');
    addTearDown(() => directory.delete(recursive: true));
    final path = File('${directory.path}${Platform.pathSeparator}recovery.bin');
    Future<(File, void Function())> acquire() async => (path, () {});
    var now = DateTime.utc(2026, 12, 8);
    final log = RecoveryLog(clock: () => now);
    await log.open(acquire);
    for (var i = 0; i < 6; i++) {
      log.record(RecoveryEvent.connecting);
      if (i == 1) now = now.add(const Duration(hours: 23));
    }
    await log.close();
    final bytes = await path.readAsBytes();
    bytes.fillRange(3 * 512, 4 * 512, 0);
    await path.writeAsBytes(bytes.sublist(0, bytes.length - 1));
    now = now.add(const Duration(hours: 2));
    final reopened = RecoveryLog(clock: () => now);
    addTearDown(reopened.close);
    await reopened.open(acquire);
    expect(reopened.storageUnavailable, false);
    expect(reopened.historyGap, true);
    expect(reopened.snapshot().map((entry) => entry['sequence']), [3, 5]);
    await reopened.close();
    final disk = await path.readAsBytes();
    expect(disk.take(1024), everyElement(0));
    expect(disk.skip(1024), bytes.skip(1024).take(bytes.length - 1025));
  });

  test(
    'expired recovery slots are cleared on disk when the log reopens',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'endlessnet-recovery-expiry-test',
      );
      final path = File(
        '${directory.path}${Platform.pathSeparator}recovery.bin',
      );
      addTearDown(() async {
        if (await path.exists()) await path.delete();
        await directory.delete();
      });
      Future<(File, void Function())> acquire() async => (path, () {});
      var now = DateTime.utc(2026, 12, 8);
      final first = RecoveryLog(clock: () => now);
      addTearDown(first.close);
      await first.open(acquire);
      first.record(RecoveryEvent.openingFailed);
      now = now.add(const Duration(hours: 23));
      first.record(RecoveryEvent.recovered);
      await first.close();
      expect(await path.readAsString(), contains('openingFailed'));
      now = now.add(const Duration(hours: 2));
      final reopened = RecoveryLog(clock: () => now);
      addTearDown(reopened.close);
      await reopened.open(acquire);

      expect(reopened.snapshot().map((entry) => entry['event']), ['recovered']);
      expect(reopened.historyGap, true);
      reopened.record(RecoveryEvent.connected);
      await reopened.close();
      final disk = await path.readAsString();
      expect(disk, isNot(contains('openingFailed')));
      expect(disk, contains('recovered'));
      final finalOpen = RecoveryLog(clock: () => now);
      addTearDown(finalOpen.close);
      await finalOpen.open(acquire);
      expect(finalOpen.snapshot().map((entry) => entry['sequence']), [2, 3]);
    },
  );

  test(
    'report distinguishes an unconfirmed exit from an orderly shutdown',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'endlessnet-report-history-test',
      );
      addTearDown(() => directory.delete(recursive: true));
      final path = File(
        '${directory.path}${Platform.pathSeparator}recovery.bin',
      );
      Future<(File, void Function())> acquire() async => (path, () {});

      final first = RecoveryLog();
      await first.open(acquire);
      first.startUiSession();
      first.record(RecoveryEvent.connecting);
      await first.close();

      final second = RecoveryLog();
      await second.open(acquire);
      expect(second.startUiSession(), true);
      expect(second.startUiSession(), false);
      final report = await second.forReport(DateTime.now().toUtc());
      expect(report.incomplete, false);
      expect(report.records.map((record) => record.event), [
        RecoveryEvent.uiStarted,
        RecoveryEvent.connecting,
        RecoveryEvent.previousUiExitUnconfirmed,
        RecoveryEvent.uiStarted,
      ]);
      final later = await second.forReport(
        DateTime.now().toUtc().add(const Duration(hours: 25)),
      );
      expect(later.records, isEmpty);
      second.stopUiSession();
      await second.close();

      final third = RecoveryLog();
      await third.open(acquire);
      expect(third.startUiSession(), false);
      final next = await third.forReport(DateTime.now().toUtc());
      expect(next.records.map((record) => record.event).toList().sublist(4), [
        RecoveryEvent.uiStopped,
        RecoveryEvent.uiStarted,
      ]);
      await third.close();
    },
  );

  test('saved recovery is independent of ordinary logs and survives rotation and reopening', () async {
    final directory = await Directory.systemTemp.createTemp(
      'endlessnet-recovery-test',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = File('${directory.path}${Platform.pathSeparator}recovery.bin');
    Future<(File, void Function())> acquire() async => (path, () {});
    final first = UiDiagnostics();
    await first.recovery.open(acquire);
    for (var i = 0; i < 258; i++) {
      first.recovery.record(
        RecoveryEvent.readFailed,
        stage: RecoveryStage.status,
        cause: RecoveryCause.timeout,
      );
      first.record('updates', 'checking');
    }
    first.recovery.record(RecoveryEvent.recovered);
    for (var i = 0; i < 260; i++) {
      first.record('updates', 'checking');
    }
    await first.recovery.close();
    expect(await path.length(), 256 * 512);

    final reopened = UiDiagnostics();
    await reopened.recovery.open(acquire);
    final page = reopened.read({'source': 'recovery', 'limit': 1});
    expect(page['historyGap'], true);
    expect(page['nextCursor'], 4);
    expect(page['storageUnavailable'], false);
    expect((page['entries'] as List<Json>).single['state'], {
      'stage': 'status',
      'cause': 'timeout',
    });
    final tail = reopened.read({'source': 'recovery', 'after': 258});
    expect(tail['hasMore'], false);
    expect((tail['entries'] as List<Json>).single['event'], 'recovered');
    expect(reopened.read({})['entries'], isEmpty);
    await reopened.recovery.close();
  });

  test('storage failure leaves safe recovery events readable', () async {
    final diagnostics = UiDiagnostics();
    await diagnostics.recovery.open(
      () async => throw const FileSystemException('raw path'),
    );
    diagnostics.recovery.record(RecoveryEvent.recovered);
    final page = diagnostics.read({'source': 'recovery'});
    expect(page['storageUnavailable'], true);
    final ordinary = diagnostics.read({})['entries'] as List<Json>;
    expect(ordinary.single['state'], {
      'operation': 'recovery.acquire',
      'reason': 'filesystem',
    });
    expect(ordinary.toString(), isNot(contains('raw path')));
    expect((page['entries'] as List<Json>).single['event'], 'recovered');
    expect(page.toString(), isNot(contains('raw path')));
    await diagnostics.recovery.close();
  });

  test(
    'binds initialization and the closed tool set to each session',
    () async {
      final invoked = <String>[];
      final session = UiMcpSession((name, _) async {
        invoked.add(name);
        return {'fresh': true};
      });
      final list = request('tools/list', id: 3);
      expect((await session.handle(list))?['error'], isNotNull);
      expect(
        await session.handle(request('notifications/initialized')),
        isNull,
      );
      final init = await session.handle(
        request(
          'initialize',
          id: 1,
          params: {
            'protocolVersion': '2025-11-25',
            'capabilities': <String, Object?>{},
            'clientInfo': <String, Object?>{'name': 'test', 'version': '1'},
          },
        ),
      );
      expect((init?['result'] as Json)['protocolVersion'], '2025-11-25');
      expect((await session.handle(list))?['error'], isNotNull);
      await session.handle(request('notifications/initialized'));
      final tools =
          ((await session.handle(list))?['result'] as Json)['tools']
              as List<Json>;
      expect(tools.map((tool) => tool['name']), [
        'app_status',
        'logs_read',
        'client_logs_read',
        'connectivity_refresh',
        'connectivity_connect',
        'connectivity_disconnect',
      ]);

      for (final (name, args) in [
        for (final tool in [
          'rdp_targets',
          'vnc_targets',
          'rdp_start',
          'vnc_start',
          'rdp_screenshot',
          'vnc_screenshot',
          'app_launch',
        ])
          (tool, <String, Object?>{}),
        ('rpc_call', <String, Object?>{}),
        ('connectivity_connect', <String, Object?>{'profile': 'other'}),
        ('logs_read', <String, Object?>{'limit': 101}),
        ('logs_read', <String, Object?>{'source': 'other'}),
        ('client_logs_read', <String, Object?>{'after': 1}),
        ('client_logs_read', <String, Object?>{'pageToken': 1}),
        ('client_logs_read', <String, Object?>{'source': 'other'}),
        (
          'client_logs_read',
          <String, Object?>{'source': 'offline', 'pageToken': 'cursor'},
        ),
      ]) {
        final response = await session.handle(
          request(
            'tools/call',
            id: 4,
            params: {'name': name, 'arguments': args},
          ),
        );
        expect(response?['error'], isNotNull);
      }
      expect(invoked, isEmpty);
      final refresh = await session.handle(
        request('tools/call', id: 5, params: {'name': 'connectivity_refresh'}),
      );
      expect((refresh?['result'] as Json)['structuredContent'], {
        'fresh': true,
      });
      final logs = await session.handle(
        request(
          'tools/call',
          id: 6,
          params: {
            'name': 'client_logs_read',
            'arguments': {'pageToken': 'cursor', 'limit': 20},
          },
        ),
      );
      expect((logs?['result'] as Json)['structuredContent'], {'fresh': true});
      final recovery = await session.handle(
        request(
          'tools/call',
          id: 7,
          params: {
            'name': 'logs_read',
            'arguments': {'source': 'recovery', 'after': 1},
          },
        ),
      );
      expect((recovery?['result'] as Json)['structuredContent'], {
        'fresh': true,
      });
      final offline = await session.handle(
        request(
          'tools/call',
          id: 8,
          params: {
            'name': 'client_logs_read',
            'arguments': {'source': 'offline'},
          },
        ),
      );
      expect(offline?['error'], isNull);
      expect(invoked, [
        'connectivity_refresh',
        'client_logs_read',
        'logs_read',
        'client_logs_read',
      ]);
    },
  );

  test(
    'reports evicted events and continues from the last returned cursor',
    () {
      final log = UiDiagnostics();
      for (var i = 0; i < 260; i++) {
        log.record('test', 'change');
      }
      final first = log.read({'limit': 2});
      expect(first['historyGap'], true);
      expect(first['hasMore'], true);
      expect(first['nextCursor'], 6);
      final second = log.read({'after': first['nextCursor'], 'limit': 1});
      expect((second['entries'] as List<Json>).single['sequence'], 7);
      expect(second['historyGap'], false);
      final end = log.read({'after': 260});
      expect(end['entries'], isEmpty);
      expect(end['hasMore'], false);
      expect(log.read({'after': 300})['cursorAhead'], true);
    },
  );
}
