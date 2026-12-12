import 'dart:async';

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

void main() {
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
