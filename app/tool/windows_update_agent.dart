import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:endlessnet_client_ui/update/agent.dart';
import 'package:endlessnet_client_ui/update/agent_windows.dart';
import 'package:endlessnet_client_ui/update/releases.dart';

Future<void> main(List<String> arguments) async {
  if (!Platform.isWindows || arguments.isNotEmpty) {
    exitCode = 2;
    return;
  }
  final runtime = WindowsUpdateAgentRuntime(
    File(Platform.resolvedExecutable).parent.path,
  );
  final agent = UpdateAgent(
    source: GitHubReleases(),
    readSelection: runtime.readSelection,
    installedVersion: runtime.installedVersion,
    requestInstall: runtime.requestInstall,
    observe: runtime.writeObservation,
    recoverPending: runtime.recoverPending,
  );
  // The trusted native supervisor supplies an anonymous stdin pipe. This is a
  // request to exit ourselves, never to cancel the independently running MSI.
  stdin
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen(
        (line) {
          if (line == 'stop') {
            agent.close();
            exit(0);
          }
        },
        onDone: () {
          agent.close();
          exit(0);
        },
        onError: (Object _) {
          agent.close();
          exit(1);
        },
      );
  unawaited(agent.check());
  Timer.periodic(const Duration(minutes: 1), (_) => unawaited(agent.check()));
}
