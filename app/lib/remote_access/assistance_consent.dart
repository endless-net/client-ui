import 'dart:async';

import 'package:flutter/material.dart';

/// One instance per invitation. onStop must close this exact channel idempotently.
/// Only an acknowledgement from the service may transition to active.
class AssistanceConsent extends StatefulWidget {
  const AssistanceConsent({
    super.key,
    required this.session,
    required this.operatorName,
    required this.device,
    required this.control,
    required this.until,
    required this.active,
    required this.onAccept,
    required this.onStop,
  });

  final String session;
  final String operatorName;
  final String device;
  final bool control;
  final DateTime until;
  final bool active;
  final VoidCallback onAccept;
  final VoidCallback onStop;

  @override
  State<AssistanceConsent> createState() => _AssistanceConsentState();
}

class _AssistanceConsentState extends State<AssistanceConsent> {
  Timer? _timer;
  bool _answered = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  void _begin() {
    _answered = false;
    _closed = false;
    if (widget.active ||
        widget.session.isEmpty ||
        widget.device.trim().isEmpty ||
        widget.operatorName.trim().isEmpty ||
        !DateTime.now().isBefore(widget.until)) {
      _withdraw(widget.onStop);
      return;
    }
    _timer = Timer(widget.until.difference(DateTime.now()), _stop);
  }

  // Parent rebuilds and disposal must never carry consent into another
  // invitation. Defer the callback to avoid mutating the parent during build.
  void _withdraw(VoidCallback stop) {
    if (_closed) return;
    _timer?.cancel();
    _closed = true;
    scheduleMicrotask(stop);
  }

  @override
  void didUpdateWidget(AssistanceConsent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.session != oldWidget.session) {
      _withdraw(oldWidget.onStop);
      _begin();
      return;
    }
    if (widget.device != oldWidget.device ||
        widget.operatorName != oldWidget.operatorName ||
        widget.control != oldWidget.control ||
        widget.until != oldWidget.until ||
        (widget.active && !_answered) ||
        (oldWidget.active && !widget.active)) {
      _withdraw(oldWidget.onStop);
    }
  }

  @override
  void dispose() {
    _withdraw(widget.onStop);
    super.dispose();
  }

  void _stop() {
    if (_closed) return;
    _timer?.cancel();
    setState(() => _closed = true);
    widget.onStop();
  }

  void _accept() {
    if (_answered || _closed || widget.active) return;
    if (!DateTime.now().isBefore(widget.until)) {
      _stop();
      return;
    }
    setState(() => _answered = true);
    widget.onAccept();
  }

  @override
  Widget build(BuildContext context) {
    if (_closed) return const SizedBox.shrink();
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(widget.until.toLocal()),
      alwaysUse24HourFormat: true,
    );
    final mode = widget.control ? 'Просмотр и управление' : 'Только просмотр';
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.active
                  ? 'Ваш экран виден другому пользователю'
                  : 'Запрос удалённой помощи',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text('${widget.operatorName} · ${widget.device}'),
            Text('$mode до $time'),
            if (!widget.active)
              Text(
                widget.control
                    ? 'Пользователь сможет видеть экран, двигать указатель и нажимать клавиши.'
                    : 'Пользователь сможет видеть экран без доступа к мыши и клавиатуре.',
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  autofocus: true,
                  onPressed: _stop,
                  child: Text(
                    widget.active || _answered ? 'Остановить' : 'Отклонить',
                  ),
                ),
                if (!widget.active && !_answered)
                  OutlinedButton(
                    onPressed: _accept,
                    child: Text(
                      widget.control
                          ? 'Разрешить управление'
                          : 'Разрешить просмотр',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
