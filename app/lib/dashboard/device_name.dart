import 'package:endlessnet_client_api/client_api.dart' as api;

const androidEnrollmentPlaceholder = 'EndlessNet-Android-Emulator';

// Old enrollments retain their server identity. Include the overlay address
// in the label to distinguish multiple phones with the same placeholder.
String deviceName(api.Peer peer) {
  if (peer.hostname == androidEnrollmentPlaceholder) {
    return 'Android · ${peer.overlayAddresses.firstOrNull ?? peer.id}';
  }
  return peer.hostname.isEmpty ? peer.id : peer.hostname;
}
