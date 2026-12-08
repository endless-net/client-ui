import 'package:endlessnet_client_api/client_api.dart' as api;

enum DiagnosticIncident {
  connectionFailed('Не удалось подключиться.'),
  disconnected('Подключение неожиданно прервалось.'),
  serviceUnavailable('Не удалось запустить локальное подключение к Client.'),
  previousExitUnconfirmed('Прошлый запуск завершился без подтверждения.');

  const DiagnosticIncident(this.message);

  final String message;
}

/// Consumes confirmed status snapshots. UI dismissal does not reset an incident.
class ConnectionIncidents {
  String? _profile;
  bool _connected = false;
  bool _reported = false;

  DiagnosticIncident? observe(
    api.Status status, {
    required bool retryScheduled,
  }) {
    if (_profile != status.activeProfileId) {
      _profile = status.activeProfileId;
      _connected = false;
      _reported = false;
    }
    if (status.activeProfileId.isEmpty ||
        status.userDisconnected ||
        status.intent.desiredState !=
            api.DesiredState.DESIRED_STATE_CONNECTED) {
      _connected = false;
      _reported = false;
      return null;
    }
    final phase = status.connectionPhase;
    if (phase == api.ConnectionPhase.CONNECTION_PHASE_CONNECTED ||
        phase == api.ConnectionPhase.CONNECTION_PHASE_LOCAL_READY) {
      _connected = true;
      _reported = false;
      return null;
    }
    if (_reported) return null;
    final terminal =
        status.serviceState == api.ServiceState.SERVICE_STATE_ERROR &&
        !retryScheduled;
    if (_connected &&
        (phase == api.ConnectionPhase.CONNECTION_PHASE_DISCONNECTED ||
            terminal)) {
      _reported = true;
      return DiagnosticIncident.disconnected;
    }
    if (terminal) {
      _reported = true;
      return DiagnosticIncident.connectionFailed;
    }
    return null;
  }
}
