import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:path/path.dart' as p;

enum UpdateTarget {
  macosArm64,
  macosUniversal,
  windowsInstaller,
  windowsPortable;

  // 只接受 release.yml 为当前版本生成的确切文件名。
  String fileName(String version) => switch (this) {
    macosArm64 => 'Encry-Immortals-v$version-macOS-arm64.zip',
    macosUniversal => 'Encry-Immortals-v$version-macOS-universal.zip',
    windowsInstaller => 'Encry-Immortals-$version-Windows-x64.exe',
    windowsPortable => 'Encry-Immortals-$version-Windows-x64-portable.zip',
  };
}

class ReleaseException implements Exception {
  const ReleaseException(this.message);
  final String message;

  @override
  String toString() => message;
}

const _repo = 'tangthinker/encry-immortals-ui';
const _maxAssetBytes = 512 * 1024 * 1024;
final _stableVersion = RegExp(r'^(0|[1-9]\d{0,8})(\.(0|[1-9]\d{0,8})){2}$');
final _digest = RegExp(r'^[0-9a-fA-F]{64}$');

class AppRelease {
  const AppRelease({
    required this.version,
    required this.fileName,
    required this.size,
    required this.sha256,
  });

  final String version;
  final String fileName;
  final int size;
  final String sha256;

  void _validate() {
    if (!_stableVersion.hasMatch(version) ||
        !UpdateTarget.values.any((t) => t.fileName(version) == fileName) ||
        size <= 0 ||
        size > _maxAssetBytes) {
      throw const ReleaseException('更新包信息无效。');
    }
    if (!_digest.hasMatch(sha256)) {
      throw const ReleaseException('更新包缺少有效的 SHA-256 校验值。');
    }
  }

  /// 下载完成和延迟安装前都检查磁盘上的实际文件。
  Future<void> verify(File file) async {
    _validate();
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
              FileSystemEntityType.file ||
          await file.length() != size ||
          (await crypto.sha256.bind(file.openRead()).first).toString() !=
              sha256.toLowerCase()) {
        throw const ReleaseException('更新包校验失败，请重新下载。');
      }
    } on FileSystemException {
      throw const ReleaseException('无法读取更新包，请重新下载。');
    }
  }
}

class GitHubReleases {
  final _active = <HttpClient>{};
  final _writes = <Future<void>>{};

  Future<void> close() async {
    for (final client in _active) {
      client.close(force: true);
    }
    _active.clear();
    if (_writes.isEmpty) return;
    // 退出时让下载任务有机会关闭文件并删除临时目录，磁盘异常时不阻塞退出。
    try {
      await Future.wait(_writes).timeout(const Duration(seconds: 2));
    } on TimeoutException {
      return;
    }
  }

  void _checkActive(HttpClient client) {
    if (!_active.contains(client)) throw const ReleaseException('更新下载已取消。');
  }

  Future<AppRelease?> check(String currentVersion, UpdateTarget target) =>
      _request(const Duration(seconds: 20), (client) async {
        final uri = Uri.https(
          'api.github.com',
          '/repos/$_repo/releases/latest',
        );
        final response = await _get(client, uri, metadata: true);
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 1024 * 1024) {
            throw const ReleaseException('GitHub 返回的版本信息过大。');
          }
          bytes.add(chunk);
        }
        final data = jsonDecode(utf8.decode(bytes.takeBytes()));
        if (data is! Map || data['tag_name'] is! String) {
          throw const ReleaseException('GitHub 返回的版本信息无效。');
        }
        final tag = data['tag_name'] as String;
        if (data['draft'] != false ||
            data['prerelease'] != false ||
            !tag.startsWith('v') ||
            !_stableVersion.hasMatch(tag.substring(1))) {
          return null;
        }
        final version = tag.substring(1);
        if (!_isNewer(version, currentVersion)) return null;

        final assets = data['assets'];
        if (assets is! List) {
          throw const ReleaseException('GitHub 未返回更新包列表。');
        }
        final targets = [
          target,
          if (target == UpdateTarget.macosArm64) UpdateTarget.macosUniversal,
        ];
        for (final candidate in targets) {
          final name = candidate.fileName(version);
          for (final asset in assets.whereType<Map>()) {
            if (asset['name'] != name || asset['state'] != 'uploaded') continue;
            final digest = asset['digest'];
            final size = asset['size'];
            return AppRelease(
              version: version,
              fileName: name,
              size: size is int ? size : 0,
              sha256: digest is String && digest.startsWith('sha256:')
                  ? digest.substring(7).toLowerCase()
                  : '',
            ).._validate();
          }
        }
        throw ReleaseException('v$version 暂无适合当前设备的更新包。');
      });

  bool _isNewer(String latest, String current) {
    final installed = current.split('+').first;
    if (!_stableVersion.hasMatch(installed)) {
      throw const ReleaseException('无法识别应用当前版本。');
    }
    final left = latest.split('.');
    final right = installed.split('.');
    for (var i = 0; i < 3; i++) {
      final diff = int.parse(left[i]) - int.parse(right[i]);
      if (diff != 0) return diff > 0;
    }
    return false;
  }

  Future<File> download(AppRelease release, void Function(double) onProgress) =>
      _request(const Duration(minutes: 30), (client) async {
        release._validate();
        // 不使用远端提供的任意 URL。路径完全由固定仓库、稳定标签和白名单文件名组成。
        final uri = Uri.https(
          'github.com',
          '/$_repo/releases/download/v${release.version}/${release.fileName}',
        );
        final response = await _get(client, uri, metadata: false);
        if (response.contentLength >= 0 &&
            response.contentLength != release.size) {
          throw const ReleaseException('更新包大小与发布信息不符。');
        }

        _checkActive(client);
        final done = Completer<void>();
        _writes.add(done.future);
        Directory? dir;
        try {
          dir = await Directory.systemTemp.createTemp('encry-update-');
          final file = File(p.join(dir.path, release.fileName));
          final output = await file.open(mode: FileMode.writeOnly);
          var received = 0;
          var reported = 0;
          try {
            await for (final chunk in response.timeout(
              const Duration(seconds: 45),
            )) {
              _checkActive(client);
              received += chunk.length;
              if (received > release.size) {
                throw const ReleaseException('更新包大小与发布信息不符。');
              }
              await output.writeFrom(chunk);
              final percent = received * 100 ~/ release.size;
              if (percent > reported) {
                reported = percent;
                onProgress(received / release.size);
              }
            }
          } finally {
            await output.close();
          }
          _checkActive(client);
          await release.verify(file);
          _checkActive(client);
          return file;
        } catch (_) {
          await dir?.delete(recursive: true);
          rethrow;
        } finally {
          _writes.remove(done.future);
          done.complete();
        }
      });

  Future<T> _request<T>(
    Duration timeout,
    Future<T> Function(HttpClient) run,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    _active.add(client);
    final timer = Timer(timeout, () => client.close(force: true));
    try {
      return await run(client);
    } on TimeoutException {
      throw const ReleaseException('访问 GitHub 超时，请稍后重试。');
    } on FormatException {
      throw const ReleaseException('GitHub 返回的更新信息无效。');
    } on FileSystemException {
      throw const ReleaseException('无法保存更新包，请检查磁盘空间和目录权限。');
    } on IOException {
      throw const ReleaseException('无法连接 GitHub，请检查网络后重试。');
    } finally {
      timer.cancel();
      _active.remove(client);
      client.close(force: true);
    }
  }

  Future<HttpClientResponse> _get(
    HttpClient client,
    Uri uri, {
    required bool metadata,
  }) async {
    for (var i = 0; i <= 3; i++) {
      final request = await client.getUrl(uri)
        ..followRedirects = false;
      request.headers.set(HttpHeaders.userAgentHeader, 'Encry-Immortals');
      if (metadata) {
        request.headers.set(
          HttpHeaders.acceptHeader,
          'application/vnd.github+json',
        );
      }
      final response = await request.close();
      final status = response.statusCode;
      if (status == HttpStatus.ok) return response;
      if (status == HttpStatus.forbidden ||
          status == HttpStatus.tooManyRequests) {
        throw const ReleaseException('GitHub 限制了访问，请稍后重试。');
      }
      if (metadata || !response.isRedirect) {
        throw ReleaseException('GitHub 请求失败（HTTP $status），请稍后重试。');
      }
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location == null) break;
      uri = uri.resolve(location);
      const cdns = {
        'release-assets.githubusercontent.com',
        'objects.githubusercontent.com',
      };
      if (uri.scheme != 'https' ||
          !cdns.contains(uri.host) ||
          uri.userInfo.isNotEmpty ||
          uri.port != 443) {
        break;
      }
      await response.listen(null).cancel();
    }
    throw const ReleaseException('GitHub 更新包的下载跳转无效。');
  }
}
