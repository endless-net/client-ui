import 'dart:io';

import 'package:endlessnet_ui/endlessnet_ui.dart';
import 'package:flutter/material.dart';

import 'android_main.dart';

import 'app/app.dart';
import 'app/macos_runtime_platform.dart';
import 'app/windows_runtime_platform.dart';

import 'update/windows_installer.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  if (Platform.isAndroid) {
    runApp(
      MaterialApp(
        title: 'EndlessNet',
        debugShowCheckedModeBanner: false,
        theme: BrandTheme.light(),
        darkTheme: BrandTheme.dark(),
        home: const AndroidClient(),
      ),
    );
    return;
  }
  final platform = WindowsUiRuntimePlatform(arguments);
  runApp(
    MainApp(
      platform: Platform.isMacOS ? MacOSRuntimePlatform() : platform,
      openUpdates: Platform.isWindows ? openWindowsUpdates : null,
      openRecoveryLog: Platform.isWindows ? platform.openRecoveryLog : null,
    ),
  );
}
