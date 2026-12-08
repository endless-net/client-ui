import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/diagnostics/incident.dart';
import 'package:flutter_test/flutter_test.dart';

api.Status status({
  api.ConnectionPhase phase = api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTED,
  api.ServiceState state = api.ServiceState.SERVICE_STATE_DISCONNECTED,
  bool userDisconnected = false,
}) => api.Status(
  activeProfileId: 'test-profile',
  intent: api.ConnectionIntent(
    desiredState: userDisconnected
        ? api.DesiredState.DESIRED_STATE_DISCONNECTED
        : api.DesiredState.DESIRED_STATE_CONNECTED,
  ),
  userDisconnected: userDisconnected,
  serviceState: state,
  connectionPhase: phase,
);

void main() {
  test('only terminal failure offers a report, once per incident', () {
    final incidents = ConnectionIncidents();
    final error = status(state: api.ServiceState.SERVICE_STATE_ERROR);
    expect(incidents.observe(error, retryScheduled: true), isNull);
    expect(
      incidents.observe(error, retryScheduled: false),
      DiagnosticIncident.connectionFailed,
    );
    expect(incidents.observe(error, retryScheduled: false), isNull);
    incidents.observe(
      status(phase: api.ConnectionPhase.CONNECTION_PHASE_CONNECTED),
      retryScheduled: false,
    );
    expect(
      incidents.observe(error, retryScheduled: false),
      DiagnosticIncident.disconnected,
    );
  });

  test('a requested disconnect does not offer a report', () {
    final incidents = ConnectionIncidents();
    final connected = status(
      phase: api.ConnectionPhase.CONNECTION_PHASE_CONNECTED,
    );
    incidents.observe(connected, retryScheduled: false);
    expect(
      incidents.observe(status(userDisconnected: true), retryScheduled: false),
      isNull,
    );
    incidents.observe(connected, retryScheduled: false);
    expect(
      incidents.observe(status(), retryScheduled: true),
      DiagnosticIncident.disconnected,
    );
    expect(incidents.observe(status(), retryScheduled: true), isNull);
  });
}
