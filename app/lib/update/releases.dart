import 'dart:async';
import 'dart:convert';
import 'dart:io';

final class UpdateFailure implements Exception {
  const UpdateFailure([
    this.reason = UpdateFailureReason.invalidMetadata,
    this.code,
  ]);
  final UpdateFailureReason reason;
  final int? code;
}

enum UpdateFailureReason {
  invalidMetadata,
  invalidVersion,
  httpStatus,
  processExit,
  closed,
  responseTooLarge,
  versionMismatch,
}

Map<String, Object?> updateFailureDetails(String operation, Object error) => {
  'operation': operation,
  'reason': switch (error) {
    UpdateFailure() => error.reason.name,
    TimeoutException() => 'timeout',
    HandshakeException() => 'tlsHandshake',
    SocketException() => 'socketFailure',
    ProcessException() => 'processFailure',
    UnsupportedError() => 'unsupported',
    FileSystemException() => 'fileSystemFailure',
    HttpException() => 'httpProtocol',
    FormatException() => 'invalidFormat',
    _ => 'unexpectedError',
  },
  if (error is UpdateFailure && error.code != null) 'code': error.code,
  if (error is SocketException && error.osError != null)
    'code': error.osError!.errorCode,
  if (error is ProcessException) 'code': error.errorCode,
};

final class ReleaseVersion implements Comparable<ReleaseVersion> {
  ReleaseVersion(String value) : text = value.replaceFirst(RegExp(r'^v'), '') {
    if (!RegExp(r'^0\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$').hasMatch(text)) {
      throw const UpdateFailure(UpdateFailureReason.invalidVersion);
    }
    parts = text.split('.').map(int.parse).toList();
    if (parts[1] > 255 || parts[2] > 65535) {
      throw const UpdateFailure(UpdateFailureReason.invalidVersion);
    }
  }
  final String text;
  late final List<int> parts;
  @override
  int compareTo(ReleaseVersion other) {
    for (var i = 0; i < parts.length; i++) {
      final result = parts[i].compareTo(other.parts[i]);
      if (result != 0) return result;
    }
    return 0;
  }
}

final class WindowsRelease {
  WindowsRelease(this.version);
  final ReleaseVersion version;

  static WindowsRelease decode(String body) {
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      if (data['draft'] != false || data['prerelease'] != false) {
        throw const UpdateFailure();
      }
      final tag = data['tag_name'] as String;
      if (!tag.startsWith('v')) throw const UpdateFailure();
      final version = ReleaseVersion(tag);
      final name = 'EndlessNet-v${version.text}-windows-amd64.msi';
      final matches = (data['assets'] as List).where(
        (asset) => asset is Map && asset['name'] == name,
      );
      if (matches.length != 1) throw const UpdateFailure();
      final asset = matches.single as Map;
      final url = Uri.parse(asset['browser_download_url'] as String);
      final expected = Uri.https(
        'github.com',
        '/endless-net/client-ui/releases/download/$tag/$name',
      );
      final size = asset['size'];
      final digest = asset['digest'];
      if (url != expected ||
          asset['state'] != 'uploaded' ||
          size is! int ||
          size <= 0 ||
          size > 1024 * 1024 * 1024 ||
          digest is! String ||
          !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest)) {
        throw const UpdateFailure();
      }
      return WindowsRelease(version);
    } catch (_) {
      throw const UpdateFailure();
    }
  }
}

abstract interface class ReleaseSource {
  Future<WindowsRelease> lookup({ReleaseVersion? target});
  void close();
}

// The same GitHub latest-release and bounded HTTPS approach as Serverdeck.
// Only standard GitHub metadata is used; no separate update catalog or keys.
final class GitHubReleases implements ReleaseSource {
  GitHubReleases({
    HttpClient Function()? clientFactory,
    this.metadataTimeout = const Duration(seconds: 30),
  }) : _clientFactory = clientFactory ?? _releaseClient;
  static HttpClient _releaseClient() {
    final context = SecurityContext(withTrustedRoots: true)
      ..minimumTlsProtocolVersion = TlsProtocolVersion.tls1_3;
    return HttpClient(context: context);
  }

  final HttpClient Function() _clientFactory;
  final Duration metadataTimeout;
  final _clients = <HttpClient>{};
  bool _closed = false;
  static final endpoint = Uri.https(
    'api.github.com',
    '/repos/endless-net/client-ui/releases/latest',
  );
  Future<HttpClientResponse> _get(HttpClient client, Uri uri) async {
    final request = await client.getUrl(uri).timeout(metadataTimeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.userAgentHeader, 'EndlessNet-Client-UI');
    request.headers.set(
      HttpHeaders.acceptHeader,
      'application/vnd.github+json',
    );
    final response = await request.close().timeout(metadataTimeout);
    if (response.statusCode == 200) return response;
    await response.listen((_) {}).cancel();
    throw UpdateFailure(UpdateFailureReason.httpStatus, response.statusCode);
  }

  Future<T> _operation<T>(
    Duration budget,
    Future<T> Function(HttpClient) action,
  ) async {
    if (_closed) throw const UpdateFailure(UpdateFailureReason.closed);
    final client = _clientFactory()..connectionTimeout = metadataTimeout;
    _clients.add(client);
    var expired = false;
    final timer = Timer(budget, () {
      expired = true;
      client.close(force: true);
    });
    try {
      final value = await action(client);
      if (expired) throw TimeoutException(null);
      if (_closed) throw const UpdateFailure(UpdateFailureReason.closed);
      return value;
    } catch (_) {
      if (expired) throw TimeoutException(null);
      rethrow;
    } finally {
      timer.cancel();
      _clients.remove(client);
      client.close(force: true);
    }
  }

  @override
  Future<WindowsRelease> lookup({ReleaseVersion? target}) =>
      _operation(metadataTimeout, (client) async {
        final uri = target == null
            ? endpoint
            : Uri.https(
                'api.github.com',
                '/repos/endless-net/client-ui/releases/tags/v${target.text}',
              );
        final response = await _get(client, uri);
        final bytes = <int>[];
        await for (final chunk in response.timeout(metadataTimeout)) {
          if (bytes.length + chunk.length > 512 * 1024) {
            throw const UpdateFailure(UpdateFailureReason.responseTooLarge);
          }
          bytes.addAll(chunk);
        }
        final release = WindowsRelease.decode(utf8.decode(bytes));
        if (target != null && release.version.compareTo(target) != 0) {
          throw const UpdateFailure(UpdateFailureReason.versionMismatch);
        }
        return release;
      });

  @override
  void close() {
    _closed = true;
    for (final client in _clients) {
      client.close(force: true);
    }
  }
}
