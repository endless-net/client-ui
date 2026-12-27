import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:endlessnet_client_ui/apps/shelf.dart';
import 'package:endlessnet_client_ui/apps/actions.dart' as app_actions;
import 'package:endlessnet_client_ui/client/connectivity_client.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:endlessnet_client_ui/apps/registry.dart';

void main() {
  late Directory dir;
  late AppRegistry registry;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('apps028');
    registry = AppRegistry(dir, dir);
  });
  tearDown(() => dir.delete(recursive: true));
  Future<File> add(
    String publisher,
    String id, {
    String version = '1',
    String? owner,
  }) async {
    final base = await Directory('${dir.path}/Apps/$publisher/$id')
        .create(recursive: true);
    final exe = await File('${base.path}/app.exe').writeAsString(id);
    await File('${base.path}/app.json').writeAsString(
      jsonEncode({
        'format': 1,
        'publisher': owner ?? publisher,
        'id': id,
        'version': version,
        'platform': 'windows-x64',
        'name': id,
        'description': 'Test',
        'sha256': sha256.convert(utf8.encode(id)).toString(),
        'actions': [
          {'id': 'open', 'title': 'Открыть', 'condition': 'address'},
          if (id == 'alpha.one')
            {'id': 'other', 'title': 'Другое', 'condition': 'ipv4'},
        ],
        'widgets': [
          {
            'id': 'status',
            'title': 'Статус',
            'preview': '42',
            'sizes': ['1x1', '2x1'],
            'action': 'open',
          },
        ],
      }),
    );
    return exe;
  }

  test('Изоляция издателей, повторная проверка версии и целостности', () async {
    final exe = await add('alpha', 'alpha.one');
    await add('beta', 'beta.two');
    await add('evil', 'alpha.one', owner: 'alpha');
    final apps = await registry.scan();
    expect(apps.length, 2);
    expect(apps.expand((a) => a.actions.map((v) => '${a.id}/${v.id}')), [
      'alpha.one/open',
      'alpha.one/other',
      'beta.two/open',
    ]);
    final first = apps.firstWhere((a) => a.id == 'alpha.one');
    await add('alpha', 'alpha.one', version: '2');
    expect(await registry.current(first), isFalse);
    await exe.writeAsString('changed');
    expect((await registry.scan()).single.id, 'beta.two');
  });
  test('Выбор на ПК сохраняется и не зависит от каталога и версии', () async {
    await add('alpha', 'alpha.one');
    final key = (await registry.scan()).single.widgets.single.key;
    final store = registry.layout('p', 'a');
    await store.save({key: '2x1'});
    expect(await registry.layout('p', 'a').load(), {key: '2x1'});
    expect(await registry.layout('p', 'b').load(), isEmpty);
    expect(await registry.layout('other', 'a').load(), isEmpty);
    await Directory('${dir.path}/Apps').delete(recursive: true);
    expect(await store.load(), {key: '2x1'});
    await add('alpha', 'alpha.one', version: '2');
    expect((await registry.scan()).single.widgets.single.key, key);
    await store.save({});
    expect(await store.load(), isEmpty);
  });

  test(
    'Каталог отделён от установленных пакетов, повреждение и снятие',
    () async {
      await add('alpha', 'alpha.one');
      final file = File('${dir.path}/Apps/alpha/alpha.one/app.json');
      final catalog = await Directory('${dir.path}/Catalog/alpha')
          .create(recursive: true);
      final path = '${catalog.path}/alpha.one';
      final record = await file.copy('$path.json');
      final package = await File('$path.msi').writeAsString('alpha.one');
      final available = (await registry.scan(catalog: true)).single;
      expect(await available.valid(), isTrue);
      await package.writeAsString('bad');
      expect(await available.valid(), isFalse);
      await record.delete();
      expect(await registry.current(available, catalog: true), isFalse);
      expect((await registry.scan()).single.id, 'alpha.one');
    },
  );
  test('Три действия передают только свой ID и проверенный адрес', () async {
    await add('alpha', 'alpha.one');
    await add('beta', 'beta.two');
    final client = _Network();
    final before = app_actions.scope(client.state);
    const limit = Duration(seconds: 3);
    final device = (await app_actions.targets(client, before, limit)).single;
    final apps = await registry.scan();
    for (final app in apps) {
      for (final action in app.actions) {
        final call = await app_actions.checkedInvocation(
          registry,
          app,
          action,
          client,
          before,
          limit,
          device,
        );
        expect(call.executable, app.binary.absolute.path);
        expect(call.arguments, [action.id, '100.64.1.2']);
      }
    }
    final app = apps.first;
    Future<void> stale() => expectLater(
      app_actions.checkedInvocation(
        registry,
        app,
        app.actions.first,
        client,
        before,
        limit,
        device,
      ),
      throwsStateError,
    );
    client.address = '100.64.1.3';
    await stale();
    client.address = device.address;
    client.state.activeProfileId = 'another';
    await stale();
    client.state.activeProfileId = before.profile;
    await add('alpha', 'alpha.one', version: '2');
    await stale();
    await app.binary.delete();
    await stale();
  });
  test('Для IPv6-действия подходит второй адрес устройства', () {
    final options = app_actions.addresses(
      api.Peer(id: 'p', overlayAddresses: ['100.64.1.2', 'fd00::7']),
    );
    final selected = options.where(
      (t) =>
          app_actions.matches((id: 'v6', title: 'IPv6', condition: 'ipv6'), t),
    );
    expect(selected.single.address, 'fd00::7');
  });
  test('Устройство повторно проверяется после чтения списка', () async {
    final client = _Network();
    final before = app_actions.scope(client.state);
    final list = await app_actions.targets(
      client,
      before,
      const Duration(seconds: 1),
    );
    expect(list.single.address, '100.64.1.2');
    client.switchNetwork = true;
    await expectLater(
      app_actions.targets(client, before, const Duration(seconds: 1)),
      throwsStateError,
    );
  });
  test('Пропажа, некорректный ответ и обновление данных виджета', () async {
    await add('alpha', 'alpha.one');
    final w = (await registry.scan()).single.widgets.single;
    expect(await registry.data(w), 'Нет данных');
    final folder = await Directory('${dir.path}/providers').create();
    final file = File('${folder.path}/${w.key}.json');
    await file.writeAsString('["one","two"]');
    expect(await registry.data(w), 'one\ntwo');
    await file.writeAsString('wrong');
    await expectLater(registry.data(w), throwsFormatException);
  });
  testWidgets('Галочка добавляет личный виджет и не меняет другой профиль', (
    tester,
  ) async {
    final fake = _Registry(dir);
    await tester.runAsync(() async {
      await add('alpha', 'alpha.one');
      fake.items = await registry.scan();
    });
    Widget view(String profile, ShelfMode mode) => MaterialApp(
      home: Scaffold(
        body: AppShelf(
          key: ValueKey((profile, mode)),
          registry: fake,
          mode: mode,
          profile: profile,
          account: 'account',
        ),
      ),
    );
    await tester.pumpWidget(view('first', ShelfMode.widgets));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    await tester.pumpWidget(view('second', ShelfMode.desktop));
    await tester.pumpAndSettle();
    expect(find.text('Данные'), findsNothing);
    await tester.pumpWidget(view('first', ShelfMode.desktop));
    await tester.pumpAndSettle();
    expect(find.text('Данные'), findsOneWidget);
    fake.items = [];
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.textContaining('отсутствует'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Ответ после смены пространства отбрасывается', (tester) async {
    final fake = _Registry(dir);
    await tester.runAsync(() async {
      await add('alpha', 'alpha.one');
      fake.items = await registry.scan();
    });
    final key = fake.items.single.widgets.single.key;
    await fake.layout('p', 'first').save({key: '2x1'});
    final old = Completer<String>();
    fake.pending = old;
    Widget view(String account) => MaterialApp(
      home: Scaffold(
        body: AppShelf(
          key: ValueKey(account),
          registry: fake,
          mode: ShelfMode.desktop,
          profile: 'p',
          account: account,
        ),
      ),
    );
    await tester.pumpWidget(view('first'));
    await tester.pump();
    await tester.pumpWidget(view('second'));
    old.complete('Строка первого пространства');
    await tester.pumpAndSettle();
    expect(find.text('Строка первого пространства'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}

class _Registry extends AppRegistry {
  _Registry(Directory dir) : super(dir, dir);
  List<DesktopApp> items = [];
  final stores = <String, _Store>{};
  @override
  Future<List<DesktopApp>> scan({bool catalog = false}) async => items;
  @override
  Future<String> data(WidgetSpec w) async =>
      pending == null ? 'Данные' : await pending!.future;
  Completer<String>? pending;
  @override
  LocalLayout layout(String profile, String account) =>
      stores.putIfAbsent('$profile/$account', () => _Store(File('unused')));
}

class _Store extends LocalLayout {
  _Store(super.file);
  Map<String, String> items = {};
  @override
  Future<void> save(Map<String, String> value) async {
    items = value;
  }

  @override
  Future<Map<String, String>> load() async => items;
}

class _Network implements PeerClient, ConnectivityClient {
  final state = api.Status()
    ..activeProfileId = 'profile'
    ..nodeId = 'me'
    ..connectionPhase = api.ConnectionPhase.CONNECTION_PHASE_CONNECTED;
  bool switchNetwork = false;
  String address = '100.64.1.2';
  _Network() {
    state.ensureNetwork().id = 'network';
    final a = state.ensureAgent()
      ..nodeId = 'me'
      ..networkId = 'network'
      ..snapshotState = api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT;
    a.mapRevision = a.targetMapRevision = a.mapRevision + 1;
  }
  @override
  Future<api.Status> status(Duration timeout) async => state;
  @override
  Future<api.ListPeersResponse> listPeers(
    api.ListPeersRequest request,
    Duration timeout,
  ) async {
    if (switchNetwork) state.network.id = 'other';
    return api.ListPeersResponse(
      peers: [
        api.Peer(id: 'peer', hostname: 'name', overlayAddresses: [address]),
      ],
      snapshotState: state.agent.snapshotState,
      mapRevision: state.agent.mapRevision,
      targetMapRevision: state.agent.targetMapRevision,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
