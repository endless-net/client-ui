import 'dart:io';

import 'package:flutter/material.dart';

import 'android_main.dart';

import 'app/app.dart';
import 'app/windows_runtime_platform.dart';

import 'update/windows_installer.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    runApp(const MaterialApp(home: AndroidClient()));
    return;
  }
  final platform = WindowsUiRuntimePlatform(arguments);
  runApp(
    MainApp(
      platform: platform,
      openUpdates: Platform.isWindows ? openWindowsUpdates : null,
      openRecoveryLog: Platform.isWindows ? platform.openRecoveryLog : null,
    ),
  );
}
