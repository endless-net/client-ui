import 'dart:async';
import 'dart:typed_data';

import 'package:endlessnet_client_ui/diagnostics/report_queue.dart';
import 'package:endlessnet_client_ui/diagnostics/report_queue_delivery.dart';
import 'package:endlessnet_client_ui/diagnostics/report_screen.dart';
import 'package:endlessnet_client_ui/diagnostics/report_submission.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FixtureStorage implements PrivateReportQueueStorage {
  String? persisted;
  bool failWrite = false;

  @override
  Future<String?> read(int maxBytes) async => persisted;

  @override
  Future<void> replace(String contents) async {
    if (failWrite) throw StateError('storage unavailable');
    persisted = contents;
  }
}

void main() {
  testWidgets('only confirmed preview is queued and can be cancelled', (
    tester,
  ) async {
    final storage = FixtureStorage();
    final clock = DateTime.utc(2026, 12, 8);
    final queue = ReportQueue(storage, clock: () => clock);
    var networkCalls = 0;
    final delivery = ReportQueueDelivery(
      queue,
      (_, _, _) async {
        networkCalls++;
        return (outcome: ReportAttemptOutcome.rejected, number: null);
      },
      () async {},
      clock: () => clock,
    );
    ReviewedReport? reviewed;
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticReportScreen(
          prepare: () async => 'Локальная диагностика',
          save: (_) async => true,
          queue: Future.value(delivery),
          createSubmission: (description) => reviewed = ReviewedReport.prepare((
            start: clock,
            end: clock,
            ui: const [],
            uiIncomplete: false,
            service: const [],
            serviceCoverage: 'Недоступен',
            uiVersion: 'v0.1.0',
            serviceVersion: null,
            osVersion: '10.0.26100',
            architecture: 'amd64',
            incident: null,
            state: null,
          ), description),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final enqueue = find.widgetWithText(OutlinedButton, 'Отправить позже');
    expect(tester.widget<OutlinedButton>(enqueue).enabled, isFalse);
    await tester.tap(find.text('Просмотреть отчёт'));
    await tester.pumpAndSettle();
    await tester.tap(enqueue);
    await tester.pumpAndSettle();
    expect(delivery.status.value, isEmpty);
    await tester.tap(find.text('Назад'));
    await tester.pumpAndSettle();
    expect(delivery.status.value, isEmpty);
    await tester.tap(enqueue);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Разрешить отправку'));
    await tester.pumpAndSettle();
    expect(delivery.status.value, hasLength(1));
    final restored = ReportQueue(storage, clock: () => clock);
    final entry = (await restored.beginAttempt())!;
    expect(entry.key, reviewed!.key);
    expect(entry.snapshot, reviewed!.bytes);
    final cancel = find.widgetWithText(TextButton, 'Отменить');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(delivery.status.value, isEmpty);
    expect(networkCalls, 0);
    expect(
      await ReportQueue(storage, clock: () => clock).beginAttempt(),
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await delivery.close();
  });

  test('resumes saved consent and records only the receipt', () async {
    final storage = FixtureStorage();
    final now = DateTime.utc(2026, 12, 8);
    DateTime window() => now;
    const origin = 'https://receiver.example';
    final queue = ReportQueue(storage, origin: origin, clock: window);
    final key = Uint8List.fromList(List.filled(32, 7));
    final snapshot = Uint8List.fromList([11, 12, 13]);
    final id = await queue.enqueue(snapshot, submissionKey: key);
    expect(await queue.enqueue(snapshot, submissionKey: key), id);
    final restarted = ReportQueue(storage, origin: origin, clock: window);
    final delivery = ReportQueueDelivery(
      restarted,
      (sent, sentKey, timeout) async {
        expect(sent, snapshot);
        expect(sentKey, key);
        expect(timeout, ReportQueue.attemptTimeout);
        return (outcome: ReportAttemptOutcome.accepted, number: 'fixture-42');
      },
      () async {},
      clock: window,
    );
    addTearDown(delivery.close);
    final receipt = Completer<String>();
    delivery.status.addListener(() {
      if (delivery.status.value.singleOrNull?.number case final number?) {
        receipt.complete(number);
      }
    });
    expect(
      await receipt.future.timeout(const Duration(seconds: 2)),
      'fixture-42',
    );
    await delivery.close();
    final afterRestart = ReportQueue(storage, origin: origin, clock: window);
    expect(await afterRestart.beginAttempt(), isNull);
    expect((await afterRestart.statuses()).single.number, 'fixture-42');
    expect(storage.persisted, isNot(contains('CwwN')));
  });

  test('a different origin discards prior permission to send', () async {
    final storage = FixtureStorage();
    final queue = ReportQueue(storage, origin: 'https://first.example');
    await queue.enqueue(Uint8List.fromList([1, 2, 3]));
    final redirected = ReportQueue(storage, origin: 'https://second.example');
    expect(await redirected.beginAttempt(), isNull);
    expect(await queue.statuses(), isEmpty);
  });

  test('delivery cannot outlast the remaining consent window', () async {
    final storage = FixtureStorage();
    var now = DateTime.utc(2026, 12, 8);
    DateTime clock() => now;
    final queue = ReportQueue(storage, clock: clock);
    await queue.enqueue(Uint8List.fromList([1, 2, 3]));

    const remaining = Duration(seconds: 1);
    now = now.add(ReportQueue.lifetime - remaining);
    final timeout = Completer<Duration>();
    final delivery = ReportQueueDelivery(
      queue,
      (_, _, deadline) async {
        timeout.complete(deadline);
        return (outcome: ReportAttemptOutcome.unknown, number: null);
      },
      () async {},
      clock: clock,
    );
    addTearDown(delivery.close);

    expect(await timeout.future.timeout(const Duration(seconds: 2)), remaining);
    await delivery.close();
    now = now.add(remaining);
    expect(await ReportQueue(storage, clock: clock).beginAttempt(), isNull);
  });

  test('a restarted queue reuses the saved bytes and submission key', () async {
    final storage = FixtureStorage();
    var now = DateTime.utc(2026, 12, 8);
    ReportQueue open() => ReportQueue(storage, clock: () => now);
    final queue = open();
    final input = Uint8List.fromList([1, 2, 3]);
    final id = await queue.enqueue(input);
    input[0] = 9;
    final first = (await queue.beginAttempt())!;
    expect(first.snapshot, [1, 2, 3]);
    expect(first.number, 1);
    expect(await queue.cancel(id), false);

    final restarted = open();
    expect(await restarted.beginAttempt(), isNull);
    now = now.add(const Duration(seconds: 30));
    final retry = (await restarted.beginAttempt())!;
    expect(retry.id, id);
    expect(retry.number, 2);
    expect(retry.key, first.key);
    expect(retry.snapshot, first.snapshot);
    expect(
      await restarted.complete(first, ReportAttemptOutcome.accepted),
      false,
    );
    expect(
      await restarted.complete(retry, ReportAttemptOutcome.accepted),
      true,
    );
    expect(await open().beginAttempt(), isNull);
  });

  test('cancelled and expired entries cannot start after restart', () async {
    final storage = FixtureStorage();
    var now = DateTime.utc(2026, 12, 8);
    ReportQueue open() => ReportQueue(storage, clock: () => now);
    final queue = open();
    final id = await queue.enqueue(Uint8List.fromList([1]));
    expect(await queue.cancel(id), true);
    expect(await open().beginAttempt(), isNull);
    await queue.enqueue(Uint8List.fromList([2]));
    now = now.add(ReportQueue.lifetime);
    expect(await open().beginAttempt(), isNull);
    for (var index = 0; index < ReportQueue.capacity; index++) {
      await queue.enqueue(Uint8List.fromList([3]));
    }
    await expectLater(queue.enqueue(Uint8List.fromList([4])), throwsStateError);
  });

  test('failure before saving an attempt cannot start a send', () async {
    final storage = FixtureStorage();
    var now = DateTime.utc(2026, 12, 8);
    final queue = ReportQueue(storage, clock: () => now);
    await queue.enqueue(Uint8List.fromList([1]));
    storage.failWrite = true;
    await expectLater(queue.beginAttempt(), throwsStateError);
    storage.failWrite = false;
    for (var number = 1; number <= ReportQueue.maxAttempts; number++) {
      final attempt = (await queue.beginAttempt())!;
      expect(attempt.number, number);
      expect(await queue.complete(attempt, ReportAttemptOutcome.unknown), true);
      now = now.add(const Duration(minutes: 5));
    }
    expect(await ReportQueue(storage, clock: () => now).beginAttempt(), isNull);
  });
}
