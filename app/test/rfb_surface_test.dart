import 'dart:async';

import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/client/remote_access_client.dart';
import 'package:endlessnet_client_ui/remote_access/remote_page.dart';
import 'package:endlessnet_client_ui/remote_access/rfb_surface.dart';
import 'package:endlessnet_client_ui/remote_access/rfb_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List get _sample => Uint8List.fromList([
  ...'RFB 003.008\n'.codeUnits,
  1,
  1,
  0,
  0,
  0,
  0,
  0,
  2,
  0,
  1,
  ...List.filled(20, 0),
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  0,
  0,
  2,
  0,
  1,
  0,
  0,
  0,
  0,
  10,
  20,
  30,
  0,
  40,
  50,
  60,
  0,
]);

class _Machine implements RemoteAccessClient, RemoteAccessRequests {
  final current = api.Status(
    activeProfileId: 'profile',
    nodeId: 'source',
    accountId: 'account',
  )..ensureNetwork().id = 'network';
  final inbound = StreamController<api.OpenRemoteAccessStreamResponse>();
  final sent = <api.OpenRemoteAccessStreamRequest>[];
  late api.PrepareRemoteAccessRequest request;
  bool verified = false;
  @override
  RemoteAccessRequests get remoteAccess => this;
  @override
  Future<api.Status> status(Duration timeout) async => current;
  @override
  Future<api.ListRemoteAccessOptionsResponse> options(
    api.ListRemoteAccessOptionsRequest r,
    Duration timeout,
  ) async => api.ListRemoteAccessOptionsResponse(
    options: [
      for (final pair in [
        (api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH, 22),
        (api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP, 3389),
        (api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW, 0),
        (api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL, 0),
      ])
        api.RemoteAccessTarget(
          nodeId: r.targetNodeId,
          accountId: 'account',
          networkId: 'network',
          protocol: pair.$1,
          port: pair.$2,
        ),
    ],
  );
  api.RemoteAccessSnapshot snapshot(api.RemoteAccessPhase phase) {
    final s = api.RemoteAccessSnapshot(
      phase: phase,
      attemptId: request.view.attemptId,
      sessionId: 'session',
      target: request.target,
      targetServerName: 'desktop',
    );
    s.ensureAccessUntil().seconds = s.accessUntil.seconds + 2000000000;
    s.ensureChallengeExpiresAt().seconds = s.accessUntil.seconds;
    return s;
  }

  @override
  Future<api.RemoteAccessSnapshot> prepare(
    api.PrepareRemoteAccessRequest r,
    Duration timeout,
  ) async {
    request = r;
    return snapshot(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP);
  }

  @override
  Future<void> verify(
    api.SubmitRemoteAccessCodeRequest r,
    Duration timeout,
  ) async {
    verified = r.totpCode == '123456' && r.view == request.view;
  }

  @override
  Future<api.RemoteAccessSnapshot> activate(
    api.RemoteAccessView v,
    Duration timeout,
  ) async {
    if (!verified || v != request.view) throw StateError('unverified');
    return snapshot(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED);
  }

  @override
  Stream<api.OpenRemoteAccessStreamResponse> open(
    Stream<api.OpenRemoteAccessStreamRequest> frames,
  ) {
    frames.listen(sent.add);
    return inbound.stream;
  }

  @override
  Future<api.RemoteAccessSnapshot> state(
    api.RemoteAccessView v,
    Duration timeout,
  ) async =>
      snapshot(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP);
  @override
  Future<api.RemoteAccessSnapshot> close(
    api.RemoteAccessView v,
    Duration timeout,
  ) async => snapshot(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED);
  void publish(api.RemoteAccessPhase phase) =>
      inbound.add(api.OpenRemoteAccessStreamResponse(state: snapshot(phase)));
}

void main() {
  for (final control in [true, false]) {
    testWidgets(
      'machine menu through consent, Raw frame and revocation control=$control',
      (tester) async {
        final machine = _Machine();
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: RemoteMachineActions(
                client: machine,
                peer: api.Peer(id: 'target'),
                status: machine.current,
                timeout: const Duration(seconds: 3),
                protocols: api.RemoteAccessProtocol.values.toSet(),
              ),
            ),
          ),
        );
        await tester.tap(find.byTooltip('Удалённый доступ'));
        await tester.pumpAndSettle();
        expect(find.text('Открыть SSH'), findsOneWidget);
        expect(find.text('Открыть RDP'), findsOneWidget);
        final action = find.text(
          control
              ? 'Удалённая помощь · управление'
              : 'Удалённая помощь · просмотр',
        );
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(find.byType(TextField), findsNothing);
        await tester.tap(find.text('Подключиться'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        await tester.enterText(find.byType(TextField), '123456');
        await tester.pump();
        await tester.tap(find.text('Подтвердить'));
        await tester.pumpAndSettle();
        expect(machine.verified, isTrue);
        machine.publish(
          api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_CONSENT,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Ожидается согласие'), findsOneWidget);
        expect(find.byType(RfbSurface), findsNothing);
        machine.publish(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE);
        machine.inbound.add(api.OpenRemoteAccessStreamResponse(data: _sample));
        final frame = find.descendant(
          of: find.byType(RfbSurface),
          matching: find.byType(RawImage),
        );
        for (var i = 0; i < 30 && frame.evaluate().isEmpty; i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
        }
        expect(frame, findsOneWidget);
        expect(
          tester.widget<RfbSurface>(find.byType(RfbSurface)).viewer.control,
          control,
        );
        expect(machine.sent.any((f) => f.hasLoginResult()), isFalse);
        machine.publish(api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED);
        await tester.pumpAndSettle();
        expect(find.byType(RfbSurface), findsNothing);
        expect(machine.inbound.hasListener, isFalse);
        unawaited(machine.inbound.close());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }

  for (final control in [true, false]) {
    testWidgets('RFB presentation, input and revoke control=$control', (
      tester,
    ) async {
      final input = StreamController<Uint8List>();
      final sent = <Uint8List>[];
      var ends = 0;
      final viewer = RfbViewer(input.stream, sent.add, control: control);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RfbSurface(
              viewer: viewer,
              until: DateTime.now().add(const Duration(minutes: 1)),
              onEnd: () => ends++,
            ),
          ),
        ),
      );
      input.add(_sample);
      await tester.pump();
      for (var i = 0; i < 30 && find.byType(RawImage).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      final screen = find.byType(RawImage);
      expect(screen, findsOneWidget);
      expect(tester.widget<RawImage>(screen).image!.width, 2);
      expect(
        find.text(control ? 'Просмотр и управление' : 'Только просмотр'),
        findsOneWidget,
      );
      await tester.tapAt(tester.getCenter(screen) + const Offset(5, 0));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      final events = sent.where((b) => b.first == 4 || b.first == 5).toList();
      if (control) {
        expect(events, contains(equals([5, 1, 0, 1, 0, 0])));
        expect(events, contains(equals([4, 1, 0, 0, 0, 0, 255, 81])));
        expect(events, contains(equals([4, 0, 0, 0, 0, 0, 255, 81])));
      } else {
        expect(events, isEmpty);
      }
      unawaited(viewer.close());
      await tester.pump();
      expect(screen, findsNothing);
      expect(ends, 1);
      expect(input.hasListener, isFalse);
      unawaited(input.close());
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      expect(ends, 1);
    });
  }
  testWidgets('deadline interrupts waiting for a handshake', (tester) async {
    final input = StreamController<Uint8List>();
    final viewer = RfbViewer(input.stream, (_) => fail('write'), control: true);
    var ends = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RfbSurface(
            viewer: viewer,
            until: DateTime.now().add(const Duration(seconds: 1)),
            onEnd: () => ends++,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(ends, 1);
    expect(viewer.isClosed, isTrue);
    expect(input.hasListener, isFalse);
    unawaited(input.close());
    await tester.pump();
  });
}
