import 'device_name.dart';

import 'dart:io';

import 'android_documents.dart';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:file_selector_windows/file_selector_windows.dart';
import 'package:flutter/material.dart';
import 'package:grpc/grpc.dart' as grpc;
import 'package:protobuf/well_known_types/google/protobuf/timestamp.pb.dart';

import '../client/call_failure.dart';
import '../client/file_transfer_client.dart';
import 'file_transfers.dart' show chooseFileDestination;

const _read = api.FolderAccessMode.FOLDER_ACCESS_MODE_READ;
const _write = api.FolderAccessMode.FOLDER_ACCESS_MODE_READ_WRITE;
Future<String?> chooseFolderSource() async => Platform.isAndroid
    ? await pickAndroidDocument()
    : (await FileSelectorWindows().openFile())?.path;

Future<String?> chooseSharedFolder() =>
    FileSelectorWindows().getDirectoryPath();

class SharedFolders extends StatefulWidget {
  const SharedFolders({
    super.key,
    required this.client,
    required this.status,
    required this.timeout,
    required this.peers,
    this.chooseFolder = chooseSharedFolder,
    this.chooseSource = chooseFolderSource,
    this.chooseDestination = chooseFileDestination,
  });
  final SharedFolderClient client;
  final api.Status status;
  final Duration timeout;
  final List<api.Peer> peers;
  final Future<String?> Function() chooseFolder;
  final Future<String?> Function() chooseSource;
  final Future<String?> Function() chooseDestination;
  @override
  State<SharedFolders> createState() => _SharedFoldersState();
}

class _SharedFoldersState extends State<SharedFolders> {
  bool owned = true, busy = false;
  String next = '', problem = '';
  final grants = <String, api.SharedFolderGrant>{};
  api.ProfileRef get profile =>
      api.ProfileRef(profileId: widget.status.activeProfileId);

  @override
  void initState() {
    super.initState();
    _act(() => _load());
  }

  Future<void> _act(Future<void> Function() work) async {
    if (busy) {
      return;
    }
    setState(() {
      busy = true;
      problem = '';
    });
    try {
      await work();
    } catch (_) {
      if (mounted) {
        problem = 'Служба не подтвердила команду. Обновите список, чтобы увидеть текущее состояние.';
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> _load({bool more = false}) async {
    final page = await widget.client.listFolders(
      api.ListSharedFolderGrantsRequest(
        profile: profile,
        view: owned
            ? api.SharedFolderView.SHARED_FOLDER_VIEW_OWNED
            : api.SharedFolderView.SHARED_FOLDER_VIEW_RECEIVED,
        pageSize: 50,
        pageToken: more ? next : '',
      ),
      widget.timeout,
    );
    if (!mounted) {
      return;
    }
    if (!more) {
      grants.clear();
    }
    for (final g in page.grants) {
      grants[g.grantId] = g;
    }
    next = page.nextPageToken;
  }

  Future<api.MutationContext> _mutation() async {
    final s = await widget.client.status(widget.timeout);
    if (s.activeProfileId != profile.profileId ||
        s.metadata.instanceId != widget.status.metadata.instanceId ||
        s.metadata.revision.isZero) {
      throw StateError('changed profile');
    }
    return api.MutationContext(
      expectedInstanceId: s.metadata.instanceId,
      expectedRevision: s.metadata.revision,
    );
  }

  Future<void> _share({
    api.SharedFolderGrant? existing,
    bool add = false,
  }) async {
    if (!mounted) return;
    String? path;
    if (existing == null) {
      final selection = Platform.isAndroid
          ? chooseAndroidFolder(context)
          : widget.chooseFolder();
      path = await selection;
    }
    if (!mounted || (existing == null && (path == null || path.isEmpty))) {
      return;
    }
    final edit = existing != null && !add;
    final answer = await showDialog<api.SetSharedFolderGrantRequest>(
      context: context,
      builder: (_) => _FolderGrantDialog(
        peers: widget.peers,
        existing: edit ? existing : null,
      ),
    );
    if (answer == null || !mounted) {
      return;
    }
    answer.profile = profile;
    answer.mutation = await _mutation();
    answer.commandId = newFileCommandId();
    answer.folderId = existing?.folderId ?? newFileCommandId();
    answer.grantId = edit ? existing.grantId : newFileCommandId();
    if (edit) {
      answer.expectedRevision = existing.revision;
    }
    if (path != null) {
      answer.localFolder = path;
    }
    final g = await widget.client.setFolder(answer, widget.timeout);
    if (mounted) {
      grants[g.grantId] = g;
    }
  }

  Future<void> _revoke(api.SharedFolderGrant g) async {
    final request = api.RevokeSharedFolderGrantRequest(
      profile: profile,
      mutation: await _mutation(),
      commandId: newFileCommandId(),
      grantId: g.grantId,
      expectedRevision: g.revision,
    );
    final result = await widget.client.revokeFolder(request, widget.timeout);
    if (mounted) {
      grants[result.grantId] = result;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Общие папки'),
      actions: [
        IconButton(
          tooltip: 'Обновить',
          icon: const Icon(Icons.refresh),
          onPressed: busy ? null : () => _act(() => _load()),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Мои папки')),
            ButtonSegment(value: false, label: Text('Доступные мне')),
          ],
          selected: {owned},
          onSelectionChanged: busy
              ? null
              : (v) => _act(() async {
                  setState(() {
                    owned = v.single;
                    grants.clear();
                    next = '';
                  });
                  await _load();
                }),
        ),
        if (owned)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.create_new_folder_outlined),
              label: const Text('Открыть папку'),
              onPressed: busy ? null : () => _act(() => _share()),
            ),
          ),
        if (problem.isNotEmpty) Text(problem),
        if (!busy && problem.isEmpty && grants.isEmpty)
          const Text('Назначений пока нет'),
        for (final g in grants.values) _row(g),
        if (next.isNotEmpty)
          TextButton(
            onPressed: busy ? null : () => _act(() => _load(more: true)),
            child: const Text('Показать ещё'),
          ),
      ],
    ),
  );

  Widget _row(api.SharedFolderGrant g) {
    final expired =
        g.hasExpiresAt() && !g.expiresAt.toDateTime().isAfter(DateTime.now());
    final pending = g.appliedRevision != g.revision;
    final mode = g.mode == _write ? 'Чтение и запись' : 'Только чтение';
    final status = expired
        ? 'Срок истёк'
        : g.hasRevokedAt()
        ? (pending ? 'Отзыв ожидает подтверждения' : 'Доступ отозван')
        : (pending ? 'Изменение ожидает подтверждения' : mode);
    final person = owned ? g.recipient : g.owner;
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: Text(g.displayName.isEmpty ? g.folderId : g.displayName),
            trailing: owned || expired || g.hasRevokedAt()
                ? null
                : IconButton(
                    tooltip: 'Посмотреть содержимое',
                    icon: const Icon(Icons.folder_open),
                    onPressed: () => showDialog<void>(
                      context: context,
                      builder: (_) => _FolderBrowser(
                        chooseDestination: widget.chooseDestination,
                        chooseSource: widget.chooseSource,
                        mutation: _mutation,
                        client: widget.client,
                        profile: profile,
                        grant: g,
                        timeout: widget.timeout,
                      ),
                    ),
                  ),
            subtitle: Text(
              [
                person.userId,
                if (person.nodeId.isNotEmpty) person.nodeId,
                if (pending && !g.hasRevokedAt()) mode,
                status,
                if (g.hasExpiresAt())
                  'До ${g.expiresAt.toDateTime().toLocal()}',
              ].join(' · '),
            ),
          ),
          if (owned && !expired && !g.hasRevokedAt())
            Wrap(
              children: [
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _act(() => _share(existing: g)),
                  child: const Text('Изменить права'),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => _act(() => _share(existing: g, add: true)),
                  child: const Text('Добавить получателя'),
                ),
                TextButton(
                  onPressed: busy ? null : () => _act(() => _revoke(g)),
                  child: const Text('Отозвать доступ'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _FolderBrowser extends StatefulWidget {
  const _FolderBrowser({
    required this.chooseSource,
    required this.chooseDestination,
    required this.mutation,
    required this.client,
    required this.profile,
    required this.grant,
    required this.timeout,
  });
  final Future<String?> Function() chooseDestination;
  final Future<String?> Function() chooseSource;
  final Future<api.MutationContext> Function() mutation;
  final SharedFolderClient client;
  final api.ProfileRef profile;
  final api.SharedFolderGrant grant;
  final Duration timeout;
  @override
  State<_FolderBrowser> createState() => _FolderBrowserState();
}

enum _FileAction { save, create, replace, rename, delete }

class _FolderBrowserState extends State<_FolderBrowser> {
  _FileAction action = _FileAction.save;
  List<String> directory = [];
  List<api.SharedFolderEntry> entries = [];
  final cursors = <String>{};
  String next = '';
  bool loading = true;
  String? browseError;

  String operationId = '', outcome = '';
  bool pending = false, choosing = false;

  Future<void> _showResult(api.SharedFileResult result) async {
    if (!mounted) {
      return;
    }
    if (result.operationId != operationId) {
      throw StateError('Получен результат другой операции');
    }
    setState(() {
      pending = !result.outcomeConfirmed;
      if (!pending && !result.completed) downloaded = null;
      outcome = pending
          ? 'Результат пока не подтверждён'
          : result.completed
          ? switch (action) {
              _FileAction.save => 'Копия сохранена',
              _FileAction.create => 'Файл добавлен',
              _FileAction.replace => 'Содержимое заменено',
              _FileAction.rename => 'Файл переименован',
              _FileAction.delete => 'Файл удалён',
            }
          : switch (action) {
              _FileAction.save => 'Не удалось сохранить копию',
              _FileAction.create => 'Не удалось добавить файл',
              _FileAction.replace => 'Не удалось заменить содержимое',
              _FileAction.rename => 'Не удалось переименовать файл',
              _FileAction.delete => 'Не удалось удалить файл',
            };
    });
    if (result.completed &&
        result.outcomeConfirmed &&
        action != _FileAction.save) {
      await _load(directory);
    }
  }

  Future<String?> _changeName(String name, bool rename) {
    String entered = '';
    return showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(rename ? 'Переименовать файл' : 'Удалить файл?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(name),
            if (rename)
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Новое имя или путь от текущей папки',
                ),
                onChanged: (v) => entered = v,
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, rename ? entered : name),
            child: Text(rename ? 'Переименовать' : 'Удалить'),
          ),
        ],
      ),
    );
  }

  Future<void> _queryResult() async {
    try {
      final r = await widget.client.sharedFileResult(
        api.GetSharedFileResultRequest(
          profile: widget.profile,
          operationId: operationId,
        ),
        widget.timeout,
      );
      await _showResult(r);
    } catch (_) {
      if (mounted) {
        setState(() {
          pending = true;
          outcome = 'Результат пока не подтверждён';
        });
      }
    }
  }

  String? downloaded;
  Future<void> _operate(String name, _FileAction selected) async {
    if (loading || pending || choosing) {
      return;
    }
    choosing = true;
    try {
      final file = switch (selected) {
        _FileAction.save =>
          Platform.isAndroid
              ? await androidDestination(name)
              : await widget.chooseDestination(),
        _FileAction.create ||
        _FileAction.replace => await widget.chooseSource(),
        _FileAction.rename || _FileAction.delete => await _changeName(
          name,
          selected == _FileAction.rename,
        ),
      };
      if (file == null || !mounted) {
        return;
      }
      if (selected == _FileAction.create) {
        name = file.replaceAll('\\', '/').split('/').last;
      }
      final parts = file.split('/');
      if (selected == _FileAction.rename &&
          (file == name ||
              parts.any(
                (p) =>
                    p.isEmpty ||
                    p == '.' ||
                    p == '..' ||
                    p.contains('\\') ||
                    p.contains(':'),
              ))) {
        setState(() => outcome = 'Укажите новое имя внутри общей папки');
        return;
      }
      setState(() => loading = true);
      final mutation = await widget.mutation();
      if (!mounted) {
        return;
      }
      final id = newFileCommandId();
      setState(() {
        operationId = id;
        pending = true;
        action = selected;
        downloaded = selected == _FileAction.save ? file : null;
        outcome = 'Ожидание результата…';
      });
      try {
        final result = await widget.client.operateOnFile(
          api.StartSharedFileOperationRequest(
            profile: widget.profile,
            mutation: mutation,
            operationId: id,
            grantId: widget.grant.grantId,
            grantRevision: widget.grant.revision,
            path: api.SharedFolderPath(components: [...directory, name]),
            read: selected == _FileAction.save
                ? api.ReadSharedFile(localDestination: file)
                : null,
            write:
                selected == _FileAction.create ||
                    selected == _FileAction.replace
                ? api.WriteSharedFile(
                    localSource: file,
                    replace: selected == _FileAction.replace,
                  )
                : null,
            rename: selected == _FileAction.rename
                ? api.RenameSharedFile(
                    destination: api.SharedFolderPath(
                      components: [...directory, ...parts],
                    ),
                  )
                : null,
            delete: selected == _FileAction.delete
                ? api.DeleteSharedFile()
                : null,
          ),
          widget.timeout,
        );
        await _showResult(result);
      } catch (_) {
        if (mounted) {
          await _queryResult();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          outcome = 'Не удалось начать операцию';
        });
      }
    } finally {
      choosing = false;
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _load([]);
  }

  Future<void> _load(List<String> path, {bool more = false}) async {
    setState(() {
      directory = path;
      loading = true;
      browseError = null;
      if (!more) {
        entries = [];
        next = '';
        cursors.clear();
      }
    });
    try {
      final response = await widget.client.browseFolder(
        api.ListSharedFolderEntriesRequest(
          profile: widget.profile,
          grantId: widget.grant.grantId,
          grantRevision: widget.grant.revision,
          directory: api.SharedFolderPath(components: path),
          pageSize: 50,
          pageToken: next,
        ),
        widget.timeout,
      );
      if (!mounted) {
        return;
      }
      if (response.entries.length > 50 ||
          response.nextPageToken.isNotEmpty &&
              !cursors.add(response.nextPageToken)) {
        throw StateError('Некорректная страница каталога');
      }
      setState(() {
        entries = [...entries, ...response.entries];
        next = response.nextPageToken;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          entries = [];
          next = '';
          browseError = switch (error) {
            ClientCallFailure(
              transportCode: grpc.StatusCode.unavailable ||
                  grpc.StatusCode.deadlineExceeded,
            ) =>
              'Временно недоступна. Попробуйте открыть папку позже.',
            ClientCallFailure(
              transportCode: grpc.StatusCode.permissionDenied,
            ) =>
              'Доступ к папке запрещён.',
            _ => 'Папка недоступна. Проверьте соединение и право доступа.',
          };
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(directory.isEmpty ? 'Содержимое папки' : directory.join(' / ')),
    content: SizedBox(
      width: 440,
      height: 320,
      child: ListView(
        children: [
          if (widget.grant.mode == _write)
            TextButton.icon(
              onPressed: loading || pending || browseError != null
                  ? null
                  : () => _operate('', _FileAction.create),
              icon: const Icon(Icons.upload_file),
              label: const Text('Добавить файл'),
            ),
          if (directory.isNotEmpty)
            TextButton.icon(
              onPressed: loading
                  ? null
                  : () => _load(directory.sublist(0, directory.length - 1)),
              icon: const Icon(Icons.arrow_upward),
              label: const Text('На уровень выше'),
            ),
          if (loading) const LinearProgressIndicator(),
          if (browseError != null) Text(browseError!),
          if (!loading &&
              browseError == null &&
              entries.isEmpty &&
              next.isEmpty)
            const Text('Папка пуста'),
          if (outcome.isNotEmpty) Text(outcome),
          if (Platform.isAndroid && !pending && downloaded != null)
            ExportDocument(downloaded!),
          if (pending)
            TextButton(
              onPressed: loading ? null : _queryResult,
              child: const Text('Проверить результат'),
            ),
          for (final item in entries)
            ListTile(
              leading: Icon(
                item.directory
                    ? Icons.folder_outlined
                    : Icons.insert_drive_file_outlined,
              ),
              title: Text(item.name),
              trailing: item.directory
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Сохранить копию',
                          icon: const Icon(Icons.save_alt),
                          onPressed: loading || pending
                              ? null
                              : () => _operate(item.name, _FileAction.save),
                        ),
                        if (widget.grant.mode ==
                            api.FolderAccessMode.FOLDER_ACCESS_MODE_READ_WRITE)
                          PopupMenuButton<_FileAction>(
                            tooltip: 'Изменить файл',
                            enabled: !loading && !pending,
                            onSelected: (a) => _operate(item.name, a),
                            itemBuilder: (context) => const [
                              PopupMenuItem(
                                value: _FileAction.replace,
                                child: Text('Заменить содержимое'),
                              ),
                              PopupMenuItem(
                                value: _FileAction.rename,
                                child: Text('Переименовать'),
                              ),
                              PopupMenuItem(
                                value: _FileAction.delete,
                                child: Text('Удалить'),
                              ),
                            ],
                          ),
                      ],
                    ),
              subtitle: item.directory ? null : Text('${item.sizeBytes} Б'),
              onTap: item.directory && !loading
                  ? () => _load([...directory, item.name])
                  : null,
            ),
          if (next.isNotEmpty)
            TextButton(
              onPressed: loading ? null : () => _load(directory, more: true),
              child: const Text('Показать ещё'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: loading ? null : () => _load(directory),
        child: const Text('Обновить'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Закрыть'),
      ),
    ],
  );
}

class _FolderGrantDialog extends StatefulWidget {
  const _FolderGrantDialog({required this.peers, this.existing});
  final List<api.Peer> peers;
  final api.SharedFolderGrant? existing;
  @override
  State<_FolderGrantDialog> createState() => _FolderGrantDialogState();
}

class _FolderGrantDialogState extends State<_FolderGrantDialog> {
  late String user = widget.existing?.recipient.userId ?? '';
  late String node = widget.existing?.recipient.nodeId ?? '';
  late api.FolderAccessMode mode = widget.existing?.mode ?? _read;
  late String expiry = widget.existing?.hasExpiresAt() == true
      ? widget.existing!.expiresAt.toDateTime().toUtc().toIso8601String()
      : '';
  @override
  Widget build(BuildContext context) {
    final edit = widget.existing != null;
    final at = DateTime.tryParse(expiry);
    final valid =
        user.isNotEmpty &&
        (expiry.isEmpty || at != null && at.isAfter(DateTime.now()));
    return AlertDialog(
      title: Text(edit ? 'Изменить права' : 'Доступ к папке'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: user,
              enabled: !edit,
              decoration: const InputDecoration(labelText: 'ID получателя'),
              onChanged: (v) => setState(() => user = v.trim()),
            ),
            if (!edit)
              DropdownButton<String>(
                isExpanded: true,
                value: node,
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Все устройства получателя'),
                  ),
                  for (final p in widget.peers)
                    DropdownMenuItem(value: p.id, child: Text(deviceName(p))),
                ],
                onChanged: (v) => setState(() => node = v ?? ''),
              ),
            DropdownButton<api.FolderAccessMode>(
              isExpanded: true,
              value: mode,
              items: const [
                DropdownMenuItem(value: _read, child: Text('Только чтение')),
                DropdownMenuItem(value: _write, child: Text('Чтение и запись')),
              ],
              onChanged: (v) => setState(() => mode = v ?? _read),
            ),
            TextFormField(
              initialValue: expiry,
              decoration: const InputDecoration(
                labelText: 'Срок доступа (необязательно)',
                hintText: 'ГГГГ-ММ-ДДTчч:мм',
              ),
              onChanged: (v) => setState(() => expiry = v.trim()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: !valid
              ? null
              : () => Navigator.pop(
                  context,
                  api.SetSharedFolderGrantRequest(
                    recipient: api.FileRecipient(userId: user, nodeId: node),
                    mode: mode,
                    expiresAt: at == null
                        ? null
                        : Timestamp.fromDateTime(at.toUtc()),
                  ),
                ),
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
