import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:endlessnet_client_ui/app/managed_settings_screen.dart';
import 'package:endlessnet_client_ui/client/connectivity_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Settings implements SettingsClient {
  bool accountLazy = true;
  bool? localLazy;
  int writes = 0;
  @override
  Future<api.ListManagedSettingsResponse> listSettings(
    api.ListManagedSettingsRequest request,
    Duration timeout,
  ) async {
    expect(request.refresh, isTrue);
    return api.ListManagedSettingsResponse(
      metadata: api.SnapshotMetadata(instanceId: 'service'),
      observation: api.DevicePolicyObservation(),
      settings: [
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
}
