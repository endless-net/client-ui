import 'dart:convert';

import 'package:flutter/material.dart';

import 'report_queue.dart';
import 'report_queue_delivery.dart';
import 'report_submission.dart';

class DiagnosticReportScreen extends StatefulWidget {
  const DiagnosticReportScreen({
    super.key,
    required this.prepare,
    required this.save,
    this.createSubmission,
    this.submit,
    this.queue,
  });

  final Future<String> Function() prepare;
  final Future<bool> Function(String) save;
  final ReviewedReport? Function(String)? createSubmission;
  final Future<ReportDelivery> Function(ReviewedReport)? submit;
  final Future<ReportQueueDelivery?>? queue;

  @override
  State<DiagnosticReportScreen> createState() => _DiagnosticReportScreenState();
}

class _DiagnosticReportScreenState extends State<DiagnosticReportScreen> {
  final _description = TextEditingController();
  late Future<String> _report;
  String? _preview;
  String? _message;
  bool _saving = false;
  bool _sending = false;
  bool _submitted = false;
  ReviewedReport? _submission;
  bool get _busy => _saving || _sending;

  @override
  void initState() {
    super.initState();
    _report = widget.prepare();
  }

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final preview = _preview;
    if (preview == null || _busy) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    String? message;
    try {
      if (await widget.save(preview)) message = 'Отчёт сохранён.';
    } on Exception {
      message = 'Не удалось сохранить отчёт.';
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _message = message;
        });
      }
    }
  }

  Future<void> _send() async {
    final snapshot = _submission;
    final submit = widget.submit;
    if (snapshot == null || submit == null || _busy || _submitted) return;
    setState(() {
      _sending = true;
      _message = null;
    });
    final ReportDelivery delivery;
    try {
      delivery = await submit(snapshot);
    } on Exception {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _message = 'Не удалось подтвердить отправку. Можно повторить.';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _submitted = delivery.outcome == ReportAttemptOutcome.accepted;
      _message = switch (delivery.outcome) {
        ReportAttemptOutcome.accepted =>
          'Отчёт принят. Номер: ${delivery.number}',
        ReportAttemptOutcome.retryable =>
          'Приёмник временно недоступен. Можно повторить.',
        ReportAttemptOutcome.unknown =>
          'Не удалось подтвердить отправку. Можно повторить.',
        ReportAttemptOutcome.rejected =>
          'Приёмник отклонил отчёт. Его можно сохранить в файл.',
      };
      if (delivery.outcome == ReportAttemptOutcome.rejected) _submitted = true;
    });
  }

  Future<void> _enqueue(ReportQueueDelivery queue) async {
    final snapshot = _submission;
    if (snapshot == null || _busy || _submitted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Разрешить отложенную отправку?'),
        content: const Text(
          'Приложение сохранит просмотренный отчёт на этом устройстве и '
          'будет пытаться отправить его в течение 24 часов, в том числе '
          'после перезапуска. До начала передачи отправку можно отменить.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Назад'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Разрешить отправку'),
          ),
        ],
      ),
    );
    if (!mounted ||
        confirmed != true ||
        _busy ||
        _submitted ||
        !identical(snapshot, _submission)) {
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    var enqueued = false;
    try {
      await queue.enqueue(snapshot.bytes, snapshot.key);
      enqueued = true;
    } catch (_) {
      // The queue may already contain the maximum number of reports.
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
          _submitted = enqueued;
          _message = enqueued
              ? 'Отчёт добавлен в очередь.'
              : 'Не удалось добавить отчёт в очередь.';
        });
      }
    }
  }

  Widget _queuePanel() {
    final queue = widget.queue;
    if (queue == null) return const SizedBox.shrink();
    return FutureBuilder<ReportQueueDelivery?>(
      future: queue,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SizedBox.shrink();
        }
        final delivery = snapshot.data;
        if (delivery == null) return const Text('Очередь отчётов недоступна.');
        return ValueListenableBuilder<bool>(
          valueListenable: delivery.unavailable,
          builder: (context, unavailable, _) {
            if (unavailable) return const Text('Очередь отчётов недоступна.');
            return ValueListenableBuilder<List<QueuedReportStatus>>(
              valueListenable: delivery.status,
              builder: (context, reports, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton(
                    onPressed: _busy || _submission == null || _submitted
                        ? null
                        : () => _enqueue(delivery),
                    child: const Text('Отправить позже'),
                  ),
                  if (reports.isNotEmpty) const Text('Отложенные отчёты'),
                  for (final report in reports.reversed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(switch (report.outcome) {
                        ReportAttemptOutcome.accepted =>
                          report.number == null
                              ? 'Отчёт принят'
                              : 'Отчёт принят. Номер ${report.number}',
                        ReportAttemptOutcome.rejected =>
                          'Приёмник отклонил отчёт',
                        ReportAttemptOutcome.unknown ||
                        ReportAttemptOutcome.retryable =>
                          'Подтверждение не получено',
                        null =>
                          report.sending ? 'Отправляется…' : 'Ожидает отправки',
                      }),
                      subtitle: report.outcome != null
                          ? null
                          : Text(
                              MaterialLocalizations.of(
                                context,
                              ).formatCompactDate(report.expiresAt.toLocal()),
                            ),
                      trailing: report.outcome != null
                          ? null
                          : TextButton(
                              onPressed: report.sending
                                  ? null
                                  : () => _cancelQueued(delivery, report.id),
                              child: const Text('Отменить'),
                            ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _cancelQueued(ReportQueueDelivery queue, String id) async {
    String message;
    try {
      message = await queue.cancel(id)
          ? 'Отправка из очереди отменена.'
          : 'Отчёт уже отправляется или срок отправки истёк.';
    } catch (_) {
      message = 'Не удалось отменить отправку.';
    }
    if (mounted) setState(() => _message = message);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Сообщить о проблеме')),
    body: FutureBuilder<String>(
      future: _report,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: FilledButton(
              onPressed: () => setState(() => _report = widget.prepare()),
              child: const Text('Повторить подготовку отчёта'),
            ),
          );
        }
        final report = snapshot.data;
        if (report == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final description = _description.text;
        final tooLong = utf8.encode(description).length > 2048;
        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              TextField(
                controller: _description,
                enabled: !_busy,
                maxLines: 3,
                maxLength: 2048,
                decoration: InputDecoration(
                  labelText: 'Что произошло? (необязательно)',
                  helperText: 'Не добавляйте пароли или ключи.',
                  errorText: tooLong ? 'Сократите описание.' : null,
                ),
                onChanged: (_) => setState(() {
                  _preview = null;
                  _submission = null;
                  _submitted = false;
                  _message = null;
                }),
              ),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _busy || tooLong || _preview != null
                        ? null
                        : () => setState(() {
                            _message = null;
                            _submission = widget.createSubmission?.call(
                              description,
                            );
                            _preview =
                                _submission?.preview ??
                                [
                                  report,
                                  if (description.trim().isNotEmpty)
                                    '\nОписание пользователя:\n$description',
                                ].join('\n');
                          }),
                    child: const Text('Просмотреть отчёт'),
                  ),
                  FilledButton(
                    onPressed: _busy || _preview == null ? null : _save,
                    child: const Text('Сохранить в файл'),
                  ),
                  if (widget.submit != null)
                    FilledButton(
                      onPressed: _busy || _submission == null || _submitted
                          ? null
                          : _send,
                      child: Text(
                        _sending ? 'Отправляется…' : 'Отправить отчёт',
                      ),
                    ),
                ],
              ),
              if (_message case final message?) Text(message),
              _queuePanel(),
              if (_preview case final preview?) ...[
                const Divider(),
                SelectableText(preview),
              ],
            ],
          ),
        );
      },
    ),
  );
}
