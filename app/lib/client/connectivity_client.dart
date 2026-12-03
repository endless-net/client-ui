import 'package:endlessnet_client_api/client_api.dart' as api;

// The implementation applies these deadlines to the real authenticated IPC.
// Only producer DTOs cross this boundary; UI never owns daemon lifetime.
abstract interface class ConnectivityClient {
  Stream<api.WatchEventsResponse> watchEvents();
  Future<api.RuntimeInfo> runtimeInfo(Duration timeout);
  Future<api.Status> status(Duration timeout);
  Future<void> connect(api.ConnectRequest request, Duration timeout);
  Future<void> disconnect(api.DisconnectRequest request, Duration timeout);
}

abstract interface class DiagnosticsClient {
  Future<api.Diagnostics> diagnostics(String profileId, Duration timeout);
}

abstract interface class SettingsClient {
  Future<api.ListManagedSettingsResponse> listSettings(
    api.ListManagedSettingsRequest request,
    Duration timeout,
  );
  Future<void> setPreferences(
    api.SetPreferencesRequest request,
    Duration timeout,
  );
  Future<void> resetPreferences(
    api.ResetPreferencesRequest request,
    Duration timeout,
  );
}

abstract interface class PeerClient {
  Future<api.ListPeersResponse> listPeers(
    api.ListPeersRequest request,
    Duration timeout,
  );
}

abstract interface class ResourceClient {
  Future<api.ListResourcesResponse> listResources(
    api.ListResourcesRequest request,
    Duration timeout,
  );
}
