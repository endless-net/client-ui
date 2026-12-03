import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../client/call_failure.dart';
import '../client/connectivity_client.dart';

class ManagedSettingsScreen extends StatefulWidget {
  const ManagedSettingsScreen({
    super.key,
    required this.client,
    required this.profileId,
    required this.instanceId,
    required this.timeout,
  });
  final SettingsClient client;
  final String profileId;
  final String? instanceId;
  final Duration timeout;
  @override
  State<ManagedSettingsScreen> createState() => _ManagedSettingsState();
}

class _ManagedSettingsState extends State<ManagedSettingsScreen> {
  api.ListManagedSettingsResponse? snapshot;
  bool busy = false;
  bool fresh = false;
  String? problem;
  api.ProfileRef get profile => api.ProfileRef(profileId: widget.profileId);

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read({Future<void> Function()? change}) async {
    if (busy) return;
    setState(() {
      busy = true;
      fresh = false;
      problem = null;
    });
    String? message;
    try {
      if (change != null) {
        try {
          await change();
        } on ClientCallFailure catch (e) {
          message = switch (e.failure?.code) {
            api.ErrorCode.ERROR_CODE_POLICY_BLOCKED =>
              'Изменение заблокировано политикой.',
            api.ErrorCode.ERROR_CODE_STALE_STATE =>
              'Настройки изменились. Проверьте актуальное значение.',
            _ => 'Client не подтвердил изменение.',
          };
        } on PlatformException catch (e) {
          message = e.code == 'locked'
              ? 'Изменение заблокировано политикой.'
              : 'Client не подтвердил изменение.';
        }
      }
      final result = await widget.client.listSettings(
        api.ListManagedSettingsRequest(profile: profile, refresh: true),
        widget.timeout,
      );
      if (result.metadata.instanceId.isEmpty ||
          (widget.instanceId != null &&
              result.metadata.instanceId != widget.instanceId) ||
          !result.hasObservation()) {
        throw ClientCallFailure.protocol('listManagedSettings');
      }
      if (mounted) {
        setState(() {
          snapshot = result;
          fresh = true;
          problem = message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          problem = 'Нет свежего ответа Client. Применение не подтверждено.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  Future<void> _change(api.ManagedSetting row, bool? value) async {
    if (!fresh || busy || row.control.locked) return;
    final metadata = snapshot!.metadata;
    final mutation = api.MutationContext(
      expectedRevision: metadata.revision,
      expectedInstanceId: metadata.instanceId,
    );
    if (value == null) {
      await _read(
        change: () => widget.client.resetPreferences(
          api.ResetPreferencesRequest(
            profile: profile,
            mutation: mutation,
            keys: [row.key],
          ),
          widget.timeout,
        ),
      );
      return;
    }
    final patch = switch (row.key) {
      api.PreferenceKey.PREFERENCE_KEY_ALLOW_INBOUND => api.PreferencesPatch(
        allowInbound: value,
      ),
      api.PreferenceKey.PREFERENCE_KEY_ACCEPT_DNS => api.PreferencesPatch(
        acceptDns: value,
      ),
      api.PreferenceKey.PREFERENCE_KEY_ACCEPT_ROUTES => api.PreferencesPatch(
        acceptRoutes: value,
      ),
      api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS => api.PreferencesPatch(
        lazyConnections: value,
      ),
      _ => null,
    };
    if (patch != null) {
      await _read(
        change: () => widget.client.setPreferences(
          api.SetPreferencesRequest(
            profile: profile,
            mutation: mutation,
            patch: patch,
          ),
          widget.timeout,
        ),
      );
    }
  }

  static const labels = {
    api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS:
        'Соединения по требованию',
    api.PreferenceKey.PREFERENCE_KEY_ALLOW_INBOUND: 'Новые входящие соединения',
    api.PreferenceKey.PREFERENCE_KEY_ACCEPT_DNS: 'Назначенный сетью DNS',
    api.PreferenceKey.PREFERENCE_KEY_ACCEPT_ROUTES:
        'Назначенные сетью маршруты',
  };
  String flag(bool value) => value ? 'включено' : 'выключено';
  String ref(api.DevicePolicyRef policy) =>
      '${policy.policyId}, редакция ${policy.revision}';

  String _observation(api.DevicePolicyObservation obs) {
    final state = switch (obs.state) {
      api.DevicePolicyState.DEVICE_POLICY_STATE_APPLIED => 'Применена',
      api.DevicePolicyState.DEVICE_POLICY_STATE_REMOVED => 'Снята',
      api.DevicePolicyState.DEVICE_POLICY_STATE_UNASSIGNED =>
        'Политика отсутствует',
      api.DevicePolicyState.DEVICE_POLICY_STATE_CONFLICT =>
        'Конфликт обязательных значений',
      api.DevicePolicyState.DEVICE_POLICY_STATE_UNSUPPORTED =>
        'Не поддерживается',
      api.DevicePolicyState.DEVICE_POLICY_STATE_FAILED => 'Ошибка применения',
      _ => 'Применение не подтверждено',
    };
    final scope = switch (obs.scope) {
      api.DevicePolicyScope.DEVICE_POLICY_SCOPE_WINDOWS_MACHINE =>
        'Компьютер Windows',
      api.DevicePolicyScope.DEVICE_POLICY_SCOPE_ANDROID_WORK_PROFILE =>
        'Рабочий профиль Android',
      _ => 'Область не определена',
    };
    return [
      fresh ? state : 'Последнее показание · $state',
      '$scope · ${obs.scopeId}',
      if (obs.deviceId.isNotEmpty) 'Устройство ${obs.deviceId}',
      if (obs.hasObserved()) 'Назначение ${ref(obs.observed)}',
      if (obs.hasObservedAt())
        'Проверено ${obs.observedAt.toDateTime().toLocal()}',
      if (obs.hasLastApplied()) 'Последнее применение ${ref(obs.lastApplied)}',
      if (obs.hasLastAppliedAt())
        'Применено ${obs.lastAppliedAt.toDateTime().toLocal()}',
      if (obs.reasonKey.isNotEmpty) obs.reasonKey,
    ].join('\n');
  }

  Widget _field(api.ManagedSetting row) {
    final lazy = row.key == api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS;
    final source = switch (row.control.source) {
      api.SettingSource.SETTING_SOURCE_USER => 'Выбор пользователя',
      api.SettingSource.SETTING_SOURCE_DEFAULT =>
        lazy ? 'Настройка пространства' : 'По умолчанию',
      api.SettingSource.SETTING_SOURCE_DEVICE_POLICY => 'Политика устройства',
      api.SettingSource.SETTING_SOURCE_ACCOUNT_POLICY => 'Политика Account',
      _ => 'Источник не определён',
    };
    final confirmed = const {
      api.DevicePolicyState.DEVICE_POLICY_STATE_APPLIED,
      api.DevicePolicyState.DEVICE_POLICY_STATE_REMOVED,
      api.DevicePolicyState.DEVICE_POLICY_STATE_UNASSIGNED,
      api.DevicePolicyState.DEVICE_POLICY_STATE_CONFLICT,
    }.contains(snapshot?.observation.state);
    final mutable =
        fresh &&
        (lazy || confirmed) &&
        !busy &&
        !row.control.locked &&
        row.control.mutation.availability ==
            api.Availability.AVAILABILITY_AVAILABLE;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: Text(labels[row.key]!),
          value: row.booleanValue,
          subtitle: Text(
            [
              '${flag(row.booleanValue)} · $source',
              if (lazy && row.hasUserRequested())
                'Только для этого клиента'
              else if (row.hasUserRequested())
                'Сохранённый выбор · ${flag(row.userRequested)}',
              if (row.hasDeviceRequired())
                'Устройство · ${flag(row.deviceRequired)}',
              if (row.hasAccountRequired())
                'Account ${row.accountPolicyId} · ${flag(row.accountRequired)}',
              if (row.control.locked)
                switch (row.control.mutation.actionOwner) {
                  api.ActionOwner.ACTION_OWNER_DEVICE_ADMINISTRATOR =>
                    'Изменение заблокировано администратором устройства',
                  api.ActionOwner.ACTION_OWNER_ACCESS_ADMINISTRATOR =>
                    'Изменение заблокировано администратором доступа',
                  _ => 'Изменение заблокировано',
                },
            ].join('\n'),
          ),
          onChanged: mutable ? (v) => _change(row, v) : null,
        ),
        if (row.hasUserRequested())
          TextButton(
            onPressed: mutable ? () => _change(row, null) : null,
            child: Text(
              lazy
                  ? 'Использовать настройку пространства'
                  : 'Сбросить локальный выбор',
            ),
          ),
        const Divider(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Управляемые настройки'),
      actions: [
        IconButton(
          tooltip: 'Перечитать с устройства',
          icon: const Icon(Icons.refresh),
          onPressed: busy ? null : () => _read(),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (busy) const LinearProgressIndicator(),
        if (problem case final message?) Text(message),
        if (snapshot case final data?) ...[
          SelectableText(_observation(data.observation)),
          const Divider(),
          for (final row in data.settings)
            if (labels.containsKey(row.key) && row.hasBooleanValue())
              _field(row),
        ],
      ],
    ),
  );
}
