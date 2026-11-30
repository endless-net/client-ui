import 'dart:convert';
import 'dart:io';

/// Measures a single ICMP echo to the IPv4 overlay address supplied by ListPeers.
Future<String?> probeOverlayPing(String address) async {
  final ip = InternetAddress.tryParse(address);
  if (ip == null || ip.type != InternetAddressType.IPv4) return null;

  final windows = Platform.isWindows;
  final executable = windows
      ? "${Platform.environment['SystemRoot']}\\System32\\ping.exe"
      : Platform.isMacOS
      ? '/sbin/ping'
      : '/usr/bin/ping';
  final args = windows
      ? ['-4', '-n', '1', '-w', '2000', ip.address]
      : ['-n', '-c', '1', '-W', Platform.isMacOS ? '2000' : '2', ip.address];
  try {
    final reply = await Process.run(
      executable,
      args,
      environment: windows ? null : {'LC_ALL': 'C'},
      stdoutEncoding: latin1,
      stderrEncoding: latin1,
    );
    if (reply.exitCode != 0) return null;
    return parseOverlayPing(reply.stdout as String, windows: windows);
  } on ProcessException {
    return null;
  }
}

String? parseOverlayPing(String output, {required bool windows}) {
  // Windows localizes the time label and unit. TTL identifies an IPv4 echo reply.
  final match =
      (windows
              ? RegExp(
                  r'([=<])\s*(\d+)[^\d\r\n]*\bTTL\s*=',
                  caseSensitive: false,
                )
              : RegExp(r'\btime([=<])\s*([\d.]+)\s*ms'))
          .firstMatch(output);
  if (match == null) return null;
  final value = double.tryParse(match[2]!);
  if (value == null || !value.isFinite) return null;
  if (match[1] == '<' || (value > 0 && value < 1)) return '<1 мс';
  return '${value.round()} мс';
}
