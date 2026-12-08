import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:connectrpc/connect.dart' as connect;
import 'package:connectrpc/protobuf.dart';
import 'package:connectrpc/protocol/connect.dart' as protocol;
import 'package:endlessnet_client_diagnostics_api/endlessnet_client_diagnostics_api.dart'
    as api;
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';

import '../mcp/recovery_log.dart';
import 'incident.dart';
import 'report_preview.dart';
import 'report_queue.dart';

final class ReviewedReport {
  ReviewedReport._(api.ReportSnapshot snapshot)
    : preview = const JsonEncoder.withIndent('  ')
          .convert(snapshot.toProto3Json()),
      bytes = snapshot.writeToBuffer().asUnmodifiableView(),
      key = _submissionKey();

  final String preview;
  final Uint8List bytes;
  final Uint8List key;

  static ReviewedReport? prepare(ReportContent content, String description) {
    final uiVersion = content.uiVersion;
    final osVersion = content.osVersion;
    if (uiVersion == null || osVersion == null) return null;
    final serviceVersion = content.serviceVersion;
    final hasServiceHistory =
        serviceVersion != null && content.serviceCoverage != 'Недоступен';
    final state = content.state;
    final events =
        [
          for (final record in content.ui) _uiEvent(record),
          if (hasServiceHistory)
            for (final (time, event) in content.service)
              _serviceEvent(time, event),
        ]..sort(
          (a, b) =>
              a.observedAt.toDateTime().compareTo(b.observedAt.toDateTime()),
        );
    return ReviewedReport._(
      api.ReportSnapshot(
        schemaVersion: 1,
        windowStart: Timestamp.fromDateTime(content.start),
        windowEnd: Timestamp.fromDateTime(content.end),
        uiVersion: uiVersion,
        clientVersion: serviceVersion ?? '',
        osVersion: osVersion,
        architecture: content.architecture,
        failureKind: switch (content.incident) {
          DiagnosticIncident.connectionFailed =>
            api.FailureKind.FAILURE_KIND_CONNECT_FAILED,
          DiagnosticIncident.disconnected =>
            api.FailureKind.FAILURE_KIND_DISCONNECTED,
          DiagnosticIncident.previousExitUnconfirmed =>
            api.FailureKind.FAILURE_KIND_UI_CRASH,
          DiagnosticIncident.serviceUnavailable =>
            api.FailureKind.FAILURE_KIND_SERVICE_UNAVAILABLE,
          null => api.FailureKind.FAILURE_KIND_MANUAL,
        },
        sources: [
          api.SourceStatus(
            source: api.EventSource.EVENT_SOURCE_UI,
            coverage: content.uiIncomplete
                ? api.SourceCoverage.SOURCE_COVERAGE_TRUNCATED
                : api.SourceCoverage.SOURCE_COVERAGE_AVAILABLE,
          ),
          api.SourceStatus(
            source: api.EventSource.EVENT_SOURCE_CLIENT,
            coverage: !hasServiceHistory
                ? api.SourceCoverage.SOURCE_COVERAGE_UNAVAILABLE
                : content.serviceCoverage == 'Доступен'
                ? api.SourceCoverage.SOURCE_COVERAGE_AVAILABLE
                : api.SourceCoverage.SOURCE_COVERAGE_TRUNCATED,
          ),
        ],
        events: events,
        userDescription: description,
        clientState: state == null
            ? null
            : api.ClientState(
                serviceState: state.service,
                connectionPhase: state.connection,
                controlState: state.control,
                failureCodes: state.failures,
              ),
      ),
    );
  }
}

Uint8List _submissionKey() {
  final random = Random.secure();
  return Uint8List.fromList(List.generate(32, (_) => random.nextInt(256)))
      .asUnmodifiableView();
}

api.DiagnosticEvent _uiEvent(RecoveryRecord value) => api.DiagnosticEvent(
  source: api.EventSource.EVENT_SOURCE_UI,
  observedAt: Timestamp.fromDateTime(value.time),
  eventCode: switch (value.event) {
    RecoveryEvent.uiStarted => api.EventCode.EVENT_CODE_STARTED,
    RecoveryEvent.uiStopped => api.EventCode.EVENT_CODE_STOPPED,
    RecoveryEvent.connecting || RecoveryEvent.connectRequested =>
      api.EventCode.EVENT_CODE_CONNECT_REQUESTED,
    RecoveryEvent.disconnectRequested =>
      api.EventCode.EVENT_CODE_DISCONNECT_REQUESTED,
    RecoveryEvent.connected => api.EventCode.EVENT_CODE_CONNECTED,
    RecoveryEvent.disconnected => api.EventCode.EVENT_CODE_DISCONNECTED,
    RecoveryEvent.scheduled ||
    RecoveryEvent.reconnecting => api.EventCode.EVENT_CODE_RETRY_SCHEDULED,
    RecoveryEvent.recovered => api.EventCode.EVENT_CODE_SERVICE_RECOVERED,
    RecoveryEvent.previousUiExitUnconfirmed =>
      api.EventCode.EVENT_CODE_CRASH_RECOVERED,
    RecoveryEvent.readFailed ||
    RecoveryEvent.openingFailed => api.EventCode.EVENT_CODE_OPERATION_FAILED,
  },
  failureCode: switch (value.cause) {
    RecoveryCause.timeout => api.FailureCode.FAILURE_CODE_TIMEOUT,
    RecoveryCause.authentication => api.FailureCode.FAILURE_CODE_ACCESS_DENIED,
    RecoveryCause.unavailable || RecoveryCause.componentUnavailable =>
      api.FailureCode.FAILURE_CODE_SERVICE_UNAVAILABLE,
    RecoveryCause.configuration => api.FailureCode.FAILURE_CODE_CONFIGURATION,
    null => api.FailureCode.FAILURE_CODE_UNSPECIFIED,
    _ => api.FailureCode.FAILURE_CODE_OTHER,
  },
  operationId: value.traceId,
);

api.DiagnosticEvent _serviceEvent(DateTime time, ServiceReportEvent event) =>
    api.DiagnosticEvent(
      source: api.EventSource.EVENT_SOURCE_CLIENT,
      observedAt: Timestamp.fromDateTime(time),
      eventCode: switch (event.kind) {
        'connect' => api.EventCode.EVENT_CODE_CONNECT_REQUESTED,
        'disconnect' => api.EventCode.EVENT_CODE_DISCONNECT_REQUESTED,
        'connecting' => api.EventCode.EVENT_CODE_CONNECT_REQUESTED,
        _ => api.EventCode.EVENT_CODE_OPERATION_FAILED,
      },
      failureCode: switch (event.kind) {
        'timeout' => api.FailureCode.FAILURE_CODE_TIMEOUT,
        'failed' => api.FailureCode.FAILURE_CODE_TUNNEL_FAILED,
        _ => api.FailureCode.FAILURE_CODE_UNSPECIFIED,
      },
      operationId: event.traceId,
      outcome: switch (event.outcome) {
        'started' => api.EventOutcome.EVENT_OUTCOME_STARTED,
        'success' => api.EventOutcome.EVENT_OUTCOME_PROCESSED,
        'failure' => api.EventOutcome.EVENT_OUTCOME_FAILED,
        'denied' => api.EventOutcome.EVENT_OUTCOME_DENIED,
        'limited' => api.EventOutcome.EVENT_OUTCOME_LIMITED,
        'cancelled' => api.EventOutcome.EVENT_OUTCOME_CANCELLED,
        'deadline' => api.EventOutcome.EVENT_OUTCOME_DEADLINE,
        _ => api.EventOutcome.EVENT_OUTCOME_UNSPECIFIED,
      },
    );

final class ReportSender {
  ReportSender._(this.endpoint);

  final Uri endpoint;

  static ReportSender? configured(String value) {
    final url = Uri.tryParse(value);
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        (url.path.isNotEmpty && url.path != '/')) {
      return null;
    }
    return ReportSender._(url);
  }

  Future<ReportDelivery> submit(
    Uint8List bytes,
    Uint8List key,
    Duration timeout,
  ) async {
    if (bytes.isEmpty ||
        bytes.length > ReportQueue.maxSnapshotBytes ||
        key.length != 32 ||
        timeout <= Duration.zero ||
        timeout > ReportQueue.attemptTimeout) {
      return (outcome: ReportAttemptOutcome.rejected, number: null);
    }
    final security = SecurityContext(withTrustedRoots: true)
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3;
    final http = HttpClient(context: security)
      ..connectionTimeout = timeout
      ..autoUncompress = false;
    final signal = connect.CancelableSignal();
    try {
      final client = api.ReportSubmissionServiceClient(
        protocol.Transport(
          baseUrl: endpoint.origin,
          codec: const ProtoCodec(),
          httpClient: (request) => _exchange(http, request),
        ),
      );
      final reply = await client
          .submitReport(
            api.SubmitReportRequest(submissionKey: key, snapshot: bytes),
            signal: signal,
          )
          .timeout(timeout);
      final number = reply.reportNumber;
      final acceptedAt = reply.acceptedAt;
      final acceptedSeconds = acceptedAt.seconds.toInt();
      // google.protobuf.Timestamp permits years 0001 through 9999.
      const firstTimestampSecond = -62135596800;
      const lastTimestampSecond = 253402300799;
      if (!reply.hasAcceptedAt() ||
          acceptedSeconds < firstTimestampSecond ||
          acceptedSeconds > lastTimestampSecond ||
          acceptedAt.nanos < 0 ||
          acceptedAt.nanos >= 1000000000 ||
          !RegExp(r'^[A-Za-z0-9-]{1,80}$').hasMatch(number)) {
        return (outcome: ReportAttemptOutcome.unknown, number: null);
      }
      return (outcome: ReportAttemptOutcome.accepted, number: number);
    } on connect.ConnectException catch (error) {
      final outcome = switch (error.code) {
        connect.Code.unavailable ||
        connect.Code.resourceExhausted => ReportAttemptOutcome.retryable,
        connect.Code.invalidArgument ||
        connect.Code.alreadyExists ||
        connect.Code.permissionDenied ||
        connect.Code.unauthenticated ||
        connect.Code.unimplemented ||
        connect.Code.notFound ||
        connect.Code.failedPrecondition => ReportAttemptOutcome.rejected,
        _ => ReportAttemptOutcome.unknown,
      };
      return (outcome: outcome, number: null);
    } on Exception {
      return (outcome: ReportAttemptOutcome.unknown, number: null);
    } finally {
      signal.cancel();
      http.close(force: true);
    }
  }

  Future<connect.HttpResponse> _exchange(
    HttpClient http,
    connect.HttpRequest request,
  ) async {
    final url = Uri.parse(request.url);
    if (url.origin != endpoint.origin) {
      throw const FormatException('unexpected diagnostics origin');
    }
    final outbound = await http.openUrl(request.method, url);
    outbound.followRedirects = false;
    // Let Connect negotiate encodings it can decode, not dart:io defaults.
    outbound.headers.removeAll(HttpHeaders.acceptEncodingHeader);
    for (final header in request.header.entries) {
      outbound.headers.add(header.name, header.value);
    }
    if (request.body case final body?) await outbound.addStream(body);
    final inbound = await outbound.close();
    final headers = connect.Headers();
    inbound.headers.forEach(headers.set);
    return connect.HttpResponse(
      inbound.statusCode,
      headers,
      _boundedBody(inbound),
      connect.Headers(),
    );
  }

  Stream<Uint8List> _boundedBody(HttpClientResponse inbound) async* {
    var received = 0;
    await for (final chunk in inbound) {
      received += chunk.length;
      if (received > 4096) throw const FormatException('large report receipt');
      yield Uint8List.fromList(chunk);
    }
  }
}
