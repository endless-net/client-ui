import 'dart:io';

import 'correlation_journal.dart';
import 'file_correlation_store.dart';

Future<JournalCorrelationStore> openWindowsCorrelationStore(
  File file, {
  required int maxBytes,
  bool initializeCreatedEmpty = false,
}) async {
  if (!Platform.isWindows) throw UnsupportedError('Windows correlation store');
  return openFileCorrelationStore(
    file,
    maxBytes: maxBytes,
    initializeCreatedEmpty: initializeCreatedEmpty,
  );
}
