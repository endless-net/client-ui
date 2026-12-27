import 'dart:async';

import 'package:flutter/material.dart';

import '../client/connectivity_client.dart';
import 'actions.dart';
import 'registry.dart';

enum ShelfMode { catalog, widgets, desktop }

class AppShelf extends StatefulWidget {
  const AppShelf({
    super.key,
    required this.registry,
    required this.mode,
    required this.profile,
    required this.account,
    this.client,
    this.network,
    this.timeout,
  });
  final AppRegistry registry;
  final String profile, account;
  final ShelfMode mode;
  final PeerClient? client;
  final Scope? network;
  final Duration? timeout;
  @override
  State<AppShelf> createState() => _AppShelfState();
}

class _AppShelfState extends State<AppShelf> {
  Timer? timer;
  List<DesktopApp> apps = [];
  Map<String, String> selected = {}, values = {};
  bool busy = false, loading = true, failed = false, refreshing = false;
  int generation = 0;
  LocalLayout get store =>
      widget.registry.layout(widget.profile, widget.account);
  @override
  void initState() {
    super.initState();
    refresh();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> refresh() async {
    if (busy || refreshing) return;
    refreshing = true;
    final epoch = generation;
    try {
      final catalog = widget.mode == ShelfMode.catalog;
      final found = await widget.registry.scan(catalog: catalog);
      final current = catalog ? <String, String>{} : await store.load();
      final next = <String, String>{};
      if (widget.mode == ShelfMode.desktop) {
        await Future.wait([
          for (final app in found)
            for (final w in app.widgets)
              if (current.containsKey(w.key))
                () async {
                  try {
                    next[w.key] = await widget.registry
                        .data(w)
                        .timeout(const Duration(seconds: 3));
                  } on TimeoutException {
                    next[w.key] = 'Время ожидания истекло';
                  } catch (_) {
                    next[w.key] = 'Ошибка данных';
                  }
                }(),
        ]);
      }
      if (mounted && epoch == generation) {
        setState(() {
          apps = found;
          selected = current;
          values = next;
          loading = failed = false;
        });
      }
    } catch (_) {
      if (mounted && epoch == generation) {
        setState(() {
          failed = true;
          loading = false;
        });
      }
    } finally {
      refreshing = false;
    }
  }

  Future<void> save(Map<String, String> next) async {
    if (busy) return;
    generation++;
    setState(() => busy = true);
    try {
      await store.save(next);
      if (mounted) {
        setState(() {
          selected = next;
          values.removeWhere((k, v) => !next.containsKey(k));
        });
      }
    } catch (_) {
      if (mounted) notice(context, 'Не удалось сохранить выбор на этом ПК.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> install(DesktopApp app) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Установить ${app.name}?'),
        content: Text('${app.publisher} · ${app.version}\n${app.binary.path}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Установить'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || busy) return;
    setState(() => busy = true);
    try {
      await widget.registry.install(app);
    } on FormatException {
      if (mounted) {
        notice(context, 'Пакет изменён или не прошёл проверку целостности.');
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'Установка не завершена. Проверьте источник.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget tile(String key, int index) {
    final app = apps
        .where((a) => a.widgets.any((w) => w.key == key))
        .firstOrNull;
    final spec = app?.widgets.firstWhere((w) => w.key == key);
    final size = selected[key]!;
    final compatible = spec != null && spec.sizes.contains(size);
    final action = app?.actions.where((a) => a.id == spec?.action).firstOrNull;
    final canRun =
        widget.client != null &&
        widget.network != null &&
        widget.timeout != null;
    return SizedBox(
      width: size == '1x1' ? 230 : 470,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                spec == null ? key : '${app!.name} · ${spec.title}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: size == '2x2' ? 170 : 44,
                ),
                child: Text(
                  !compatible
                      ? 'Приложение или виджет отсутствует либо несовместим'
                      : values[key] ?? 'Нет данных',
                  maxLines: size == '2x2' ? 12 : 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (compatible && action != null)
                TextButton(
                  onPressed: canRun && !busy
                      ? () => launch(
                          context,
                          widget.registry,
                          app!,
                          action,
                          widget.client!,
                          widget.network!,
                          widget.timeout!,
                        )
                      : null,
                  child: Text(action.title),
                ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (spec != null)
                    DropdownButton<String>(
                      value: compatible ? size : null,
                      hint: const Text('Размер'),
                      items: [
                        for (final s in spec.sizes)
                          DropdownMenuItem(value: s, child: Text(s)),
                      ],
                      onChanged: busy
                          ? null
                          : (s) => save({...selected, key: s!}),
                    ),
                  for (final step in [-1, 1])
                    IconButton(
                      tooltip: step < 0 ? 'Раньше' : 'Позже',
                      icon: Icon(
                        step < 0 ? Icons.arrow_back : Icons.arrow_forward,
                      ),
                      onPressed:
                          busy ||
                              index + step < 0 ||
                              index + step >= selected.length
                          ? null
                          : () {
                              final keys = selected.keys.toList()
                                ..removeAt(index);
                              keys.insert(index + step, key);
                              save({for (final k in keys) k: selected[k]!});
                            },
                    ),
                  IconButton(
                    tooltip: 'Убрать с этого ПК',
                    onPressed: busy
                        ? null
                        : () => save({...selected}..remove(key)),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const SizedBox.shrink();
    if (failed) {
      return ListTile(
        title: const Text('Не удалось прочитать данные приложений.'),
        trailing: TextButton(
          onPressed: refresh,
          child: const Text('Повторить'),
        ),
      );
    }
    if (widget.mode == ShelfMode.catalog) {
      return Column(
        children: [
          if (apps.isEmpty)
            const ListTile(
              title: Text('Нет доступных выпусков'),
              subtitle: Text('Проверьте источник каталога на этом ПК.'),
            ),
          for (final app in apps)
            Card(
              child: ListTile(
                title: Text('${app.name} · ${app.version}'),
                subtitle: Text(
                  '${app.publisher} · ${app.platform}\n${app.description}',
                ),
                trailing: app.platform == 'windows-x64'
                    ? FilledButton(
                        onPressed: busy ? null : () => install(app),
                        child: const Text('Установить'),
                      )
                    : const Text('Другая платформа'),
              ),
            ),
        ],
      );
    }
    if (widget.mode == ShelfMode.desktop && selected.isEmpty) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Виджеты на этом ПК',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        if (widget.mode == ShelfMode.widgets) ...[
          if (apps.every((a) => a.widgets.isEmpty))
            const Text('Установленные приложения не предлагают виджетов.'),
          for (final app in apps)
            for (final w in app.widgets)
              CheckboxListTile(
                title: Text('${app.name} · ${w.title}'),
                subtitle: Text('${w.preview} · ${w.sizes.join(", ")}'),
                value: selected.containsKey(w.key),
                onChanged: busy
                    ? null
                    : (v) => save(
                        v == true
                            ? {...selected, w.key: w.sizes.first}
                            : ({...selected}..remove(w.key)),
                      ),
              ),
        ] else
          Wrap(
            children: [
              for (final entry in selected.keys.indexed)
                tile(entry.$2, entry.$1),
            ],
          ),
        const Divider(),
      ],
    );
  }
}
