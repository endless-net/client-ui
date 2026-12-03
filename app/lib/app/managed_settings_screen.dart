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
    await _read(
      change: () => widget.client.setPreferences(
        api.SetPreferencesRequest(
          profile: profile,
          mutation: mutation,
          patch: api.PreferencesPatch(lazyConnections: value),
        ),
        widget.timeout,
      ),
    );
  }

  Widget _field(api.ManagedSetting row) {
    final mutable =
        fresh &&
        !busy &&
        !row.control.locked &&
        row.control.mutation.availability ==
            api.Availability.AVAILABILITY_AVAILABLE;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          title: const Text('Соединения по требованию'),
          subtitle: Text(
            row.hasUserRequested()
                ? 'Только для этого клиента'
                : 'Настройка пространства',
          ),
          value: row.booleanValue,
          onChanged: mutable ? (v) => _change(row, v) : null,
        ),
        if (row.hasUserRequested())
          TextButton(
            onPressed: mutable ? () => _change(row, null) : null,
            child: const Text('Использовать настройку пространства'),
          ),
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
          for (final row in data.settings)
            if (row.key == api.PreferenceKey.PREFERENCE_KEY_LAZY_CONNECTIONS &&
                row.hasBooleanValue())
              _field(row),
        ],
      ],
    ),
  );
}
