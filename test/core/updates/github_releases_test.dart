import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:encry_immortals_ui/core/updates/github_releases.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _repo = 'tangthinker/encry-immortals-ui';
const _mac = 'Encry-Immortals-v2.10.0-macOS-universal.zip';
const _arm = 'Encry-Immortals-v2.10.0-macOS-arm64.zip';
const _exe = 'Encry-Immortals-2.10.0-Windows-x64.exe';
const _portable = 'Encry-Immortals-2.10.0-Windows-x64-portable.zip';
const _bytes = [1, 2, 3, 4, 5];
final _hash = sha256.convert(_bytes).toString();

Map<String, Object?> _asset(String name) => {
  'name': name,
  'size': _bytes.length,
  'state': 'uploaded',
  'digest': 'sha256:$_hash',
  'browser_download_url': 'https://untrusted.example/$name',
};

// 在本地 HTTP 服务器处理请求，保留 dart:io 的真实重定向、响应流与取消行为。
class _LocalClient extends Fake implements HttpClient {
  _LocalClient(this.client, this.port, this.requests);

  final HttpClient client;
  final int port;
  final List<Uri> requests;

  @override
  set connectionTimeout(Duration? timeout) =>
      client.connectionTimeout = timeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) {
    requests.add(url);
    return client.getUrl(Uri.http('127.0.0.1:$port', url.path));
  }

  @override
  void close({bool force = false}) => client.close(force: force);
}

void main() {
  final api = GitHubReleases();
  final requests = <Uri>[];
  final release = AppRelease(
    version: '2.10.0',
    fileName: _exe,
    size: _bytes.length,
    sha256: _hash,
  );
  late HttpServer server;
  late Directory temp;
  late Map<String, Object?> data;
  late void Function(HttpResponse) respond;

  setUp(() async {
    requests.clear();
    temp = await Directory.systemTemp.createTemp('releases-test-');
    data = {
      'tag_name': 'v2.10.0',
      'draft': false,
      'prerelease': false,
      'assets': [_asset(_mac), _asset(_arm), _asset(_exe), _asset(_portable)],
    };
    respond = (response) => response.write(jsonEncode(data));
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      respond(request.response);
      await request.response.close();
    });
  });

  tearDown(() async {
    await api.close();
    await server.close(force: true);
    await temp.delete(recursive: true);
  });

  Future<T> local<T>(Future<T> Function() operation) {
    final client = _LocalClient(HttpClient(), server.port, requests);
    return IOOverrides.runZoned(
      () => HttpOverrides.runZoned(operation, createHttpClient: (_) => client),
      getSystemTempDirectory: () => temp,
    );
  }

  Future<AppRelease?> check([
    UpdateTarget target = UpdateTarget.windowsInstaller,
    String current = '2.9.9+42',
  ]) => local(() => api.check(current, target));

  Future<File> download([void Function(double)? progress]) =>
      local(() => api.download(release, progress ?? (_) {}));

  final failed = throwsA(isA<ReleaseException>());

  test('只读固定仓库最新稳定版，按数字比较版本并精确选择四种资源', () async {
    for (final (target, file) in [
      (UpdateTarget.macosUniversal, _mac),
      (UpdateTarget.macosArm64, _arm),
      (UpdateTarget.windowsInstaller, _exe),
      (UpdateTarget.windowsPortable, _portable),
    ]) {
      final found = await check(target);
      expect(
        requests.last.toString(),
        'https://api.github.com/repos/$_repo/releases/latest',
      );
      expect(found?.version, '2.10.0');
      expect(found?.fileName, file);
      expect(found?.sha256, _hash);
      expect(found?.size, _bytes.length);
    }
    for (final version in ['2.10.0', '2.10.0+1', '2.10.1', '3.0.0']) {
      expect(await check(UpdateTarget.windowsInstaller, version), isNull);
    }
  });

  test('忽略草稿、预发布和非稳定标签', () async {
    data['draft'] = true;
    expect(await check(), isNull);
    data['draft'] = false;
    data['prerelease'] = true;
    expect(await check(), isNull);
    data['prerelease'] = false;
    for (final tag in ['v3.0.0-rc1', 'v3.0.0/other', 'v03.0.0', 'main']) {
      data['tag_name'] = tag;
      expect(await check(), isNull);
    }
  });

  test('arm64 可回退到通用包，其余平台不能混装', () async {
    data['assets'] = [_asset(_mac), _asset(_exe)];
    expect((await check(UpdateTarget.macosArm64))?.fileName, _mac);
    await expectLater(check(UpdateTarget.windowsPortable), failed);
    data['assets'] = [_asset(_arm), _asset(_portable), _asset('prefix-$_exe')];
    await expectLater(check(UpdateTarget.macosUniversal), failed);
    await expectLater(check(), failed);
  });

  test('拒绝未上传、缺少有效 SHA-256 和体积异常的资源', () async {
    for (final invalid in [
      {'state': 'open'},
      {'digest': null},
      {'digest': 'sha1:$_hash'},
      {'digest': 'sha256:bad'},
      {'size': 0},
      {'size': 1024 * 1024 * 1024},
    ]) {
      data['assets'] = [_asset(_exe)..addAll(invalid)];
      await expectLater(check(), failed);
    }
  });

  test('检查版本拒绝重定向、超大 JSON 和无效响应', () async {
    respond = (r) => r
      ..statusCode = 302
      ..headers.set('location', 'https://github.com/');
    await expectLater(check(), failed);
    respond = (r) => r.write(' ' * (1024 * 1024 + 1));
    await expectLater(check(), failed);
    respond = (r) => r.write('oops');
    await expectLater(check(), failed);
    respond = (r) => r.statusCode = 429;
    await expectLater(
      check(),
      throwsA(
        isA<ReleaseException>().having(
          (e) => e.message,
          'message',
          contains('限制'),
        ),
      ),
    );
  });

  test('仅从仓库确定路径下载，支持 GitHub CDN、进度及安装前复检', () async {
    const cdn = 'https://release-assets.githubusercontent.com/file?token=abc';
    final progress = <double>[];
    respond = (r) {
      if (requests.length == 1) {
        r.statusCode = 302;
        r.headers.set('location', cdn);
      } else {
        r.add(_bytes);
      }
    };
    final file = await download(progress.add);
    expect(requests.map((u) => u.toString()), [
      'https://github.com/$_repo/releases/download/v2.10.0/$_exe',
      cdn,
    ]);
    expect(p.basename(file.path), _exe);
    expect(await file.readAsBytes(), _bytes);
    expect(progress.last, 1.0);
    await file.writeAsBytes(_bytes.reversed.toList());
    await expectLater(release.verify(file), failed);
  });

  test('拒绝非 HTTPS、非标准端口、相似域名、凭据和无限重定向', () async {
    for (final url in [
      'http://objects.githubusercontent.com/file',
      'https://objects.githubusercontent.com:8443/file',
      'https://objects.githubusercontent.com.example/file',
      'https://user@objects.githubusercontent.com/file',
      'https://objects.githubusercontent.com/loop',
    ]) {
      requests.clear();
      respond = (r) {
        r.statusCode = 302;
        r.headers.set('location', url);
      };
      await expectLater(download(), failed);
      expect(requests, hasLength(url.endsWith('/loop') ? 4 : 1));
    }
  });

  test('截断、超长和校验失败均清理临时目录', () async {
    for (final bytes in [
      [1],
      [..._bytes, 6],
      _bytes.reversed.toList(),
    ]) {
      respond = (r) => r.add(bytes);
      await expectLater(download(), failed);
      expect(temp.listSync(), isEmpty);
    }
  });

  test('close 等待临时目录清理完成，取消后可重试', () async {
    respond = (r) => r.add(_bytes);
    final closed = Completer<void>();
    final canceled = expectLater(
      download((_) {
        expect(temp.listSync(), isNotEmpty);
        closed.complete(api.close());
      }),
      failed,
    );
    await closed.future;
    expect(temp.listSync(), isEmpty);
    await canceled;
    expect(await (await download()).readAsBytes(), _bytes);
  });
}
