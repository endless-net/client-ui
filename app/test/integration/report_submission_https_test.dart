import 'dart:io';

import 'package:endlessnet_client_diagnostics_api/endlessnet_client_diagnostics_api.dart'
    as api;
import 'package:endlessnet_client_ui/diagnostics/report_queue.dart';
import 'package:endlessnet_client_ui/diagnostics/report_submission.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';

class _FixtureTrust extends HttpOverrides {
  _FixtureTrust(this.trust);
  final SecurityContext trust;

  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(trust);
}

void main() {
  final cert = Platform.environment['ENDLESSNET_DIAGNOSTICS_FIXTURE_CERT'];
  final key = Platform.environment['ENDLESSNET_DIAGNOSTICS_FIXTURE_KEY'];
  test(
    'generated SDK submits over HTTPS and retries the same reviewed snapshot',
    () async {
      final tls = SecurityContext()
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3
        ..useCertificateChain(cert!)
        ..usePrivateKey(key!);
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        tls,
      );
      addTearDown(() => server.close(force: true));
      final reports = <api.SubmitReportRequest>[];
      final now = DateTime.now().toUtc();
      server.listen((request) async {
        expect(request.method, 'POST');
        expect(
          request.uri.path,
          '/clientdiagnostics.v0.ReportSubmissionService/SubmitReport',
        );
        expect(request.headers.value('authorization'), isNull);
        expect(request.headers.value(HttpHeaders.acceptEncodingHeader), isNull);
        final bytes = await request.expand((chunk) => chunk).toList();
        reports.add(api.SubmitReportRequest.fromBuffer(bytes));
        if (reports.length == 1) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"code":"unavailable","message":"fixture"}');
        } else {
          request.response.headers.contentType = ContentType(
            'application',
            'proto',
          );
          final receipt = api.SubmitReportResponse(
            reportNumber: 'test-report-number',
            acceptedAt: Timestamp.fromDateTime(now),
          );
          switch (reports.length) {
            case 2:
              receipt.clearAcceptedAt();
            case 3:
              receipt.acceptedAt.nanos = 1000000000;
            case 4:
              receipt.reportNumber = 'invalid receipt';
          }
          request.response.add(receipt.writeToBuffer());
        }
        await request.response.close();
      });
      final sender = ReportSender.configured(
        'https://127.0.0.1:${server.port}',
      )!;
      final report = ReviewedReport.prepare((
        start: now.subtract(const Duration(hours: 24)),
        end: now,
        ui: const [],
        uiIncomplete: false,
        service: const [],
        serviceCoverage: 'Недоступен',
        uiVersion: 'v0.1.0',
        serviceVersion: null,
        osVersion: '10.0.26300',
        architecture: 'amd64',
        incident: null,
        state: null,
      ), 'Синтетическое описание')!;
      final trust = SecurityContext()
        ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3
        ..setTrustedCertificates(cert);
      Future<ReportDelivery> send() => HttpOverrides.runWithHttpOverrides(
        () =>
            sender.submit(report.bytes, report.key, const Duration(seconds: 3)),
        _FixtureTrust(trust),
      );
      final first = await send();
      expect(first.outcome, ReportAttemptOutcome.retryable);
      expect(first.number, isNull);
      for (var attempt = 0; attempt < 3; attempt++) {
        final incomplete = await send();
        expect(incomplete.outcome, ReportAttemptOutcome.unknown);
        expect(incomplete.number, isNull);
      }
      final confirmed = await send();
      expect(confirmed.outcome, ReportAttemptOutcome.accepted);
      expect(confirmed.number, 'test-report-number');
      expect(reports, hasLength(5));
      for (final attempt in reports.skip(1)) {
        expect(
          attempt.submissionKey,
          orderedEquals(reports.first.submissionKey),
        );
        expect(attempt.snapshot, orderedEquals(reports.first.snapshot));
      }
      expect(
        api.ReportSnapshot.fromBuffer(reports.last.snapshot).userDescription,
        'Синтетическое описание',
      );
    },
    skip: cert == null || key == null,
  );
}
