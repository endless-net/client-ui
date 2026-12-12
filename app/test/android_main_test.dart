import 'package:endlessnet_client_ui/android_main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Android connection labels follow the native interface state', (
    tester,
  ) async {
    const channel = MethodChannel('net.endlessnet/client');
    var state = 'IDLE';
    final actions = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      if (call.method == 'status') {
        return {'state': state, 'registered': true};
      }
      actions.add(call.method);
      state = call.method == 'connect' ? 'VPN_CONNECTING' : 'IDLE';
      return null;
    });

    await tester.pumpWidget(const MaterialApp(home: AndroidClient()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Подключиться'));
    await tester.pumpAndSettle();
    expect(find.text('Подключение…'), findsOneWidget);
    expect(find.text('Отключиться'), findsOneWidget);

    state = 'VPN_INTERFACE_READY';
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Сетевой интерфейс активен'), findsOneWidget);
    await tester.tap(find.text('Отключиться'));
    await tester.pumpAndSettle();
    expect(find.text('Подключиться'), findsOneWidget);
    expect(actions, ['connect', 'disconnect']);
    await tester.pumpWidget(const SizedBox());
  });
}
