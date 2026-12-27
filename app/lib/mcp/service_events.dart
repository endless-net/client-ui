import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../app/windows_config_reader.dart';

typedef ServiceDiagnostic = Map<String, Object?>;

// Read only SCM records. Never forward raw XML, account, paths or computer name.
ServiceDiagnostic? serviceEvent(String xml) {
  final id = RegExp(r'<EventID[^>]*>(7023|7024|7031|7034)</EventID>')
      .firstMatch(xml)?[1];
  final time = RegExp(r"""<TimeCreated SystemTime=['"]([^'"]+)['"]""")
      .firstMatch(xml)?[1];
  final service = RegExp(
    r"""<Data Name=['"]param1['"]>EndlessNet (Client|Updater)</Data>""",
  ).firstMatch(xml)?[1];
  final timestamp = DateTime.tryParse(time ?? '');
  if (id == null || service == null || timestamp == null) return null;
  final code = RegExp(r"""<Data Name=['"]param2['"]>%%([0-9]{1,10})</Data>""")
      .firstMatch(xml)?[1];
  return {
    'time': timestamp.toUtc().toIso8601String(),
    'service': 'endlessnet-${service.toLowerCase()}',
    'eventId': int.parse(id),
    if (id == '7024' && code != null) 'serviceExitCode': int.parse(code),
    if (id == '7023' && code != null) 'win32ExitCode': int.parse(code),
  };
}

const _query =
    "*[System[Provider[@Name='Service Control Manager'] and "
    "(EventID=7023 or EventID=7024 or EventID=7031 or EventID=7034) and "
    "TimeCreated[timediff(@SystemTime) <= 86400000]] and "
    "EventData[Data='EndlessNet Client' or Data='EndlessNet Updater']]";

ServiceDiagnostic _readWindows(int limit) => using((arena) {
  final lib = DynamicLibrary.open('wevtapi.dll');
  final query = lib
      .lookupFunction<
        IntPtr Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32),
        int Function(int, Pointer<Utf16>, Pointer<Utf16>, int)
      >('EvtQuery');
  final next = lib
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Uint32,
          Pointer<IntPtr>,
          Uint32,
          Uint32,
          Pointer<Uint32>,
        ),
        int Function(int, int, Pointer<IntPtr>, int, int, Pointer<Uint32>)
      >('EvtNext');
  final render = lib
      .lookupFunction<
        Int32 Function(
          IntPtr,
          IntPtr,
          Uint32,
          Uint32,
          Pointer<Uint16>,
          Pointer<Uint32>,
          Pointer<Uint32>,
        ),
        int Function(
          int,
          int,
          int,
          int,
          Pointer<Uint16>,
          Pointer<Uint32>,
          Pointer<Uint32>,
        )
      >('EvtRender');
  final close = lib.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
    'EvtClose',
  );
  final lastError = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<Uint32 Function(), int Function()>('GetLastError');
  final event = arena<IntPtr>();
  final count = arena<Uint32>();
  final used = arena<Uint32>();
  final properties = arena<Uint32>();
  const bytes = 32768;
  final buffer = arena<Uint16>(bytes ~/ 2);
  final entries = <ServiceDiagnostic>[];
  final handle = query(
    0,
    'System'.toNativeUtf16(allocator: arena),
    _query.toNativeUtf16(allocator: arena),
    0x201,
  ); // channel path, newest first
  if (handle == 0) return {'eventsUnavailable': true};
  try {
    for (var i = 0; i < limit; i++) {
      if (next(handle, 1, event, 0, 0, count) == 0) {
        if (lastError() != 259) {
          return {'entries': entries, 'eventsUnavailable': true};
        }
        break;
      }
      try {
        if (render(0, event.value, 1, bytes, buffer, used, properties) == 0) {
          return {'entries': entries, 'eventsUnavailable': true};
        }
        final record = serviceEvent(buffer.cast<Utf16>().toDartString());
        if (record == null) {
          return {'entries': entries, 'eventsUnavailable': true};
        }
        entries.add(record);
      } finally {
        close(event.value);
      }
    }
    return {'entries': entries};
  } finally {
    close(handle);
  }
});

// Query local SERVICE_STATUS with SC_MANAGER_CONNECT and SERVICE_QUERY_STATUS.
ServiceDiagnostic _statuses() => using((arena) {
  final lib = DynamicLibrary.open('advapi32.dll');
  final open = lib
      .lookupFunction<
        IntPtr Function(Pointer<Utf16>, Pointer<Utf16>, Uint32),
        int Function(Pointer<Utf16>, Pointer<Utf16>, int)
      >('OpenSCManagerW');
  final service = lib
      .lookupFunction<
        IntPtr Function(IntPtr, Pointer<Utf16>, Uint32),
        int Function(int, Pointer<Utf16>, int)
      >('OpenServiceW');
  final query = lib
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Uint32>),
        int Function(int, Pointer<Uint32>)
      >('QueryServiceStatus');
  final close = lib.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
    'CloseServiceHandle',
  );
  final manager = open(nullptr, nullptr, 1);
  if (manager == 0) return {'unavailable': true};
  try {
    final result = <String, Object?>{};
    final status = arena<Uint32>(7);
    for (final name in ['endlessnet-client', 'endlessnet-updater']) {
      final handle = service(manager, name.toNativeUtf16(allocator: arena), 4);
      try {
        result[name] = handle == 0 || query(handle, status) == 0
            ? {'unavailable': true}
            : {
                'state': switch (status[1]) {
                  1 => 'stopped',
                  2 => 'starting',
                  3 => 'stopping',
                  4 => 'running',
                  5 => 'continuing',
                  6 => 'pausing',
                  7 => 'paused',
                  _ => 'unknown',
                },
                'win32ExitCode': status[3],
                if (status[3] == 1066) 'serviceExitCode': status[4],
              };
      } finally {
        if (handle != 0) close(handle);
      }
    }
    return result;
  } finally {
    close(manager);
  }
});

List<ServiceDiagnostic> failureEntries(String data, DateTime now, int limit) {
  if (data.length > 32768) return [];
  final records = jsonDecode(data);
  if (records is! List ||
      records.isEmpty ||
      records.length > 101 ||
      records.first is! ServiceDiagnostic ||
      records.first['msg'] != 'client.worker.failed') {
    return [];
  }
  final entries = <ServiceDiagnostic>[];
  for (final record in records.take(limit)) {
    if (record is! ServiceDiagnostic || record['time'] is! String) return [];
    final time = DateTime.tryParse(record['time'] as String);
    if (time == null ||
        time.isAfter(now) ||
        time.isBefore(now.subtract(const Duration(days: 1)))) {
      break;
    }
    entries.add({
      'time': time.toUtc().toIso8601String(),
      'message': jsonEncode(record),
    });
  }
  return entries;
}

Future<ServiceDiagnostic> _snapshot(int limit) async {
  try {
    final library = File(Platform.resolvedExecutable).parent.uri
        .resolve('endlessnet_windows_pipe.dll')
        .toFilePath();
    final directory = await readWindowsProgramDataDirectory(library);
    final bytes = await readWindowsAdminFile(
      '$directory\\EndlessNet\\Client\\last-worker-failure.json',
      library,
    );
    final entries = failureEntries(
      utf8.decode(bytes),
      DateTime.now().toUtc(),
      limit,
    );
    if (entries.isNotEmpty) {
      return {'source': 'client_failure_snapshot', 'entries': entries};
    }
  } catch (_) {
    // Missing, unreadable and malformed files cannot disable SCM diagnostics.
  }
  return {};
}

Future<ServiceDiagnostic> _systemEvents(int limit) async {
  if (!Platform.isWindows) return {'eventsUnavailable': true};
  final snapshot = _snapshot(limit)
      .timeout(const Duration(seconds: 1), onTimeout: () => {});
  final scm =
      await Isolate.run(() {
        final services = _statuses();
        try {
          return {'services': services, ..._readWindows(limit)};
        } catch (_) {
          return {'services': services, 'eventsUnavailable': true};
        }
      }).timeout(
        const Duration(seconds: 1),
        onTimeout: () => {'eventsUnavailable': true},
      );
  final saved = await snapshot;
  return {
    ...scm,
    if (saved.isNotEmpty) 'windowsEvents': scm['entries'] ?? const [],
    ...saved,
  };
}

Future<ServiceDiagnostic> offlineClientLogs(
  int limit,
  List<ServiceDiagnostic> recovery,
  bool Function() authorized, {
  bool sessionReady = false,
  Future<ServiceDiagnostic> Function(int)? read,
}) async {
  if (!authorized()) return {'error': 'accessRevoked'};
  ServiceDiagnostic events;
  try {
    events = await (read ?? _systemEvents)(limit)
        .timeout(const Duration(seconds: 2));
  } catch (_) {
    events = {'eventsUnavailable': true};
  }
  if (!authorized()) return {'error': 'accessRevoked'};
  return {
    'source': 'windows_scm',
    if (!sessionReady) 'clientServiceLogsAvailable': false,
    'entries': const [],
    ...events,
    'nextPageToken': '',
    'recentRecovery': recovery.reversed.take(limit).toList(),
  };
}
