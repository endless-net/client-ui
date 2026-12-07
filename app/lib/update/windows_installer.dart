import 'dart:io';

import 'agent_windows.dart';
import 'controller.dart';

Future<UpdateController> openWindowsUpdates() async {
  if (!Platform.isWindows) throw UnsupportedError('Windows updates');
  final runtime = WindowsUpdateAgentRuntime(
    File(Platform.resolvedExecutable).parent.path,
  );
  final installed = await runtime.installedVersion();
  return UpdateController(() => runtime.readView(installed));
}
