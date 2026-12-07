import 'dart:async';

import 'package:flutter/foundation.dart';

import 'releases.dart';
import 'status.dart';
export 'status.dart' show UpdateStatus, UpdateView;

// Read-only projection. Installations and their retry budget belong to the
// independent owner agent and SYSTEM worker, never the Flutter window.
final class UpdateController extends ChangeNotifier {
  UpdateController(this.read);
  final Future<UpdateView> Function() read;
  UpdateStatus status = UpdateStatus.checking;
  String? version;
  Map<String, Object?>? failureDetails;
  Timer? _timer;
  bool _busy = false, _disposed = false;

  void start() {
    if (_disposed || _timer != null) return;
    unawaited(check());
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(check()),
    );
  }

  Future<void> check() async {
    if (_disposed || _busy) return;
    _busy = true;
    try {
      final value = await read();
      if (_disposed) return;
      // A periodic heartbeat does not flash a previously confirmed result.
      if (value.status != UpdateStatus.checking ||
          status == UpdateStatus.checking) {
        status = value.status;
        version = value.version;
        failureDetails = value.failure;
        notifyListeners();
      }
    } catch (error) {
      if (_disposed) return;
      status = UpdateStatus.failed;
      failureDetails = updateFailureDetails('readUpdateState', error);
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
