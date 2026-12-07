import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:endlessnet_client_ui/update/controller.dart';
import 'package:endlessnet_client_ui/update/panel.dart';
import 'package:endlessnet_client_ui/update/releases.dart';
import 'package:endlessnet_client_ui/update/worker_protocol.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> metadata({
  String tag = 'v0.4.0',
  List<int> bytes = const [1, 2, 3],
}) => {
  'draft': false,
  'prerelease': false,
  'tag_name': tag,
  'assets': [
    {
      'name': 'EndlessNet-$tag-windows-amd64.msi',
      'state': 'uploaded',
      'browser_download_url':
          'https://github.com/endless-net/client-ui/releases/download/$tag/EndlessNet-$tag-windows-amd64.msi',
      'size': bytes.length,
      'digest': 'sha256:${sha256.convert(bytes)}',
    },
  ],
};
WindowsRelease release() => WindowsRelease.decode(jsonEncode(metadata()));

class Headers implements HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = '$value';
  }

  @override
  String? value(String name) => values[name];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Response extends Stream<List<int>> implements HttpClientResponse {
  Response(
    this.body, {
    this.statusCode = 200,
    this.contentLength = -1,
    String? location,
  }) {
    if (location != null) headers.set(HttpHeaders.locationHeader, location);
  }
  final Stream<List<int>> body;
  @override
  final int statusCode, contentLength;
  @override
  final headers = Headers();
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => body.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Request implements HttpClientRequest {
  Request(this.response);
  final Future<HttpClientResponse> response;
  @override
  final headers = Headers();
  @override
  set followRedirects(bool value) {}
  @override
  Future<HttpClientResponse> close() => response;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Client implements HttpClient {
  Client(this.response);
  final Future<HttpClientResponse> Function(Uri) response;
  final urls = <Uri>[];
  bool closed = false;
  @override
  set connectionTimeout(Duration? value) {}
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    urls.add(url);
    return Request(response(url));
  }

  @override
  void close({bool force = false}) {
    closed = true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'owner observation expires and rejects oversized or invalid diagnostics',
    () {
      final now = DateTime.utc(2026, 12, 7, 12);
      String observation(DateTime at, {Object? failure}) => jsonEncode({
        'schema': 1,
        'phase': 'current',
        'version': '0.2.0',
        'observed_at': at.toIso8601String(),
        'failure': failure,
      });
      expect(
        UpdateView.observation(observation(now), now)!.status,
        UpdateStatus.current,
      );
      expect(
        UpdateView.observation(
          observation(now.subtract(const Duration(minutes: 3))),
          now,
        ),
        isNull,
      );
      expect(
        UpdateView.observation(
          observation(now.add(const Duration(minutes: 1))),
          now,
        ),
        isNull,
      );
      expect(
        () => UpdateView.observation(
          observation(now, failure: {'reason': 'raw log'}),
          now,
        ),
        throwsA(isA<UpdateFailure>()),
      );
      expect(
        () => UpdateView.observation(' ' * 65537, now),
        throwsA(isA<UpdateFailure>()),
      );
    },
  );

  WorkerReply worker(String phase, {int? code, String? reason}) =>
      WorkerReply.decode(
        jsonEncode({
          'schema': 1,
          'operation': 'a' * 32,
          'context': 'b' * 64,
          'version': '0.2.0',
          'phase': phase,
          'exit_code': code,
          'reason': reason,
          if (phase == 'restart') 'boot_id': '2026-12-07T01:00:00Z',
        }),
      )!;

  test('live worker dominates missing or stale owner observation', () {
    final view = UpdateView.project(
      installed: ReleaseVersion('0.1.0'),
      worker: worker('installing'),
      workerActive: true,
      agent: null,
    );
    expect(view.status, UpdateStatus.installing);
    final absent = UpdateView.project(
      installed: ReleaseVersion('0.1.0'),
      worker: worker('installing'),
      workerActive: false,
      agent: null,
    );
    expect(absent.status, UpdateStatus.failed);
    expect(absent.failure!['reason'], 'agentUnavailable');
  });

  test('actual reboot clears the previous reboot-required result', () {
    final reply = worker('restart', code: 3010);
    UpdateView view(String boot, [String installed = '0.2.0']) =>
        UpdateView.project(
          installed: ReleaseVersion(installed),
          worker: reply,
          workerActive: false,
          agent: null,
          bootId: boot,
        );
    expect(view('2026-12-07T01:00:00Z').status, UpdateStatus.restart);
    expect(view('2026-12-07T02:00:00Z').status, UpdateStatus.completed);
    final failure = UpdateView.project(
      installed: ReleaseVersion('0.2.0'),
      worker: reply,
      workerActive: false,
      bootId: '2026-12-07T02:00:00Z',
      agent: const UpdateView(
        UpdateStatus.failed,
        failure: {
          'operation': 'lookupRelease',
          'reason': 'httpStatus',
          'code': 403,
        },
      ),
    );
    expect(failure.status, UpdateStatus.failed);
    expect(failure.failure!['code'], 403);
    expect(
      () => view('2026-12-07T02:00:00Z', '0.1.0'),
      throwsA(isA<UpdateFailure>()),
    );
  });

  test(
    'confirmed disk version reconciles the last observation before agent exit',
    () {
      final view = UpdateView.project(
        installed: ReleaseVersion('0.2.0'),
        worker: worker('completed', code: 0),
        workerActive: false,
        agent: const UpdateView(UpdateStatus.installing, version: '0.2.0'),
      );
      expect(view.status, UpdateStatus.completed);
      expect(
        () => UpdateView.project(
          installed: ReleaseVersion('0.1.0'),
          worker: null,
          workerActive: false,
          agent: const UpdateView(UpdateStatus.completed, version: '0.2.0'),
        ),
        throwsA(isA<UpdateFailure>()),
      );
    },
  );

  test(
    'UI exposes worker refusal and restart rather than reporting no updates',
    () {
      final failed = UpdateView.project(
        installed: ReleaseVersion('0.1.0'),
        worker: worker('failed', code: 1, reason: 'verifyPackage'),
        workerActive: false,
        agent: const UpdateView(
          UpdateStatus.failed,
          failure: {
            'operation': 'requestInstall',
            'reason': 'processExit',
            'code': 1,
          },
        ),
      );
      expect(failed.failure!['reason'], 'verifyPackage');
      final restart = UpdateView.project(
        installed: ReleaseVersion('0.2.0'),
        worker: worker('restart', code: 3010),
        workerActive: false,
        agent: const UpdateView(UpdateStatus.current),
      );
      expect(restart.status, UpdateStatus.restart);
    },
  );

  test(
    'new assignment observation supersedes a previous installer failure',
    () {
      final view = UpdateView.project(
        installed: ReleaseVersion('0.1.0'),
        worker: worker('failed', code: 1603),
        workerActive: false,
        agent: const UpdateView(UpdateStatus.current, version: '0.1.0'),
      );
      expect(view.status, UpdateStatus.current);
    },
  );

  test(
    'controller bounds overlapping reads and ignores completion after disposal',
    () async {
      final pending = Completer<UpdateView>();
      var reads = 0, notifications = 0;
      final controller = UpdateController(() {
        reads++;
        return pending.future;
      });
      controller.addListener(() {
        notifications++;
      });
      final first = controller.check();
      await controller.check();
      expect(reads, 1);
      controller.dispose();
      pending.complete(const UpdateView(UpdateStatus.current));
      await first;
      expect(notifications, 0);
    },
  );

  test('read failure remains factual and periodic checking does not flash stable state', () async {
    var fail = true;
    var phase = UpdateStatus.current;
    final controller = UpdateController(() async {
      if (fail) throw const UpdateFailure(UpdateFailureReason.processExit, 5);
      return UpdateView(phase);
    });
    addTearDown(controller.dispose);
    await controller.check();
    expect(controller.status, UpdateStatus.failed);
    expect(controller.failureDetails, {
      'operation': 'readUpdateState',
      'reason': 'processExit',
      'code': 5,
    });
    fail = false;
    await controller.check();
    expect(controller.status, UpdateStatus.current);
    phase = UpdateStatus.checking;
    await controller.check();
    expect(controller.status, UpdateStatus.current);
  });

  testWidgets(
    'UI observes background updates without activity switches or install buttons',
    (tester) async {
      var view = const UpdateView(UpdateStatus.installing, version: '0.2.0');
      final controller = UpdateController(() async => view);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: UpdatePanel(controller: controller)),
        ),
      );
      controller.start();
      await tester.pump();
      expect(find.text('Загрузка и установка обновления…'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
      expect(find.text('Скачать и обновить'), findsNothing);
      view = const UpdateView(UpdateStatus.completed, version: '0.2.0');
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(find.text('Обновление завершено'), findsOneWidget);
      expect(find.textContaining('Откройте интерфейс'), findsNothing);
      controller.dispose();
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'pinned release lookup rejects metadata for another stable MSI',
    () async {
      var tag = 'v0.5.0';
      final client = Client(
        (_) async =>
            Response(Stream.value(utf8.encode(jsonEncode(metadata(tag: tag))))),
      );
      final source = GitHubReleases(clientFactory: () => client);
      addTearDown(source.close);
      final target = ReleaseVersion('v0.4.0');
      await expectLater(
        source.lookup(target: target),
        throwsA(isA<UpdateFailure>()),
      );
      tag = 'v0.4.0';
      expect((await source.lookup(target: target)).version.text, '0.4.0');
      expect(
        client.urls.map((url) => url.path),
        everyElement('/repos/endless-net/client-ui/releases/tags/v0.4.0'),
      );
    },
  );

  test('versions compare numerically; invalid or unrepresentable MSI versions fail', () {
    expect(
      ReleaseVersion('v0.10.0').compareTo(ReleaseVersion('0.9.99')),
      greaterThan(0),
    );
    for (final bad in [
      '0.01.0',
      'v1.0.0',
      'v0.1.0-beta',
      'v0.256.0',
      'v0.1.65536',
    ]) {
      expect(() => ReleaseVersion(bad), throwsA(isA<UpdateFailure>()));
    }
  });

  test(
    'GitHub release requires one exact MSI, digest, stable tag and origin',
    () {
      expect(release().version.text, '0.4.0');
      final mutations = <void Function(Map<String, dynamic>)>[
        (m) => m['draft'] = true,
        (m) => m['prerelease'] = true,
        (m) => m['tag_name'] = 'v0.4.0-beta',
        (m) => m['assets'] = [],
        (m) => (m['assets'] as List).add((m['assets'] as List).single),
        (m) => m['assets'][0]['browser_download_url'] =
            'https://evil.invalid/update.msi',
        (m) => m['assets'][0].remove('digest'),
        (m) => m['assets'][0]['size'] = 0,
        (m) => m['assets'][0]['state'] = 'new',
      ];
      for (final change in mutations) {
        final m = metadata();
        change(m);
        expect(
          () => WindowsRelease.decode(jsonEncode(m)),
          throwsA(isA<UpdateFailure>()),
        );
      }
    },
  );

  test('bounded HTTPS fetch rejects errors, oversized metadata and foreign redirect', () async {
    for (final response in [
      Response(Stream.value([]), statusCode: 403),
      Response(Stream.value(List.filled(512 * 1024 + 1, 32))),
      Response(
        Stream.value([]),
        statusCode: 302,
        location: 'https://evil.invalid/update.msi',
      ),
    ]) {
      final client = Client((_) async => response);
      final source = GitHubReleases(clientFactory: () => client);
      await expectLater(
        source.lookup(),
        throwsA(
          isA<UpdateFailure>()
              .having(
                (e) => e.reason,
                'reason',
                response.statusCode == 200
                    ? UpdateFailureReason.responseTooLarge
                    : UpdateFailureReason.httpStatus,
              )
              .having(
                (e) => e.code,
                'code',
                response.statusCode == 200 ? null : response.statusCode,
              ),
        ),
      );
      expect(client.closed, isTrue);
      source.close();
    }
  });

  test('timeout closes one request and the next minute can retry with a new client', () async {
    final slow = Client(
      (_) => Future.delayed(
        const Duration(milliseconds: 40),
        () => Response(Stream.value([])),
      ),
    );
    final good = Client(
      (_) async => Response(Stream.value(utf8.encode(jsonEncode(metadata())))),
    );
    var calls = 0;
    final source = GitHubReleases(
      clientFactory: () => calls++ == 0 ? slow : good,
      metadataTimeout: const Duration(milliseconds: 5),
    );
    await expectLater(source.lookup(), throwsA(anything));
    expect((await source.lookup()).version.text, '0.4.0');
    expect(slow.closed, isTrue);
    expect(good.closed, isTrue);
    source.close();
  });
}
