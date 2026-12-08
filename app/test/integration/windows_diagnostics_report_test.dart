import 'dart:io';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/app/windows_config_reader.dart';
import 'package:endlessnet_client_ui/client/windows_pipe.dart';
import 'package:endlessnet_client_ui/diagnostics/report_preview.dart';
import 'package:endlessnet_client_ui/mcp/recovery_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final library = Platform.environment['ENDLESSNET_DIAGNOSTICS_TEST_PIPE_DLL'];
  test(
    'local report restores a prior UI incident alongside installed Client data',
    () async {
      final config = await readInstalledWindowsLaunchConfig(library!);
      final connection = await connectWindowsEnrollment(
        config: config.pipe,
        expectedContractSha256: config.contractSha256,
        maxFailureBytes: config.failureMaxBytes,
      );
      addTearDown(connection.close);

      final client = connection.client;
      final status = await client.status(config.rpcTimeout);
      final profileId = status.activeProfileId;
      expect(profileId.isNotEmpty, isTrue, reason: 'Active profile required');
      final directory = await Directory.systemTemp.createTemp(
        'endlessnet-diagnostics-ipc-',
      );
      final file = File(
        '${directory.path}${Platform.pathSeparator}recovery.bin',
      );
      Future<(File, void Function())> acquire() async => (file, () {});
      addTearDown(() async {
        if (await file.exists()) await file.delete();
        await directory.delete();
      });
      final previous = RecoveryLog();
      addTearDown(previous.close);
      await previous.open(acquire);
      expect(previous.startUiSession(), isFalse);
      previous.record(RecoveryEvent.connecting);
      await previous.close();

      final journal = RecoveryLog();
      addTearDown(journal.close);
      await journal.open(acquire);
      expect(journal.startUiSession(), isTrue);
      final report = await prepareReportPreview(
        journal: journal,
        servicePage: (cursor) => client.recentLogs(
          api.ListRecentLogsRequest(
            profile: api.ProfileRef(profileId: profileId),
            page: api.PageRequest(pageToken: cursor, pageSize: 50),
          ),
          config.rpcTimeout,
        ),
        serviceCurrent: () => true,
        serviceInstanceId: config.pipe.instanceId,
        serviceProfileId: profileId,
        baselineStatus: status,
        serviceDiagnostics: (timeout) => client.diagnostics(profileId, timeout),
      );
      expect(report, contains('Интерфейс: uiStarted'));
      expect(report, contains('Интерфейс: connecting'));
      expect(report, contains('Интерфейс: previousUiExitUnconfirmed'));
      expect(report, contains('Состояние Client:'));
      expect(report, contains('Журнал Client: Доступен'));
      expect(report.contains(profileId), isFalse);
      expect(report.contains(config.pipe.instanceId), isFalse);
    },
    skip: !Platform.isWindows || library == null,
    timeout: const Timeout(Duration(seconds: 20)),
  );
}
