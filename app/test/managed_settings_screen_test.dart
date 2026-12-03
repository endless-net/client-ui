import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/app/managed_settings_screen.dart';
import 'package:endlessnet_client_ui/client/connectivity_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Settings implements SettingsClient {
  bool locked = true;
  bool offline = false;
  bool accountConflict = false;
  bool lockOnWrite = false;
  bool pending = false;
  bool showLazy = false;
  bool accountLazy = true;
  bool? localLazy;
  int writes = 0;
  @override
  Future<api.ListManagedSettingsResponse> listSettings(
    api.ListManagedSettingsRequest request,
    Duration timeout,
  ) async {
    expect(request.refresh, isTrue);
    if (offline) throw StateError('offline');
    return api.ListManagedSettingsResponse(
      metadata: api.SnapshotMetadata(instanceId: 'service'),
      observation: api.DevicePolicyObservation(
        state: pending
            ? api.DevicePolicyState.DEVICE_POLICY_STATE_UNCONFIRMED
            : accountConflict
            ? api.DevicePolicyState.DEVICE_POLICY_STATE_CONFLICT
            : locked
            ? api.DevicePolicyState.DEVICE_POLICY_STATE_APPLIED
            : api.DevicePolicyState.DEVICE_POLICY_STATE_REMOVED,
      ),
      settings: [
        if (showLazy)
          api.ManagedSetting(
            key: api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS,
            booleanValue: localLazy ?? accountLazy,
            userRequested: localLazy,
            control: api.SettingControl(
              source: localLazy == null
                  ? api.SettingSource.SETTING_SOURCE_DEFAULT
                  : api.SettingSource.SETTING_SOURCE_USER,
              mutation: api.Restriction(
                availability: api.Availability.AVAILABILITY_AVAILABLE,
              ),
            ),
          ),
        api.ManagedSetting(
          key: api.PreferenceKey.PREFERENCE_KEY_ALLOW_INBOUND,
          booleanValue: !locked,
          userRequested: true,
          deviceRequired: locked ? accountConflict : null,
          accountRequired: accountConflict ? false : null,
          accountPolicyId: accountConflict ? "org" : null,
          control: api.SettingControl(
            locked: locked,
            source: accountConflict
                ? api.SettingSource.SETTING_SOURCE_ACCOUNT_POLICY
                : locked
                ? api.SettingSource.SETTING_SOURCE_DEVICE_POLICY
                : api.SettingSource.SETTING_SOURCE_USER,
            mutation: api.Restriction(
              availability: locked
                  ? api.Availability.AVAILABILITY_POLICY_BLOCKED
                  : api.Availability.AVAILABILITY_AVAILABLE,
              actionOwner: accountConflict
                  ? api.ActionOwner.ACTION_OWNER_ACCESS_ADMINISTRATOR
                  : api.ActionOwner.ACTION_OWNER_DEVICE_ADMINISTRATOR,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Future<void> setPreferences(
    api.SetPreferencesRequest request,
    Duration timeout,
  ) async {
    writes++;
    if (request.patch.hasLazyConnections()) {
      expect(request.profile.profileId, 'profile');
      localLazy = request.patch.lazyConnections;
    }
    if (lockOnWrite) {
      locked = true;
      accountConflict = true;
      throw PlatformException(code: 'locked');
    }
  }

  @override
  Future<void> resetPreferences(
    api.ResetPreferencesRequest request,
    Duration timeout,
  ) async {
    writes++;
    if (request.keys.contains(
      api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS,
    )) {
      expect(request.profile.profileId, 'profile');
      localLazy = null;
    }
  }
}

void main() {
  testWidgets(
    'Соединения по требованию можно переопределить и вернуть к настройке пространства',
    (tester) async {
      final client = _Settings()
        ..showLazy = true
        ..pending = true;
      await tester.pumpWidget(
        MaterialApp(
          home: ManagedSettingsScreen(
            client: client,
            profileId: 'profile',
            instanceId: 'service',
            timeout: const Duration(seconds: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tile = find.widgetWithText(
        SwitchListTile,
        'Соединения по требованию',
      );
      bool enabled() => tester.widget<SwitchListTile>(tile).value;
      expect(enabled(), isTrue);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(client.localLazy, isFalse);
      expect(enabled(), isFalse);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(client.localLazy, isTrue);
      client.accountLazy = false;
      await tester.tap(find.text('Использовать настройку пространства'));
      await tester.pumpAndSettle();
      expect(client.localLazy, isNull);
      expect(enabled(), isFalse);
      expect(client.writes, 3);
    },
  );
  testWidgets(
    'Android перечитывает обязательный конфликт после отказа записи',
    (tester) async {
      final client = _Settings()
        ..locked = false
        ..lockOnWrite = true;
      await tester.pumpWidget(
        MaterialApp(
          home: ManagedSettingsScreen(
            client: client,
            profileId: 'work',
            instanceId: null,
            timeout: const Duration(seconds: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(client.writes, 1);
      expect(
        find.textContaining('Изменение заблокировано политикой.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Конфликт обязательных значений'),
        findsOneWidget,
      );
      expect(find.textContaining('Политика Account'), findsOneWidget);
      expect(find.textContaining('Устройство · включено'), findsOneWidget);
      expect(find.textContaining('Account org · выключено'), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
      client.pending = true;
      await tester.tap(find.byTooltip('Перечитать с устройства'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Применение не подтверждено'), findsOneWidget);
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull,
      );
    },
  );

  testWidgets(
    'Политика блокирует изменение и сброс, снятие возвращает сохранённое значение',
    (tester) async {
      final client = _Settings();
      await tester.pumpWidget(
        MaterialApp(
          home: ManagedSettingsScreen(
            client: client,
            profileId: 'profile',
            instanceId: 'service',
            timeout: const Duration(seconds: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      SwitchListTile toggle() => tester.widget(find.byType(SwitchListTile));
      TextButton reset() => tester.widget(
        find.widgetWithText(TextButton, 'Сбросить локальный выбор'),
      );
      expect(toggle().value, isFalse);
      expect(toggle().onChanged, isNull);
      expect(reset().onPressed, isNull);
      expect(client.writes, 0);
      client.locked = false;
      await tester.tap(find.byTooltip('Перечитать с устройства'));
      await tester.pumpAndSettle();
      expect(toggle().value, isTrue);
      expect(toggle().onChanged, isNotNull);
      expect(reset().onPressed, isNotNull);
      expect(find.textContaining('Выбор пользователя'), findsOneWidget);
      client.offline = true;
      await tester.tap(find.byTooltip('Перечитать с устройства'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Применение не подтверждено'), findsOneWidget);
      expect(toggle().onChanged, isNull);
      expect(reset().onPressed, isNull);
    },
  );
}
