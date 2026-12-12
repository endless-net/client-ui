import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/connectivity/crypto_suite.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Only a confirmed current path shows a negotiated suite', () {
    const suite = 'noise-ikhfs-psk2-x25519-mlkem768-chachapoly-blake2s';
    final peer = api.PeerTransportStatus(requestedCryptoSuite: suite);
    for (final path in [
      api.PathKind.PATH_KIND_DIRECT,
      api.PathKind.PATH_KIND_RELAY,
    ]) {
      peer.selectedPath = path;
      peer.clearEstablishedCryptoSuite();
      expect(cryptoSuiteLabel(peer, fresh: true), isNot(contains('ML-KEM')));
      peer.establishedCryptoSuite = suite;
      expect(
        cryptoSuiteLabel(peer, fresh: true),
        contains('X25519 + ML-KEM-768'),
      );
      expect(cryptoSuiteLabel(peer, fresh: false), isNot(contains('ML-KEM')));
    }
    peer.clearSelectedPath();
    expect(cryptoSuiteLabel(peer, fresh: true), isNot(contains('ML-KEM')));
    peer.selectedPath = api.PathKind.PATH_KIND_DIRECT;
    peer.establishedCryptoSuite = 'unknown-secret';
    expect(
      cryptoSuiteLabel(peer, fresh: true),
      'Неизвестный профиль шифрования',
    );
  });
}
