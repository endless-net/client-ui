import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

typedef ActionSpec = ({String id, String title, String condition});
typedef WidgetSpec = ({
  String key,
  String title,
  String preview,
  List<String> sizes,
  String? action,
  String? packageValue,
});

String _text(Object? value) {
  if (value is! String ||
      value.trim().isEmpty ||
      value.length > 512 ||
      RegExp(r'[\x00-\x1f\u202a-\u202e]').hasMatch(value)) {
    throw const FormatException();
  }
  return value;
}

String _id(Object? value) {
  final id = _text(value);
  if (!RegExp(r'^[a-z][a-z0-9_-]{0,62}$').hasMatch(id)) {
    throw const FormatException();
  }
  return id;
}

Future<String> _read(File file) async {
  final data = await file
      .openRead(0, 65537)
      .fold<List<int>>([], (a, b) => a..addAll(b));
  if (data.length > 65536) throw const FormatException();
  return utf8.decode(data);
}

class DesktopApp {
  DesktopApp(
    this.binary,
    this.fingerprint,
    Map<String, dynamic> json,
    String owner,
  ) : id = _text(json['id']),
      name = _text(json['name']),
      publisher = _id(json['publisher']),
      version = _text(json['version']),
      description = _text(json['description']),
      platform = _text(json['platform']),
      digest = _text(json['sha256']) {
    if (json['format'] != 1 ||
        publisher != owner ||
        id.split('.').length != 2 ||
        id.split('.').first != publisher ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
      throw const FormatException();
    }
    _id(id.split('.').last);
    for (final a in json['actions'] as List) {
      final action = (
        id: _id(a['id']),
        title: _text(a['title']),
        condition: _text(a['condition']),
      );
      if (!{'address', 'ipv4', 'ipv6'}.contains(action.condition) ||
          actions.any((v) => v.id == action.id)) {
        throw const FormatException();
      }
      actions.add(action);
    }
    for (final w in json['widgets'] as List) {
      final key = '$id.${_id(w["id"])}';
      final sizes = (w['sizes'] as List).cast<String>().toSet().toList();
      final action = w['action'] as String?;
      final source = w['source'] ?? 'file';
      if (!{'package', 'file'}.contains(source) ||
          widgets.any((v) => v.key == key) ||
          sizes.isEmpty ||
          !{'1x1', '2x1', '2x2'}.containsAll(sizes) ||
          action != null && !actions.any((v) => v.id == action)) {
        throw const FormatException();
      }
      widgets.add((
        key: key,
        title: _text(w['title']),
        preview: _text(w['preview']),
        sizes: sizes,
        action: action,
        packageValue: source == 'package' ? '$description · $version' : null,
      ));
    }
  }
  final File binary;
  final String id,
      name,
      publisher,
      description,
      version,
      platform,
      digest,
      fingerprint;
  final actions = <ActionSpec>[];
  final widgets = <WidgetSpec>[];
  Future<bool> valid() async =>
      await FileSystemEntity.type(binary.path, followLinks: false) ==
          FileSystemEntityType.file &&
      (await sha256.bind(binary.openRead()).first).toString() == digest;
}

class AppRegistry {
  AppRegistry(this.root, this.user);
  static AppRegistry? get desktop {
    if (!Platform.isWindows) return null;
    final home = Platform.environment['LOCALAPPDATA'];
    final system = Platform.environment['ProgramFiles'];
    if (home == null || system == null) return null;
    return AppRegistry(
      Directory('$system/EndlessNet'),
      Directory('$home/EndlessNet'),
    );
  }

  final Directory root, user;
  Future<List<DesktopApp>> scan({bool catalog = false}) async {
    final base = Directory('${root.path}/${catalog ? "Catalog" : "Apps"}');
    final found = <String, DesktopApp>{};
    final conflicts = <String>{};
    if (!await base.exists()) return [];
    await for (final owner in base.list(followLinks: false)) {
      if (owner is! Directory) continue;
      final publisher = owner.uri.pathSegments.where((x) => x.isNotEmpty).last;
      try {
        await for (final entry in owner.list(followLinks: false)) {
          try {
            if (catalog
                ? entry is! File || !entry.path.endsWith('.json')
                : entry is! Directory) {
              continue;
            }
            final path = catalog
                ? entry.path.substring(0, entry.path.length - 5)
                : entry.path;
            final file = File(catalog ? entry.path : '$path/app.json');
            if (await FileSystemEntity.type(file.path, followLinks: false) !=
                FileSystemEntityType.file) {
              continue;
            }
            final source = await _read(file);
            final app = DesktopApp(
              File(catalog ? '$path.msi' : '$path/app.exe'),
              sha256.convert(utf8.encode(source)).toString(),
              jsonDecode(source),
              publisher,
            );
            final leaf = File(path).uri.pathSegments.last;
            if (catalog
                ? leaf != app.id && leaf != '${app.id}-${app.version}'
                : leaf != app.id) {
              continue;
            }
            if (!catalog &&
                (app.platform != 'windows-x64' || !await app.valid())) {
              continue;
            }
            final key = catalog
                ? '${app.id}/${app.version}/${app.platform}'
                : app.id;
            if (found.containsKey(key)) conflicts.add(key);
            found[key] = app;
          } catch (_) {
            continue;
          }
        }
      } on FileSystemException {
        continue;
      }
    }
    found.removeWhere((k, v) => conflicts.contains(k));
    return found.values.toList()..sort((a, b) => a.id.compareTo(b.id));
  }

  Future<bool> current(DesktopApp app, {bool catalog = false}) async =>
      (await scan(catalog: catalog)).any(
        (a) =>
            a.id == app.id &&
            a.binary.path == app.binary.path &&
            a.fingerprint == app.fingerprint,
      );
  Future<void> install(DesktopApp app) async {
    if (!Platform.isWindows ||
        app.platform != 'windows-x64' ||
        !await current(app, catalog: true) ||
        !await app.valid()) {
      throw const FormatException();
    }
    final result = await Process.run(
      '${Platform.environment["SystemRoot"]}/System32/msiexec.exe',
      ['/i', app.binary.absolute.path],
    );
    if (![0, 3010].contains(result.exitCode)) throw StateError('installer');
  }

  LocalLayout layout(String profile, String account) => LocalLayout(
    File(
      '${user.path}/widgets/${sha256.convert(utf8.encode(jsonEncode([profile, account])))}.json',
    ),
  );
  Future<String> data(WidgetSpec w) async {
    if (w.packageValue != null) return w.packageValue!;
    final file = File('${user.path}/providers/${w.key}.json');
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return 'Нет данных';
    }
    final value = jsonDecode(await _read(file));
    if (value is List) return value.take(12).map(_text).join('\n');
    return _text(value);
  }
}

class LocalLayout {
  LocalLayout(this.file);
  final File file;
  Future<Map<String, String>> load() async {
    if (!await file.exists()) return {};
    final result = Map<String, String>.from(jsonDecode(await _read(file)));
    if (result.keys.any(
          (key) =>
              key.split('.').length != 3 ||
              key.split('.').any((id) => _id(id) != id),
        ) ||
        result.values.any((size) => !{'1x1', '2x1', '2x2'}.contains(size))) {
      throw const FormatException();
    }
    return result;
  }

  Future<void> save(Map<String, String> items) async {
    final bytes = utf8.encode(jsonEncode(items));
    if (bytes.length > 65536) throw const FormatException();
    await file.parent.create(recursive: true);
    final temp = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
    );
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(file.path);
  }
}
