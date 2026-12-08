import 'dart:convert';
import 'dart:io';

import 'package:endlessnet_client_ui/diagnostics/report_queue.dart';
import 'package:endlessnet_client_ui/diagnostics/windows_report_queue_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Windows queue uses DPAPI, locks one writer and restores identical bytes',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('diag-queue-test-');
      final root = Directory(
        '${sandbox.path}\\EndlessNet.ClientUi.Diagnostics',
      );
      final blob = File('${root.path}\\queue.bin');
      final staging = File('${root.path}\\queue.next');
      final lock = File('${root.path}\\queue.lock');
      addTearDown(() async {
        if (await blob.exists()) await blob.delete();
        if (await staging.exists()) await staging.delete();
        if (await lock.exists()) await lock.delete();
        if (await root.exists()) await root.delete();
        await sandbox.delete();
      });

      final firstStorage = await WindowsReportQueueStorage.open(
        userData: sandbox,
      );
      addTearDown(firstStorage.close);
      final queue = ReportQueue(firstStorage);
      final snapshot = utf8.encode('synthetic diagnostic payload');
      final id = await queue.enqueue(snapshot);
      final disk = await blob.readAsBytes();
      final asText = latin1.decode(disk);
      expect(asText, isNot(contains(latin1.decode(snapshot))));
      expect(asText, isNot(contains(base64Encode(snapshot))));
      await expectLater(
        WindowsReportQueueStorage.open(userData: sandbox),
        throwsA(isA<FileSystemException>()),
      );
      await firstStorage.close();
      await staging.writeAsBytes([1, 2, 3]);

      final reopened = await WindowsReportQueueStorage.open(userData: sandbox);
      addTearDown(reopened.close);
      expect(await staging.exists(), false);
      final resumed = ReportQueue(reopened);
      final attempt = (await resumed.beginAttempt())!;
      expect(attempt.id, id);
      expect(attempt.snapshot, snapshot);
      expect(
        await resumed.complete(attempt, ReportAttemptOutcome.accepted),
        true,
      );
      expect(await resumed.beginAttempt(), isNull);

      final tampered = await blob.readAsBytes();
      tampered[tampered.length ~/ 2] ^= 0x80;
      await blob.writeAsBytes(tampered);
      await expectLater(resumed.beginAttempt(), throwsStateError);
    },
    skip: !Platform.isWindows,
  );
}
