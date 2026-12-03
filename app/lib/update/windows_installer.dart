import 'dart:io';

import 'package:flutter/services.dart';

import 'controller.dart';
import 'releases.dart';

Future<UpdateController> openWindowsUpdates() async {
  if (!Platform.isWindows) throw UnsupportedError('Windows updates');
  final script =
      '${File(Platform.resolvedExecutable).parent.path}\\install-update.ps1';
  final powershell =
      '${Platform.environment['SystemRoot']}\\System32\\WindowsPowerShell\\v1.0\\powershell.exe';
  const prefix = ['-NoLogo', '-NoProfile', '-NonInteractive', '-File'];
  Future<ReleaseVersion> installedVersion() async {
    final info = await Process.run(powershell, [
      ...prefix,
      script,
      '-Mode',
      'Info',
    ]).timeout(const Duration(seconds: 30));
    if (info.exitCode != 0) {
      throw UpdateFailure(UpdateFailureReason.processExit, info.exitCode);
    }
    return ReleaseVersion((info.stdout as String).trim());
  }

  final version = await installedVersion();
  const channel = MethodChannel('endlessnet/window_updates');
  final updates = UpdateController(
    version,
    GitHubReleases(),
    (release) async {
      final result = await Process.run(powershell, [
        ...prefix,
        script,
        '-Mode',
        'Request',
        '-Version',
        release.version.text,
      ]);
      return result.exitCode;
    },
    installedVersion: installedVersion,
    hiddenDuration: () async {
      final ms = await channel.invokeMethod<int>('hiddenMilliseconds');
      return Duration(milliseconds: ms ?? 0);
    },
    readUpdateWhileActive: () async =>
        await channel.invokeMethod<bool>('readUpdateWhileActive') ?? false,
    writeUpdateWhileActive: (enabled) =>
        channel.invokeMethod<void>('writeUpdateWhileActive', enabled),
  );
  await updates.loadActivityPreference();
  return updates;
}
