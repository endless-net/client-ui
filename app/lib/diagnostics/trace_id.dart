import 'dart:math';

final _random = Random.secure();
final _traceIdPattern = RegExp(r'^[0-9a-f]{32}$');

String? diagnosticTraceId(Object? value) =>
    value is String &&
        _traceIdPattern.hasMatch(value) &&
        value != '00000000000000000000000000000000'
    ? value
    : null;

({String id, String traceparent}) newDiagnosticTrace() {
  final id = _hexIdentifier(16);
  return (id: id, traceparent: '00-$id-${_hexIdentifier(8)}-00');
}

String _hexIdentifier(int bytes) {
  while (true) {
    final value = List.generate(bytes, (_) => _random.nextInt(256));
    if (value.any((byte) => byte != 0)) {
      return value.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    }
  }
}
