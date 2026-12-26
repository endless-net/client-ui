import 'dart:io';

import 'package:protoc_plugin/protoc.dart';

void main() {
  if (!Platform.version.startsWith('3.13.5 ')) {
    stderr.writeln('UI Extension API requires Dart 3.13.5 for generation.');
    exitCode = 78;
    return;
  }
  CodeGenerator(stdin, stdout).generate();
}
