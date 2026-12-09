import 'dart:convert';
import 'dart:typed_data';

import 'package:endlessnet_client_api/client_api.dart' as api;

// Только локальная корреляция UI. Proof, URL и credentials здесь не хранятся.
final class SessionLoginCorrelation {
  const SessionLoginCorrelation({
    required this.profileId,
    required this.controlOrigin,
    required this.nodeId,
    required this.requestId,
    required this.purpose,
  });
  final String profileId, controlOrigin, nodeId, requestId;
  final api.SessionLoginPurpose purpose;

  bool same(SessionLoginCorrelation other) =>
      profileId == other.profileId &&
      controlOrigin == other.controlOrigin &&
      nodeId == other.nodeId &&
      purpose == other.purpose &&
      requestId == other.requestId;
  void validate() {
    final origin = Uri.tryParse(controlOrigin);
    if (profileId.isEmpty ||
        profileId.length > 256 ||
        !const [api.SessionLoginPurpose.SESSION_LOGIN_PURPOSE_USER_SESSION]
            .contains(purpose) ||
        nodeId.isEmpty ||
        nodeId.length > 256 ||
        !RegExp(
          r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
        ).hasMatch(requestId) ||
        requestId == '00000000-0000-0000-0000-000000000000' ||
        origin == null ||
        origin.scheme != 'https' ||
        origin.origin != controlOrigin ||
        origin.userInfo.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment) {
      throw const FormatException('invalid session login correlation');
    }
  }

  Uint8List encode() {
    validate();
    return Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'profile': profileId,
          'origin': controlOrigin,
          'node': nodeId,
          'request': requestId,
          'purpose': purpose.value,
        }),
      ),
    );
  }

  static SessionLoginCorrelation decode(List<int> bytes) {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, dynamic> ||
        value.length != 5 ||
        !value.keys.toSet().containsAll({
          'profile',
          'origin',
          'node',
          'request',
        })) {
      throw const FormatException('invalid session login record');
    }
    if (value.entries.any((e) => e.key != 'purpose' && e.value is! String) ||
        value.length == 5 &&
            (!value.containsKey('purpose') || value['purpose'] is! int)) {
      throw const FormatException('invalid session login record');
    }
    final purpose = api.SessionLoginPurpose.valueOf(value['purpose'] as int);
    if (purpose == null) {
      throw const FormatException('invalid session login purpose');
    }
    final result = SessionLoginCorrelation(
      profileId: value['profile'] as String,
      controlOrigin: value['origin'] as String,
      nodeId: value['node'] as String,
      requestId: value['request'] as String,
      purpose: purpose,
    );
    result.validate();
    return result;
  }
}

abstract interface class SessionLoginCorrelationStore {
  Future<SessionLoginCorrelation?> readSessionLogin(
    String profile,
    String origin,
  );
  // Завершение означает durable flush исходного UUID до первого Start.
  Future<void> saveSessionLogin(SessionLoginCorrelation value);
}
