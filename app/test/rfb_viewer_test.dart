import 'dart:async';
import 'dart:typed_data';

import 'package:endlessnet_client_ui/remote_access/rfb_viewer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'incremental Raw preserves other pixels and skips empty updates',
    () async {
      final wire = Uint8List.fromList([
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
        2,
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
        2,
        0,
        0,
        0,
        0,
        1,
        2,
        3,
        0,
        4,
        5,
        6,
        0,
        7,
        8,
        9,
        0,
        10,
        11,
        12,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
        1,
        0,
        1,
        0,
        1,
        0,
        1,
        0,
        0,
        0,
        0,
        99,
        88,
        77,
        0,
      ]);
      final sent = <Uint8List>[];
      final viewer = RfbViewer(Stream.value(wire), sent.add, control: false);
      var shown = 0;
      await viewer.run((w, h, p) async {
        shown++;
        expect(p.take(12), [1, 2, 3, 255, 4, 5, 6, 255, 7, 8, 9, 255]);
        if (shown == 2) {
          expect(p.skip(12), [99, 88, 77, 255]);
          await viewer.close();
        }
      });
      expect(shown, 2);
      expect(sent.where((m) => m.first == 3).map((m) => m[1]), [0, 1, 1]);
    },
  );

  test('revocation cancels a pending read and close completes', () async {
    final inbound = StreamController<Uint8List>();
    final viewer = RfbViewer(
      inbound.stream,
      (_) => fail('write after stop'),
      control: true,
    );
    final run = expectLater(
      viewer.run((w, h, bytes) async => fail('frame')),
      throwsStateError,
    );
    expect(inbound.hasListener, isTrue);
    await viewer.close().timeout(const Duration(seconds: 2));
    await viewer.ended.timeout(const Duration(seconds: 2));
    await run.timeout(const Duration(seconds: 2));
    expect(inbound.hasListener, isFalse);
    await inbound.close();
  });

  for (final control in [true, false]) {
    test('fragmented Raw frame and input boundary, control=$control', () async {
      final wire = [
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
      ];
      final sent = <Uint8List>[];
      final viewer = RfbViewer(
        Stream.fromIterable(wire.map((b) => Uint8List.fromList([b]))),
        sent.add,
        control: control,
      );
      viewer.key(65, down: true);
      expect(sent, isEmpty);
      await viewer.run((w, h, bgra) async {
        expect([w, h], [2, 1]);
        expect(bgra, [10, 20, 30, 255, 40, 50, 60, 255]);
        expect(sent.last, [3, 0, 0, 0, 0, 0, 0, 2, 0, 1]);
        viewer.pointer(1, 0, 1);
        viewer.key(65, down: true);
        await viewer.close();
      });
      viewer.key(65, down: false);
      expect(sent.length, control ? 8 : 6);
      if (control) {
        expect(sent[6], [5, 1, 0, 1, 0, 0]);
        expect(sent[7], [4, 1, 0, 0, 0, 0, 0, 65]);
      }
    });
  }
  test('rejects foreign handshake', () async {
    final viewer = RfbViewer(
      Stream.value(Uint8List(12)),
      (_) => fail('write'),
      control: false,
    );
    await expectLater(
      viewer.run((w, h, b) async => fail('frame')),
      throwsFormatException,
    );
  });
}
