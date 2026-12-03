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

enum UpdatePreferenceFailure { read, write }

final class UpdateController extends ChangeNotifier {
  UpdateController(
    this.current,
    this.source,
    this.install, {
    this.installedVersion,
    this.hiddenDuration,
    this.readUpdateWhileActive,
    this.writeUpdateWhileActive,
  });
  static const automaticUpdateDelay = Duration(minutes: 5);
  final Future<Duration> Function()? hiddenDuration;
  final Future<bool> Function()? readUpdateWhileActive;
  final Future<void> Function(bool)? writeUpdateWhileActive;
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
  bool Function()? _targetIsCurrent;
  String? _lastRequestedVersion;

  bool _updateWhileActive = false;
  bool get updateWhileActive => _updateWhileActive;
  bool _savingPreference = false;
  int _preferenceRevision = 0;
  UpdatePreferenceFailure? preferenceFailure;

  bool get canChangeActivityPreference =>
      writeUpdateWhileActive != null && !_savingPreference;

  Future<void> loadActivityPreference() async {
    final read = readUpdateWhileActive;
    if (read == null || _savingPreference) return;
    final revision = _preferenceRevision;
    try {
      final enabled = await read();
      if (_disposed || revision != _preferenceRevision) return;
      _updateWhileActive = enabled;
      if (preferenceFailure == UpdatePreferenceFailure.read) {
        preferenceFailure = null;
      }
    } catch (_) {
      if (_disposed || revision != _preferenceRevision) return;
      _updateWhileActive = false;
      preferenceFailure = UpdatePreferenceFailure.read;
    }
  }

  Future<void> setUpdateWhileActive(bool enabled) async {
    final write = writeUpdateWhileActive;
    if (_disposed ||
        write == null ||
        _savingPreference ||
        enabled == _updateWhileActive) {
      return;
    }
    _preferenceRevision++;
    _savingPreference = true;
    preferenceFailure = null;
    notifyListeners();
    try {
      await write(enabled);
      _updateWhileActive = enabled;
    } catch (_) {
      preferenceFailure = UpdatePreferenceFailure.write;
    } finally {
      _savingPreference = false;
      if (!_disposed) notifyListeners();
    }
  }

  void selectTarget(String profile, String account, String tag) {
    final scope = (profile, account);
    if (_disposed || (_scope == scope && _targetTag == tag)) return;
    _scope = scope;
    _targetTag = tag;
    _selection++;
    _lastRequestedVersion = null;
    release = null;
    _show(UpdateStatus.checking);
    if (_timer != null) unawaited(check());
  }

  void start({bool Function()? targetIsCurrent}) {
    if (_disposed || _timer != null) return;
    _targetIsCurrent = targetIsCurrent;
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
      if (_disposed || selection != _selection) return;
      release = latest.version.compareTo(current) > 0 ? latest : null;
      if (release == null) {
        _show(UpdateStatus.current);
        return;
      }
      if (_lastRequestedVersion != latest.version.text &&
          _targetIsCurrent?.call() == true &&
          !_savingPreference) {
        final revision = _preferenceRevision;
        await loadActivityPreference();
        if (_disposed || selection != _selection) return;
        operation = 'readWindowState';
        final ready =
            _updateWhileActive ||
            (await hiddenDuration?.call() ?? Duration.zero) >=
                automaticUpdateDelay;
        if (_disposed || selection != _selection) return;
        if (ready &&
            revision == _preferenceRevision &&
            !_savingPreference &&
            _targetIsCurrent?.call() == true) {
          _show(UpdateStatus.installing);
          await _installRelease(latest, selection);
          return;
        }
      }
      _show(UpdateStatus.available);
    } catch (error) {
      if (selection != _selection) return;
      if (operation == 'readWindowState') {
        _show(UpdateStatus.available, updateFailureDetails(operation, error));
        return;
      }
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
    try {
      if (await _alreadyInstalled(selected)) {
        if (selection != _selection) return;
        _show(UpdateStatus.completed);
        return;
      }
      if (_disposed || selection != _selection) return;
      await _installRelease(selected, selection);
    } catch (error) {
      if (selection == _selection) {
        _show(
          UpdateStatus.failed,
          updateFailureDetails('readInstalledVersion', error),
        );
      }
    } finally {
      _busy = false;
      if (!_disposed && selection != _selection) unawaited(check());
    }
  }

  Future<void> _installRelease(WindowsRelease selected, int selection) async {
    _lastRequestedVersion = selected.version.text;
    var operation = 'runInstaller';
    try {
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
