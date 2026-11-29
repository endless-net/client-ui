import 'dart:async';

import 'package:flutter/foundation.dart';

import 'releases.dart';

enum UpdateStatus {
  checking,
  current,
  available,
  installing,
  completed,
  restart,
  failed,
}

final class UpdateController extends ChangeNotifier {
  UpdateController(
    this.current,
    this.source,
    this.install, {
    this.installedVersion,
  });
  final Future<ReleaseVersion> Function()? installedVersion;
  final ReleaseVersion current;
  final ReleaseSource source;
  final Future<int> Function(WindowsRelease) install;
  UpdateStatus status = UpdateStatus.checking;
  WindowsRelease? release;
  Timer? _timer;
  bool _busy = false, _disposed = false;

  (String, String) _scope = ('', '');
  String _targetTag = '';
  int _selection = 0;

  void selectTarget(String profile, String account, String tag) {
    final scope = (profile, account);
    if (_disposed || (_scope == scope && _targetTag == tag)) return;
    _scope = scope;
    _targetTag = tag;
    _selection++;
    release = null;
    _show(UpdateStatus.checking);
    if (_timer != null) unawaited(check());
  }

  void start() {
    if (_disposed || _timer != null) return;
    unawaited(check());
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(check()),
    );
  }

  Map<String, Object?>? failureDetails;

  void _show(UpdateStatus value, [Map<String, Object?>? failure]) {
    if (_disposed) return;
    failureDetails = failure;
    status = value;
    notifyListeners();
  }

  Future<void> check() async {
    if (_disposed ||
        _busy ||
        status == UpdateStatus.completed ||
        status == UpdateStatus.restart) {
      return;
    }
    _busy = true;
    final selection = _selection;
    _show(UpdateStatus.checking);
    var operation = 'validateTarget';
    try {
      final target = _targetTag.isEmpty ? null : ReleaseVersion(_targetTag);
      if (target != null && _targetTag != 'v${target.text}') {
        throw const UpdateFailure(UpdateFailureReason.invalidVersion);
      }
      operation = 'lookupRelease';
      final latest = await source.lookup(target: target);
      if (_disposed || selection != _selection) return;
      operation = 'readInstalledVersion';
      if (latest.version.compareTo(current) > 0 &&
          await _alreadyInstalled(latest)) {
        if (selection != _selection) return;
        release = null;
        _show(UpdateStatus.completed);
        return;
      }
      if (selection != _selection) return;
      release = latest.version.compareTo(current) > 0 ? latest : null;
      _show(release == null ? UpdateStatus.current : UpdateStatus.available);
    } catch (error) {
      if (selection != _selection) return;
      release = null;
      _show(UpdateStatus.failed, updateFailureDetails(operation, error));
    } finally {
      _busy = false;
      if (!_disposed && selection != _selection) unawaited(check());
    }
  }

  Future<bool> _alreadyInstalled(WindowsRelease selected) async {
    final read = installedVersion;
    return read != null && (await read()).compareTo(selected.version) >= 0;
  }

  Future<void> update() async {
    if (_disposed ||
        _busy ||
        status != UpdateStatus.available ||
        release == null) {
      return;
    }
    _busy = true;
    final selection = _selection;
    final selected = release!;
    _show(UpdateStatus.installing);
    var operation = 'readInstalledVersion';
    try {
      if (await _alreadyInstalled(selected)) {
        if (selection != _selection) return;
        _show(UpdateStatus.completed);
        return;
      }
      if (_disposed || selection != _selection) return;
      operation = 'runInstaller';
      final code = await install(selected);
      if (selection != _selection) return;
      operation = 'readInstalledVersion';
      final result = switch (code) {
        0 => UpdateStatus.completed,
        3010 || 1641 => UpdateStatus.restart,
        _ =>
          await _alreadyInstalled(selected)
              ? UpdateStatus.completed
              : UpdateStatus.failed,
      };
      if (selection == _selection) {
        _show(
          result,
          result == UpdateStatus.failed
              ? updateFailureDetails(
                  'runInstaller',
                  UpdateFailure(UpdateFailureReason.processExit, code),
                )
              : null,
        );
      }
    } catch (error) {
      if (selection == _selection) {
        _show(UpdateStatus.failed, updateFailureDetails(operation, error));
      }
    } finally {
      _busy = false;
      if (!_disposed && selection != _selection) unawaited(check());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    source.close();
    // Never terminate a Windows Installer operation when the UI closes.
    super.dispose();
  }
}
