import 'package:endlessnet_client_ui/remote_access/assistance_consent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final control in [false, true]) {
    testWidgets('explicit decision and stop, control=$control', (tester) async {
      final until = DateTime.now().add(const Duration(minutes: 5));
      var accepts = 0;
      var stops = 0;
      Widget panel(bool active) => MaterialApp(
        home: Scaffold(
          body: AssistanceConsent(
            session: 'one',
            operatorName: 'Alex',
            device: 'Laptop',
            control: control,
            until: until,
            active: active,
            onAccept: () => accepts++,
            onStop: () => stops++,
          ),
        ),
      );
      await tester.pumpWidget(panel(false));
      expect(accepts, 0);
      expect(find.text('Alex · Laptop'), findsOneWidget);
      final allow = find.text(
        control ? 'Разрешить управление' : 'Разрешить просмотр',
      );
      await tester.tap(allow);
      await tester.pump();
      expect(accepts, 1);
      expect(allow, findsNothing);
      await tester.pumpWidget(panel(true));
      expect(find.text('Ваш экран виден другому пользователю'), findsOneWidget);
      await tester.tap(find.text('Остановить'));
      await tester.pump();
      expect(stops, 1);
      expect(find.text('Остановить'), findsNothing);
    });
  }
  testWidgets('expiry never accepts', (tester) async {
    var stops = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: AssistanceConsent(
          session: 'one',
          operatorName: 'Alex',
          device: 'Laptop',
          control: false,
          until: DateTime.now().add(const Duration(seconds: 2)),
          active: false,
          onAccept: () => fail('implicit consent'),
          onStop: () => stops++,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(stops, 1);
    expect(find.text('Разрешить просмотр'), findsNothing);
  });

  testWidgets('rejects unsolicited activation and changed permissions', (
    tester,
  ) async {
    final until = DateTime.now().add(const Duration(minutes: 2));
    final stopped = <String>[];
    var accepts = 0;
    Widget panel(String session, {bool control = false, bool active = false}) =>
        MaterialApp(
          home: Scaffold(
            body: AssistanceConsent(
              session: session,
              operatorName: 'Alex',
              device: 'Laptop',
              control: control,
              until: until,
              active: active,
              onAccept: () => accepts++,
              onStop: () => stopped.add(session),
            ),
          ),
        );
    await tester.pumpWidget(panel('unsolicited', active: true));
    expect(stopped, ['unsolicited']);
    await tester.pumpWidget(panel('view'));
    await tester.tap(find.text('Разрешить просмотр'));
    await tester.pumpWidget(panel('view', active: true));
    expect(accepts, 1);
    await tester.pumpWidget(panel('view', active: true, control: true));
    expect(stopped, ['unsolicited', 'view']);
    expect(find.text('Ваш экран виден другому пользователю'), findsNothing);
    await tester.pumpWidget(panel('next', control: true));
    expect(find.text('Разрешить управление'), findsOneWidget);
    await tester.pumpWidget(panel('replacement'));
    expect(stopped.last, 'next');
    await tester.pumpWidget(const SizedBox());
    expect(stopped, ['unsolicited', 'view', 'next', 'replacement']);
    expect(accepts, 1);
  });
}
