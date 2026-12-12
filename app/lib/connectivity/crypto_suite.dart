import 'package:endlessnet_client_api/client_api.dart' as api;

const _hybrid = 'noise-ikhfs-psk2-x25519-mlkem768-chachapoly-blake2s';

// Only the active channel can attest a negotiated suite. Never render raw
// identifiers from an unknown profile or infer a handshake from configuration.
String cryptoSuiteLabel(api.PeerTransportStatus peer, {required bool fresh}) {
  if (!fresh) return 'Шифрование не подтверждено';
  final active =
      peer.selectedPath == api.PathKind.PATH_KIND_DIRECT ||
      peer.selectedPath == api.PathKind.PATH_KIND_RELAY;
  if (active && peer.establishedCryptoSuite == _hybrid) {
    return 'Шифрование · X25519 + ML-KEM-768';
  }
  if (active && peer.establishedCryptoSuite.isNotEmpty) {
    return 'Неизвестный профиль шифрования';
  }
  return 'Шифрование не подтверждено';
}
