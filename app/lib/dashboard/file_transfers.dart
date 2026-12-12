import 'dart:async';
import 'dart:io';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:file_selector_windows/file_selector_windows.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../client/file_transfer_client.dart';
import 'android_documents.dart';
import 'device_name.dart';

String deliveryText(api.FileDeliveryState state) {
  return switch (state) {
    api.FileDeliveryState.FILE_DELIVERY_STATE_PENDING => 'Ожидает связи',
    api.FileDeliveryState.FILE_DELIVERY_STATE_AWAITING_ACCEPTANCE =>
      'Ожидает решения адресата',
    api.FileDeliveryState.FILE_DELIVERY_STATE_ACCEPTED =>
      'Принято к сохранению',
    api.FileDeliveryState.FILE_DELIVERY_STATE_TRANSFERRING => 'Передаётся',
    api.FileDeliveryState.FILE_DELIVERY_STATE_UNCONFIRMED =>
      'Доставка не подтверждена',
    api.FileDeliveryState.FILE_DELIVERY_STATE_DELIVERED => 'Доставлено',
    api.FileDeliveryState.FILE_DELIVERY_STATE_FAILED => 'Ошибка доставки',
    api.FileDeliveryState.FILE_DELIVERY_STATE_CANCELLED => 'Отменено',
    api.FileDeliveryState.FILE_DELIVERY_STATE_RESTRICTED => 'Доступ прекращён',
    _ => 'Состояние неизвестно',
  };
}

final class FileTransfers extends StatefulWidget {
  const FileTransfers({
    super.key,
    required this.client,
    required this.status,
    required this.timeout,
    required this.peers,
    this.selectDestination = chooseFileDestination,
  });
  final FileTransferClient client;
  final api.Status status;
  final Duration timeout;
  final List<api.Peer> peers;
  final Future<String?> Function() selectDestination;
  @override
  State<FileTransfers> createState() => _FileTransfersState();
}

Future<String?> chooseFileDestination() async =>
    (await FileSelectorWindows().getSaveLocation())?.path;

class _FileTransfersState extends State<FileTransfers> {
  final transfers = <String, api.FileDelivery>{};
  String next = '';
  String? problem;
  Timer? refresh;
  bool refreshing = false;
  int serial = 0;
  bool busy = false;
  api.ProfileRef get profile =>
      api.ProfileRef(profileId: widget.status.activeProfileId);

  @override
  void initState() {
    super.initState();
    _act(() => _load());
    if (Platform.isAndroid) {
      refresh = Timer.periodic(const Duration(seconds: 3), (_) async {
        if (busy ||
            next.isNotEmpty ||
            !mounted ||
            refreshing ||
            ModalRoute.of(context)?.isCurrent != true) {
          return;
        }
        refreshing = true;
        try {
          await _load(background: true);
        } catch (_) {
          if (mounted && !busy) {
            setState(() => problem = 'Не удалось обновить состояние передачи.');
          }
        } finally {
          refreshing = false;
        }
      });
    }
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  Future<void> _load({bool more = false, bool background = false}) async {
    final token = serial;
    final r = await widget.client.listFileTransfers(
      api.ListFileTransfersRequest(
        profile: profile,
        pageSize: 50,
        pageToken: more ? next : '',
      ),
      widget.timeout,
    );
    if (!mounted || token != serial || background && busy) return;
    if (!more) transfers.clear();
    for (final d in r.transfers) {
      transfers[d.operationId] = d;
    }
    next = r.nextPageToken;
    if (background) {
      setState(() {
        if (problem == 'Не удалось обновить состояние передачи.') {
          problem = null;
        }
      });
    }
  }

  Future<void> _act(Future<void> Function() fn) async {
    if (busy) return;
    serial++;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await fn();
    } on PlatformException catch (error) {
      if (mounted) {
        problem = error.code == 'document_io'
            ? 'Не удалось прочитать документ. Проверьте доступ и свободное место на телефоне.'
            : 'Не удалось выполнить операцию. Обновите список.';
      }
    } on FileSystemException {
      if (mounted) problem = 'Проверьте доступ к файлу и свободное место.';
    } catch (_) {
      if (mounted) problem = 'Служба не подтвердила операцию. Обновите список, чтобы проверить результат.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<api.MutationContext> _mutation() async {
    final s = await widget.client.status(widget.timeout);
    if (!mounted ||
        s.activeProfileId != profile.profileId ||
        s.nodeId != widget.status.nodeId ||
        s.metadata.instanceId != widget.status.metadata.instanceId ||
        s.metadata.revision.isZero) {
      throw StateError('changed profile');
    }
    return api.MutationContext(
      expectedInstanceId: s.metadata.instanceId,
      expectedRevision: s.metadata.revision,
    );
  }

  Future<void> _decision(api.FileDelivery offered, bool accept) async {
    final path = accept
        ? (Platform.isAndroid
              ? await androidDestination(offered.displayName)
              : await widget.selectDestination())
        : null;
    if (!mounted || (accept && (path == null || path.isEmpty))) return;
    final mutation = await _mutation();
    final id = newFileCommandId();
    await _record(
      offered.operationId,
      () => accept
          ? widget.client.acceptFile(
              api.AcceptFileTransferRequest(
                profile: profile,
                mutation: mutation,
                operationId: offered.operationId,
                commandId: id,
                localDestination: path,
              ),
              widget.timeout,
            )
          : widget.client.cancelFile(
              api.CancelFileTransferRequest(
                profile: profile,
                mutation: mutation,
                operationId: offered.operationId,
                commandId: id,
              ),
              widget.timeout,
            ),
      accepting: accept,
    );
  }

  Future<void> _send() async {
    final who = await showDialog<api.FileRecipient>(
      context: context,
      builder: (_) => _RecipientDialog(peers: widget.peers),
    );
    if (who == null || !mounted) return;
    final file = Platform.isAndroid
        ? await pickAndroidDocument()
        : (await FileSelectorWindows().openFile())?.path;
    if (file == null || !mounted) return;
    final mutation = await _mutation();
    final operation = newFileCommandId();
    await _record(
      operation,
      () => widget.client.sendFile(
        api.StartFileTransferRequest(
          profile: profile,
          mutation: mutation,
          operationId: operation,
          recipient: who,
          localSource: file,
        ),
        widget.timeout,
      ),
    );
  }

  Future<void> _record(
    String operation,
    Future<api.FileDelivery> Function() command, {
    bool accepting = false,
  }) async {
    api.FileDelivery result;
    try {
      result = await command();
    } catch (_) {
      if (!mounted) {
        return;
      }
      result = await widget.client.getFile(
        api.GetFileTransferRequest(profile: profile, operationId: operation),
        widget.timeout,
      );
      if (mounted &&
          result.state ==
              api.FileDeliveryState.FILE_DELIVERY_STATE_AWAITING_ACCEPTANCE) {
        problem = accepting
            ? 'Предложение ожидает решения. Для сохранения выберите свободное имя в доступной для записи папке.'
            : 'Служба по-прежнему показывает предложение в ожидании решения.';
      }
    }
    if (mounted) {
      transfers[result.operationId] = result;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Передача файлов'),
      actions: [
        IconButton(
          tooltip: 'Обновить',
          onPressed: busy ? null : () => _act(() => _load()),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: busy || widget.peers.isEmpty ? null : () => _act(_send),
            icon: const Icon(Icons.upload_file),
            label: const Text('Отправить файл'),
          ),
        ),
        if (busy) const LinearProgressIndicator(),
        if (problem != null) Text(problem!),
        if (!busy && problem == null && transfers.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Передач пока нет.'),
          ),
        for (final d in transfers.values)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d.displayName,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(
                    '${d.sender.userId} → ${d.recipient.userId} · ${d.sizeBytes} байт',
                  ),
                  Text(deliveryText(d.state)),
                  if (d.state ==
                          api.FileDeliveryState.FILE_DELIVERY_STATE_DELIVERED &&
                      d.receivedLocalPath.isNotEmpty)
                    Platform.isAndroid
                        ? ExportDocument(d.receivedLocalPath)
                        : SelectableText(d.receivedLocalPath),
                  if (d.state ==
                          api
                              .FileDeliveryState
                              .FILE_DELIVERY_STATE_AWAITING_ACCEPTANCE &&
                      d.recipient.nodeId == widget.status.nodeId)
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => _act(() => _decision(d, true)),
                          child: const Text('Принять и сохранить'),
                        ),
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => _act(() => _decision(d, false)),
                          child: const Text('Отклонить'),
                        ),
                      ],
                    )
                  else if ([
                    api.FileDeliveryState.FILE_DELIVERY_STATE_ACCEPTED,
                    api
                        .FileDeliveryState
                        .FILE_DELIVERY_STATE_AWAITING_ACCEPTANCE,
                    api.FileDeliveryState.FILE_DELIVERY_STATE_PENDING,
                    api.FileDeliveryState.FILE_DELIVERY_STATE_TRANSFERRING,
                  ].contains(d.state))
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => _act(() => _decision(d, false)),
                      child: const Text('Отменить передачу'),
                    ),
                ],
              ),
            ),
          ),
        if (next.isNotEmpty)
          TextButton(
            onPressed: busy ? null : () => _act(() => _load(more: true)),
            child: const Text('Показать ещё'),
          ),
      ],
    ),
  );
}

class _RecipientDialog extends StatefulWidget {
  const _RecipientDialog({required this.peers});
  final List<api.Peer> peers;
  @override
  State<_RecipientDialog> createState() => _RecipientDialogState();
}

class _RecipientDialogState extends State<_RecipientDialog> {
  late String? node = widget.peers.length == 1 ? widget.peers.first.id : null;
  String user = '';
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Получатель файла'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DropdownButton<String>(
          hint: const Text('Устройство'),
          value: node,
          isExpanded: true,
          items: [
            for (final p in widget.peers)
              DropdownMenuItem(value: p.id, child: Text(deviceName(p))),
          ],
          onChanged: (v) => setState(() => node = v),
        ),
        TextField(
          decoration: const InputDecoration(labelText: 'ID участника'),
          onChanged: (v) => setState(() => user = v.trim()),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        onPressed: node == null || user.isEmpty
            ? null
            : () => Navigator.pop(
                context,
                api.FileRecipient(userId: user, nodeId: node),
              ),
        child: const Text('Выбрать файл'),
      ),
    ],
  );
}
