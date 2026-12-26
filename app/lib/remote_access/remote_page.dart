import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:endlessnet_client_api/client_api.dart' as api;
import 'package:file_selector_windows/file_selector_windows.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:grpc/grpc.dart' as grpc;
import 'package:xterm/xterm.dart';

import '../client/remote_access_client.dart';
import 'host_trust.dart';
import 'rdp_desktop.dart';
import 'rdp_engine.dart';
import 'remote_launch.dart';
import 'ssh_terminal.dart';
import 'view_channel.dart';
import 'rfb_viewer.dart';
import 'rfb_surface.dart';

String protocolName(api.RemoteAccessTarget t) => switch (t.protocol) {
  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH => 'SSH',
  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP => 'RDP',
  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW =>
    'Удалённая помощь · просмотр',
  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL =>
    'Удалённая помощь · управление',
  _ => throw StateError('Unknown protocol'),
};

bool _assistance(api.RemoteAccessTarget t) =>
    t.protocol == api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_VIEW ||
    t.protocol == api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL;
bool _validEndpoint(api.RemoteAccessTarget t) => _assistance(t)
    ? t.port == 0
    : (t.protocol == api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH ||
              t.protocol ==
                  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_RDP) &&
          t.port > 0 &&
          t.port <= 65535;

/// Rights are fetched for the selected peer when opening its card. A later
/// Prepare checks them again, including when the operator kept the menu open.
class RemoteMachineActions extends StatelessWidget {
  const RemoteMachineActions({
    super.key,
    required this.client,
    required this.peer,
    required this.status,
    required this.timeout,
    required this.protocols,
    this.sessionRecovery,
  });
  final RemoteAccessClient client;
  final api.Peer peer;
  final api.Status status;
  final Duration timeout;
  final Set<api.RemoteAccessProtocol> protocols;
  final WidgetBuilder? sessionRecovery;

  Widget _failure(BuildContext context, Object? error, VoidCallback retry) {
    final code = switch (error) {
      grpc.GrpcError() => error.code,
      TimeoutException() ||
      SocketException() ||
      PlatformException() => grpc.StatusCode.unavailable,
      _ => null,
    };
    final login =
        error is grpc.GrpcError &&
        error.code == grpc.StatusCode.unauthenticated &&
        error.message == 'client.remote.session_required';
    final message = login
        ? 'Нужен повторный вход в EndlessNet. Регистрация устройства сохранена.'
        : switch (code) {
            grpc.StatusCode.permissionDenied =>
              'Доступ к этой машине запрещён.',
            grpc.StatusCode.unavailable || grpc.StatusCode.deadlineExceeded => 'Сервис проверки доступа недоступен. Проверьте подключение к EndlessNet.',
            _ => 'Не удалось подтвердить список подключений. Откройте карточку заново.',
          };
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message),
          if (login && sessionRecovery != null) sessionRecovery!(context),
          TextButton(
            onPressed: retry,
            child: const Text('Проверить доступ снова'),
          ),
        ],
      ),
    );
  }

  Future<void> _checkContext() async {
    if (sessionRecovery == null) return;
    final fresh = await client.status(timeout);
    if (fresh.metadata.instanceId != status.metadata.instanceId ||
        fresh.activeProfileId != status.activeProfileId ||
        fresh.nodeId != status.nodeId ||
        fresh.accountId != status.accountId ||
        fresh.network.id != status.network.id ||
        fresh.agent.snapshotState !=
            api.AgentSnapshotState.AGENT_SNAPSHOT_STATE_CURRENT ||
        fresh.agent.mapRevision != status.agent.mapRevision) {
      throw StateError('remote context changed');
    }
  }

  Future<List<api.RemoteAccessTarget>> _options() async {
    await _checkContext();
    final targets = <api.RemoteAccessTarget>[];
    final seen = <String>{};
    var cursor = '';
    do {
      if (!seen.add(cursor)) throw StateError('repeated options cursor');
      final page = await client.remoteAccess.options(
        api.ListRemoteAccessOptionsRequest(
          profile: api.ProfileRef(profileId: status.activeProfileId),
          targetNodeId: peer.id,
          pageToken: cursor,
        ),
        timeout,
      );
      for (final t in page.options) {
        if (t.nodeId != peer.id ||
            t.accountId.isEmpty ||
            t.accountId != status.accountId ||
            t.networkId.isEmpty ||
            t.networkId != status.network.id ||
            !_validEndpoint(t)) {
          throw StateError('invalid remote option');
        }
        if (protocols.contains(t.protocol)) targets.add(t);
      }
      cursor = page.nextPageToken;
    } while (cursor.isNotEmpty);
    await _checkContext();
    return targets;
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Удалённый доступ',
    icon: const Icon(Icons.desktop_windows_outlined),
    onPressed: () async {
      Future<List<api.RemoteAccessTarget>>? options;
      final selected = await showDialog<api.RemoteAccessTarget>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(peer.hostname.isEmpty ? peer.id : peer.hostname),
          content: StatefulBuilder(
            builder: (context, update) =>
                FutureBuilder<List<api.RemoteAccessTarget>>(
                  future: options ??= _options(),
                  builder: (context, value) {
                    if (value.connectionState == ConnectionState.done &&
                        value.hasError) {
                      return _failure(
                        context,
                        value.error,
                        () => update(() {
                          options = null;
                        }),
                      );
                    }
                    if (value.connectionState != ConnectionState.done ||
                        !value.hasData) {
                      return const SizedBox(
                        width: 160,
                        child: LinearProgressIndicator(),
                      );
                    }
                    final items = value.requireData;
                    if (items.isEmpty) {
                      return const Text(
                        'Для этой машины нет доступных подключений.',
                      );
                    }
                    return SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final t in items)
                            ListTile(
                              title: Text(
                                _assistance(t)
                                    ? protocolName(t)
                                    : 'Открыть ${protocolName(t)}',
                              ),
                              subtitle: Text(
                                _assistance(t)
                                    ? 'Текущий экран Windows с согласия пользователя'
                                    : 'Порт ${t.port}',
                              ),
                              onTap: () => Navigator.pop(context, t),
                            ),
                        ],
                      ),
                    );
                  },
                ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Закрыть'),
            ),
          ],
        ),
      );
      if (selected == null || !context.mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => RemoteAccessPage(
            client: client,
            target: selected,
            status: status,
            timeout: timeout,
          ),
        ),
      );
    },
  );
}

class RemoteAccessPage extends StatefulWidget {
  const RemoteAccessPage({
    super.key,
    required this.client,
    required this.target,
    required this.status,
    required this.timeout,
  });
  final RemoteAccessClient client;
  final api.RemoteAccessTarget target;
  final api.Status status;
  final Duration timeout;
  @override
  State<RemoteAccessPage> createState() => _RemoteAccessPageState();
}

class _RemoteAccessPageState extends State<RemoteAccessPage> {
  late RemoteLaunch launch;
  api.RemoteAccessView get view => launch.view;
  bool retry = false;
  final username = TextEditingController(), password = TextEditingController();
  final androidCode = defaultTargetPlatform == TargetPlatform.android
      ? TextEditingController()
      : null;
  DialogRoute<String>? _prompt;
  final RemotePins pins = Platform.isAndroid
      ? AndroidRemotePins()
      : WindowsRemotePins();
  api.RemoteAccessSnapshot? snapshot;
  ViewChannel? channel;
  SshTerminal? ssh;
  RdpDesktop? rdp;
  RfbViewer? viewer;
  bool get assistance => _assistance(widget.target);
  File? keyFile;
  List<SSHKeyPair>? keys;
  bool busy = true, ended = false, closing = false;
  String? problem;
  bool get isSsh =>
      widget.target.protocol ==
      api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_SSH;
  RemoteAccessRequests get rpc => launch.rpc;

  @override
  void initState() {
    super.initState();
    unawaited(
      _prepare().whenComplete(() {
        if (mounted) setState(() => busy = false);
      }),
    );
  }

  bool get _sameContext =>
      widget.client == launch.client &&
      widget.target == launch.target &&
      launch.sameProfile(widget.status);

  @override
  void didUpdateWidget(RemoteAccessPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!ended && !_sameContext) unawaited(_close());
  }

  void _show(api.RemoteAccessSnapshot s) {
    if (!launch.matches(s)) throw LaunchFailure.changed;
    if (mounted) setState(() => snapshot = s);
  }

  Future<void> _prepare() async {
    launch = RemoteLaunch(
      widget.client,
      widget.status,
      widget.target,
      widget.timeout,
    );
    retry = false;
    try {
      final result = await launch.prepare(() {
        if (!mounted || ended) return;
        problem = _launchMessage(LaunchFailure.expired);
        unawaited(_close());
      });
      if (!mounted || ended) return;
      _show(result);
    } catch (error) {
      if (mounted && !ended) {
        setState(
          () => problem = remoteEnrollmentRequired(error)
              ? 'Для запуска нужен личный TOTP. В настройках админки EndlessNet выберите «Подключить приложение-аутентификатор». После подтверждения кода заново откройте подключение к машине.'
              : 'Не удалось подтвердить доступ к выбранной машине.',
        );
      }
    }
  }

  String _launchMessage(Object error) => switch (error) {
    LaunchFailure.expired => 'Срок запуска истёк. Откройте новую попытку.',
    LaunchFailure.rejected => 'Подтверждение не принято. Откройте подключение заново и введите свежий код. Если сессия истекла, войдите в EndlessNet снова.',
    LaunchFailure.signedOut =>
      'Войдите в EndlessNet и откройте подключение заново.',
    LaunchFailure.unavailable =>
      'Служба недоступна. Проверьте соединение и повторите подключение.',
    LaunchFailure.changed =>
      'Условия подключения изменились. Заново выберите машину и действие.',
    _ =>
      'Не удалось подтвердить запуск. Для подключения откройте новую попытку.',
  };

  Future<bool> _verifyHost(String kind, String fingerprint, String? old) async {
    if (!mounted || ended) return false;
    return await showDialog<bool>(
              context: context,
              barrierDismissible: false,
              builder: (dialog) => AlertDialog(
                title: Text(
                  old == null
                      ? 'Сверьте отпечаток сервера'
                      : 'Ключ или сертификат сервера изменился',
                ),
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${snapshot?.targetServerName} · $kind'),
                    const SizedBox(height: 12),
                    SelectableText(fingerprint),
                    const SizedBox(height: 12),
                    const Text(
                      'Сравните SHA-256 с отпечатком из консоли сервера или полученным от администратора по доверенному каналу.',
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Отменить'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Отпечатки совпадают'),
                  ),
                ],
              ),
            ) ==
            true &&
        mounted &&
        !ended;
  }

  bool get requiresCode => !retry && launch.requiresCode;
  bool get canStart => retry || launch.canStart;

  Future<String?> _askCode(api.RemoteAccessSnapshot prepared) async {
    final route = DialogRoute<String>(
      context: context,
      builder: (_) => _LaunchDialog(attempt: prepared),
    );
    setState(() => _prompt = route);
    try {
      return await Navigator.of(context).push(route);
    } finally {
      if (mounted) setState(() => _prompt = null);
    }
  }

  void _stopPrompt() {
    final route = _prompt;
    if (route == null) return;
    // Disposal can run while the navigator itself is updating its routes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  Future<void> _start() async {
    if (busy || ended || !canStart) {
      return;
    }
    final login = username.text.trim();
    if ((!assistance && login.isEmpty) ||
        (requiresCode &&
            androidCode != null &&
            androidCode!.text.length != 6) ||
        (isSsh && keyFile == null) ||
        (!assistance && !isSsh && !validLocalLogin(login, password.text))) {
      setState(
        () => problem = !requiresCode || androidCode == null
            ? 'Заполните данные входа.'
            : assistance
            ? 'Введите шестизначный код TOTP.'
            : 'Заполните данные входа и шестизначный код TOTP.',
      );
      return;
    }
    setState(() {
      busy = true;
      problem = null;
    });
    var readingKey = isSsh;
    try {
      if (isSsh) {
        final file = keyFile!;
        if (await file.length() > 1024 * 1024) {
          throw const FormatException('key size');
        }
        final pem = await file.readAsString();
        if (!mounted || ended) return;
        keys = SSHKeyPair.fromPem(
          pem,
          password.text.isEmpty ? null : password.text,
        );
        password.clear();
        if (keys!.isEmpty) throw const FormatException('SSH key');
      }
      if (!mounted || ended) return;
      readingKey = false;
      if (!_sameContext) throw LaunchFailure.changed;
      if (retry) {
        await _prepare();
        if (!mounted || ended || !launch.canStart) {
          keys = null;
          return;
        }
      }
      launch.checkReady();
      String? code;
      if (requiresCode) {
        code = androidCode != null
            ? androidCode!.text
            : await _askCode(snapshot!);
        if (!mounted || ended) return;
        androidCode?.clear();
        if (code == null) {
          keys = null;
          final closed = await _requestClose();
          if (!mounted || ended) return;
          if (!launch.matches(closed)) throw LaunchFailure.changed;
          setState(() {
            snapshot = null;
            retry = true;
          });
          return;
        }
      }
      if (!_sameContext) throw LaunchFailure.changed;
      final issued = await launch.authorize(code);
      if (!mounted || ended) return;
      if (!_sameContext) throw LaunchFailure.changed;
      _show(issued);
      final stream = ViewChannel(
        rpc,
        view,
        issued,
        (s) {
          if (!mounted || ended) return;
          _show(s);
          if (s.phase ==
                  api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN &&
              isSsh &&
              ssh == null) {
            final terminal = ssh = SshTerminal(
              channel!,
              pins,
              _verifyHost,
              () => unawaited(_close()),
            );
            final selected = keys!;
            keys = null;
            unawaited(terminal.start(login, selected));
          } else if (assistance &&
              viewer == null &&
              s.phase == api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE) {
            final attached = channel!;
            viewer = RfbViewer(
              attached.input,
              attached.write,
              control:
                  widget.target.protocol ==
                  api.RemoteAccessProtocol.REMOTE_ACCESS_PROTOCOL_VNC_CONTROL,
            );
          } else if (!assistance &&
              !isSsh &&
              rdp == null &&
              s.phase ==
                  api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN) {
            final attached = channel!;
            try {
              rdp = RdpDesktop(
                WindowsRdpEngine(issued.targetServerName, issued.target.port),
                (digest) => verifyRemoteFingerprint(
                  pins: pins,
                  scope: remotePinScope(view.profile.profileId, issued.target),
                  sha256Hex: digest,
                  confirm: (old) => _verifyHost('RDP · SHA-256', digest, old),
                  current: () => mounted && !ended && !attached.closed,
                ),
                () {
                  final secret = password.text;
                  password.clear();
                  return (login, secret);
                },
                attached.write,
                attached.login,
                () => unawaited(_close()),
              )..open(attached.input);
            } catch (_) {
              password.clear();
              attached.login(
                api
                    .RemoteAccessLoginResult
                    .REMOTE_ACCESS_LOGIN_RESULT_SERVICE_UNAVAILABLE,
              );
            }
          }
        },
        () {
          if (mounted && !ended) unawaited(_refreshClosure());
        },
      );
      channel = stream;
      stream.open();
    } catch (error) {
      if (!mounted || ended) return;
      if (!readingKey) {
        setState(() => problem = _launchMessage(error));
        await _close();
      } else {
        setState(
          () => problem = 'Не удалось прочитать ключ SSH. Проверьте файл и парольную фразу.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _refreshClosure() async {
    if (!mounted || ended || closing) return;
    setState(() {
      ended = true;
    });
    unawaited(viewer?.close());
    ssh?.dispose();
    rdp?.stop();
    keys = null;
    password.clear();
    try {
      _show(await rpc.state(view, widget.timeout));
    } catch (_) {
      if (mounted) {
        setState(
          () => problem =
              'Связь прервана. Подтверждение остановки ещё не получено.',
        );
      }
    }
  }

  Future<api.RemoteAccessSnapshot> _requestClose() => launch.close(channel);

  Future<void> _close() async {
    if (closing) return;
    setState(() {
      closing = true;
      ended = true;
    });
    unawaited(viewer?.close());
    final reply = _requestClose();
    ssh?.dispose();
    rdp?.stop();
    keys = null;
    password.clear();
    _stopPrompt();
    androidCode?.clear();
    try {
      _show(await reply);
    } catch (_) {
      if (!mounted) return;
      try {
        _show(await rpc.state(view, widget.timeout));
      } catch (_) {
        if (mounted) {
          setState(
            () => problem = 'Закрытие запрошено. Результат пока неизвестен.',
          );
        }
      }
    } finally {
      if (mounted) setState(() => closing = false);
    }
  }

  Future<void> _readState() async {
    try {
      _show(await rpc.state(view, widget.timeout));
    } catch (_) {
      if (mounted) {
        setState(() => problem = 'Не удалось получить состояние сеанса.');
      }
    }
  }

  @override
  void dispose() {
    final requestClose = !ended;
    ended = true;
    if (requestClose) {
      unawaited(_requestClose().then<void>((_) {}, onError: (Object _) {}));
    } else if (!closing) {
      channel?.close();
    }
    ssh?.dispose();
    unawaited(viewer?.close());
    rdp?.dispose();
    keys = null;
    _stopPrompt();
    androidCode?.dispose();
    username.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${protocolName(widget.target)} · ${s?.targetServerName.isNotEmpty == true ? s!.targetServerName : widget.target.nodeId}',
        ),
        actions: [
          if (!ended)
            TextButton(
              onPressed: closing ? null : _close,
              child: const Text('Завершить'),
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Пространство ${widget.target.accountId} · Сеть ${widget.target.networkId}${assistance ? ' · Текущий экран Windows' : ' · Порт ${widget.target.port}'}',
            ),
            if (s != null && s.hasAccessUntil())
              Text('Доступ до ${s.accessUntil.toDateTime().toLocal()}'),
            if (busy && _prompt == null) const LinearProgressIndicator(),
            if (problem != null) Text(problem!),
            if (s != null)
              Text(
                ended &&
                        (s.phase ==
                                api
                                    .RemoteAccessPhase
                                    .REMOTE_ACCESS_PHASE_ACTIVE ||
                            s.phase ==
                                api
                                    .RemoteAccessPhase
                                    .REMOTE_ACCESS_PHASE_AUTHORIZED ||
                            s.phase ==
                                api
                                    .RemoteAccessPhase
                                    .REMOTE_ACCESS_PHASE_TARGET_LOGIN)
                    ? 'Передача на этом компьютере остановлена. Ожидается подтверждение остановки сеанса.'
                    : remoteStatus(s),
              ),
            if (!ended && canStart)
              Expanded(
                child: ListView(
                  children: [
                    if (!assistance)
                      TextField(
                        controller: username,
                        enabled: !busy,
                        decoration: InputDecoration(
                          labelText: isSsh
                              ? 'Пользователь SSH'
                              : 'Локальный пользователь Windows',
                        ),
                      ),
                    if (isSsh)
                      OutlinedButton.icon(
                        icon: const Icon(Icons.key),
                        onPressed: busy
                            ? null
                            : () async {
                                final f = await FileSelectorWindows()
                                    .openFile();
                                if (mounted && f != null) {
                                  setState(() => keyFile = File(f.path));
                                }
                              },
                        label: Text(
                          keyFile == null
                              ? 'Выбрать закрытый ключ SSH'
                              : 'Выбран ключ ${keyFile!.uri.pathSegments.last}',
                        ),
                      ),
                    if (!assistance)
                      TextField(
                        controller: password,
                        enabled: !busy,
                        obscureText: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: InputDecoration(
                          labelText: isSsh
                              ? 'Парольная фраза ключа, если задана'
                              : 'Пароль локальной учётной записи',
                        ),
                      ),
                    if (requiresCode && androidCode != null)
                      _CodeField(controller: androidCode!, enabled: !busy),
                    FilledButton(
                      onPressed: busy ? null : _start,
                      child: Text(
                        requiresCode && androidCode != null
                            ? 'Подтвердить и подключиться'
                            : 'Подключиться',
                      ),
                    ),
                  ],
                ),
              ),
            if (viewer != null && !ended)
              Expanded(
                child: RfbSurface(
                  viewer: viewer!,
                  until: s!.accessUntil.toDateTime(),
                  onEnd: () {
                    if (mounted && !ended) unawaited(_close());
                  },
                ),
              ),
            if (ssh != null && !ended)
              Expanded(child: TerminalView(ssh!.terminal)),
            if (rdp != null && !ended) Expanded(child: RemoteDesktopView(rdp!)),
            if (Platform.isAndroid && rdp != null && !ended)
              ListenableBuilder(
                listenable: rdp!,
                builder: (context, _) {
                  if (!rdp!.active) return const SizedBox.shrink();
                  void key(int code) {
                    rdp!.send(false, 0, code, 0);
                    rdp!.send(false, 0x8000, code, 0);
                  }

                  return Row(
                    children: [
                      Expanded(
                        child: TextField(
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: const InputDecoration(
                            labelText: 'Ввод на удалённом ПК',
                          ),
                          obscureText: true,
                          enableIMEPersonalizedLearning: false,
                          onSubmitted: (text) {
                            for (final unit in text.codeUnits) {
                              rdp!.send(false, 0, unit, 1);
                              rdp!.send(false, 0x8000, unit, 1);
                            }
                          },
                        ),
                      ),
                      IconButton(
                        tooltip: 'Backspace',
                        onPressed: () => key(14),
                        icon: const Icon(Icons.backspace_outlined),
                      ),
                      IconButton(
                        tooltip: 'Enter',
                        onPressed: () => key(28),
                        icon: const Icon(Icons.keyboard_return),
                      ),
                    ],
                  );
                },
              ),
            if (ended &&
                s?.phase != api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED &&
                s?.phase != api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_DENIED)
              TextButton(
                onPressed: _readState,
                child: const Text('Проверить завершение'),
              ),
          ],
        ),
      ),
    );
  }
}

class _CodeField extends StatelessWidget {
  const _CodeField({
    required this.controller,
    this.enabled = true,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final bool enabled;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    enabled: enabled,
    autofocus: onSubmitted != null,
    obscureText: true,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    keyboardType: TextInputType.number,
    onSubmitted: (_) => onSubmitted?.call(),
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
    decoration: const InputDecoration(labelText: 'Код TOTP EndlessNet'),
  );
}

class _LaunchDialog extends StatefulWidget {
  const _LaunchDialog({required this.attempt});
  final api.RemoteAccessSnapshot attempt;

  @override
  State<_LaunchDialog> createState() => _LaunchDialogState();
}

class _LaunchDialogState extends State<_LaunchDialog> {
  final code = TextEditingController();

  void _submit() {
    if (code.text.length != 6 || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final value = code.text;
    code.clear();
    Navigator.pop(context, value);
  }

  @override
  void dispose() {
    code.clear();
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.attempt.target;
    return AlertDialog(
      scrollable: true,
      title: Text('Подтвердите запуск · ${protocolName(t)}'),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${widget.attempt.targetServerName} · ${t.nodeId}${_assistance(t) ? '' : ' · Порт ${t.port}'}',
          ),
          Text('Пространство ${t.accountId} · Сеть ${t.networkId}'),
          const SizedBox(height: 16),
          _CodeField(controller: code, onSubmitted: _submit),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отменить'),
        ),
        ValueListenableBuilder(
          valueListenable: code,
          builder: (_, value, _) => FilledButton(
            onPressed: value.text.length == 6 ? _submit : null,
            child: const Text('Подтвердить'),
          ),
        ),
      ],
    );
  }
}

String remoteStatus(api.RemoteAccessSnapshot s) {
  final phase = switch (s.phase) {
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_START =>
      'Можно подключиться',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_STEP_UP =>
      'Ожидается подтверждение запуска',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AUTHORIZED =>
      'Доступ разрешён. Открывается канал',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_AWAITING_CONSENT =>
      'Ожидается согласие пользователя Windows',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_TARGET_LOGIN =>
      'Выполняется вход на целевой машине',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_ACTIVE => 'Сеанс открыт',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_CLOSING =>
      'Закрытие принято. Ожидается остановка',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_STOPPED =>
      'Остановка подтверждена',
    api.RemoteAccessPhase.REMOTE_ACCESS_PHASE_DENIED => 'Доступ отклонён',
    _ => 'Состояние неизвестно',
  };
  final reason = switch (s.reason) {
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_OPERATOR_CLOSED =>
      'по запросу оператора',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_EXPIRED => 'истёк срок',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_ACCESS_REVOKED =>
      'доступ отозван',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_STEP_UP_FAILED =>
      'подтверждение не принято',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_SERVICE_UNAVAILABLE =>
      'целевая служба недоступна',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_TARGET_AUTH_FAILED =>
      'целевая служба отклонила вход',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_TARGET_IDENTITY_REJECTED =>
      'подлинность сервера не подтверждена',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_UI_LOST =>
      'потеряно соединение с виджетом',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_AUTHORITY_UNAVAILABLE =>
      'служба проверки доступа недоступна',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_SIGNED_OUT =>
      'выполнен выход из профиля',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_CANCELLED => 'запуск отменён',
    api.RemoteAccessReason.REMOTE_ACCESS_REASON_ACCESS_DENIED =>
      'нет разрешения',
    _ => '',
  };
  return reason.isEmpty ? phase : '$phase · $reason';
}
