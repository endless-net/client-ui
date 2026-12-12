import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../client/file_transfer_client.dart';

const _channel = MethodChannel('net.endlessnet/client');

Future<String?> pickAndroidDocument() =>
    _channel.invokeMethod<String>('pickDocument');

Future<String> _root() async =>
    (await _channel.invokeMethod<String>('exchangeRoot'))!;

String _name(String input) =>
    input.isEmpty ||
        input == '.' ||
        input == '..' ||
        RegExp(r'[\\/\x00-\x1f]').hasMatch(input)
    ? 'document'
    : input;

Future<String> androidDestination(String name) async {
  final dir = Directory('${await _root()}/inbox/${newFileCommandId()}');
  await dir.create(recursive: true);
  return '${dir.path}/${_name(name)}';
}

class ExportDocument extends StatelessWidget {
  const ExportDocument(this.path, {super.key});
  final String path;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.save_alt),
    label: const Text('Сохранить на телефоне'),
    onPressed: () async {
      final messenger = ScaffoldMessenger.of(context);
      try {
        final saved = await _channel.invokeMethod<String>('saveDocument', {
          'path': path,
        });
        if (saved != null && messenger.mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Файл сохранён')),
          );
        }
      } catch (_) {
        if (messenger.mounted) {
          messenger.showSnackBar(
            const SnackBar(content: Text('Не удалось сохранить файл')),
          );
        }
      }
    },
  );
}

Future<String?> chooseAndroidFolder(BuildContext context) async {
  final root = Directory('${await _root()}/folders');
  await root.create(recursive: true);
  if (!context.mounted) return null;
  return Navigator.push<String>(
    context,
    MaterialPageRoute(builder: (_) => _Folders(root)),
  );
}

class _Folders extends StatefulWidget {
  const _Folders(this.root);
  final Directory root;
  @override
  State<_Folders> createState() => _FoldersState();
}

class _FoldersState extends State<_Folders> {
  String name = '';
  String? problem;
  bool busy = false;

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await task();
    } catch (_) {
      problem = 'Не удалось добавить документ или папку. Проверьте имя и свободное место.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Папки EndlessNet')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Выберите папку для общего доступа. В ней хранятся отдельные копии документов.',
        ),
        TextField(
          decoration: const InputDecoration(labelText: 'Новая папка'),
          onChanged: (v) => name = v.trim(),
        ),
        TextButton(
          onPressed: busy
              ? null
              : () => run(() async {
                  if (_name(name) != name || name.startsWith('.')) {
                    throw const FormatException();
                  }
                  await Directory('${widget.root.path}/$name').create();
                }),
          child: const Text('Создать папку'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (problem != null) Text(problem!),
        for (final folder
            in widget.root.listSync(followLinks: false).whereType<Directory>())
          ExpansionTile(
            title: Text(folder.path.split('/').last),
            children: [
              TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final path = await pickAndroidDocument();
                        if (path == null) return;
                        final dest = '${folder.path}/${path.split('/').last}';
                        await _channel.invokeMethod<void>('addDocument', {
                          'path': path,
                          'destination': dest,
                        });
                      }),
                child: const Text('Добавить документ'),
              ),
              for (final file
                  in folder
                      .listSync(followLinks: false)
                      .whereType<File>()
                      .where((f) => !f.path.split('/').last.startsWith('.')))
                ListTile(
                  title: Text(file.path.split('/').last),
                  subtitle: ExportDocument(file.path),
                ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () => Navigator.pop(context, folder.path),
                child: const Text('Выбрать папку'),
              ),
            ],
          ),
      ],
    ),
  );
}
