import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

class AppUpdateInfo {
  final String latestVersion;
  final int latestBuild;
  final String apkUrl;
  final String notes;
  final bool hasUpdate;
  final String? sha256;

  const AppUpdateInfo({
    required this.latestVersion,
    required this.latestBuild,
    required this.apkUrl,
    required this.notes,
    required this.hasUpdate,
    this.sha256,
  });
}

class AppUpdateService {
  static const _channel = MethodChannel('com.cinemaparty/updater');
  static const defaultManifestUrl =
      'https://raw.githubusercontent.com/z4all2011-cpu/Cinema/main/update.json';
  static const defaultReleasesApiUrl =
      'https://api.github.com/repos/z4all2011-cpu/Cinema/releases/latest';

  Future<PackageInfo> getCurrentPackageInfo() => PackageInfo.fromPlatform();

  Future<AppUpdateInfo> checkForUpdate({String? customManifestUrl}) async {
    final pkg = await getCurrentPackageInfo();
    final currentBuild = int.tryParse(pkg.buildNumber) ?? 1;
    final currentVer = pkg.version;

    final manifestUrl = (customManifestUrl != null && customManifestUrl.trim().isNotEmpty)
        ? customManifestUrl.trim()
        : defaultManifestUrl;

    try {
      final res = await http.get(Uri.parse(manifestUrl)).timeout(const Duration(seconds: 12));
      if (res.statusCode == 200) {
        final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
        final ver = (jsonMap['version'] ?? currentVer).toString();
        final build = int.tryParse('${jsonMap['build'] ?? 0}') ?? 0;
        final apkUrl = (jsonMap['apkUrl'] ?? '').toString().trim();
        final notes = (jsonMap['notes'] ?? '').toString();
        final expectedSha256 = jsonMap['sha256']?.toString().trim();
        final newer = build > currentBuild || _isSemverNewer(ver, currentVer);
        return AppUpdateInfo(
          latestVersion: ver,
          latestBuild: build,
          apkUrl: apkUrl,
          notes: notes,
          hasUpdate: newer && apkUrl.isNotEmpty,
          sha256: (expectedSha256 != null && expectedSha256.isNotEmpty) ? expectedSha256 : null,
        );
      }
    } catch (_) {
      // التراجع التلقائي إلى GitHub Releases API
    }

    final relRes = await http
        .get(Uri.parse(defaultReleasesApiUrl), headers: {'Accept': 'application/vnd.github+json'})
        .timeout(const Duration(seconds: 12));

    if (relRes.statusCode != 200) {
      throw Exception('لا يوجد ملف update.json أو إصدار منشور حالياً (HTTP ${relRes.statusCode})');
    }

    final rel = jsonDecode(relRes.body) as Map<String, dynamic>;
    final tag = (rel['tag_name'] ?? '').toString().replaceFirst(RegExp(r'^[vV]'), '');
    final assets = (rel['assets'] as List?) ?? const [];
    final supportedAbis = await _getSupportedAbis();
    final apkUrl = selectApkUrlForAbis(assets, supportedAbis);

    return AppUpdateInfo(
      latestVersion: tag.isEmpty ? currentVer : tag,
      latestBuild: currentBuild,
      apkUrl: apkUrl,
      notes: (rel['body'] ?? '').toString(),
      hasUpdate: apkUrl.isNotEmpty && _isSemverNewer(tag, currentVer),
    );
  }

  /// يستعلم عن معالجات الهاتف المدعومة من الجسر الأصلي (أندرويد فقط)، مع احتياط آمن.
  Future<List<String>> _getSupportedAbis() async {
    if (!Platform.isAndroid) return const <String>['arm64-v8a'];
    try {
      final result = await _channel.invokeMethod<List<dynamic>>('getSupportedAbis');
      if (result == null || result.isEmpty) return const <String>['arm64-v8a'];
      return result.cast<String>().toList();
    } catch (_) {
      return const <String>['arm64-v8a'];
    }
  }

  /// يختار رابط ملف الـ .apk الأنسب لمعالجات الهاتف المدعومة.
  /// يرتب الاختيار حسب أولوية السيدز في [supportedAbis] (مثلاً arm64-v8a قبل armeabi-v7a قبل x86_64)،
  /// ثم يعود إلى ملف universel (`app-release.apk`) ثم أول ملف .apk إن لم يوجد توافق.
  static String selectApkUrlForAbis(List<dynamic> assets, List<String> supportedAbis) {
    final abiToUrl = <String, String>{};
    String? firstApkUrl;
    String? universalUrl;
    for (final a in assets) {
      if (a is! Map) continue;
      final name = (a['name'] ?? '').toString();
      final url = (a['browser_download_url'] ?? '').toString();
      if (!name.toLowerCase().endsWith('.apk') || url.isEmpty) continue;
      firstApkUrl ??= url;
      final lower = name.toLowerCase();
      if (lower.contains('universal') || name == 'app-release.apk') {
        universalUrl ??= url;
      }
      for (final abi in supportedAbis) {
        if (lower.contains(abi.toLowerCase())) {
          abiToUrl.putIfAbsent(abi, () => url);
          break;
        }
      }
    }
    // أولوية السيدرز المدعومة من الهاتف (ترتيب Build.SUPPORTED_ABIS)
    for (final abi in supportedAbis) {
      final url = abiToUrl[abi];
      if (url != null && url.isNotEmpty) return url;
    }
    // الاحتياط: ملف universel ثم أول ملف .apk وُجد
    if (universalUrl != null && universalUrl.isNotEmpty) return universalUrl;
    if (firstApkUrl != null && firstApkUrl.isNotEmpty) return firstApkUrl;
    return '';
  }

  String normalizeDirectApkUrl(String raw) {
    final trimmed = raw.trim();
    final driveMatch = RegExp(r'drive\.google\.com/file/d/([^/]+)').firstMatch(trimmed);
    if (driveMatch != null) {
      final id = driveMatch.group(1)!;
      return 'https://drive.usercontent.google.com/download?id=$id&export=download&confirm=t';
    }
    return trimmed;
  }

  Future<String> downloadAndInstallApk(
    String rawUrl, {
    void Function(double progress)? onProgress,
    String? expectedSha256,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('التثبيت التلقائي لملف APK متاح على Android فقط');
    }

    final updatesDir = await _channel.invokeMethod<String>('getUpdatesDir');
    if (updatesDir == null) throw Exception('تعذر الوصول لمجلد التحديثات');

    final url = normalizeDirectApkUrl(rawUrl);
    final req = http.Request('GET', Uri.parse(url));
    final client = http.Client();
    final outFile = File('$updatesDir/cinema-party-update.apk');

    try {
      final streamed = await client.send(req).timeout(const Duration(minutes: 5));
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw Exception('فشل تحميل ملف التحديث (HTTP ${streamed.statusCode})');
      }
      final contentType = (streamed.headers['content-type'] ?? '').toLowerCase();
      if (contentType.contains('text/html')) {
        throw Exception('الرابط أعاد صفحة ويب وليس ملف APK مباشر');
      }

      final total = streamed.contentLength ?? 0;
      var received = 0;
      Digest? computedDigest;
      final digestSink = _SingleDigestSink((d) => computedDigest = d);
      final shaInput = sha256.startChunkedConversion(digestSink);
      final sink = outFile.openWrite();
      try {
        await for (final chunk in streamed.stream) {
          sink.add(chunk);
          shaInput.add(chunk);
          received += chunk.length;
          if (total > 0 && onProgress != null) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
        shaInput.close();
      }

      final normalizedExpected = expectedSha256?.trim().toLowerCase();
      if (normalizedExpected != null && normalizedExpected.isNotEmpty) {
        final actual = computedDigest?.toString().toLowerCase();
        if (actual != normalizedExpected) {
          if (await outFile.exists()) await outFile.delete();
          throw Exception('فشل التحقق من سلامة التحديث (SHA-256 غير متطابق)');
        }
      }
    } finally {
      client.close();
    }

    final status = await _channel.invokeMethod<String>('installApk', {'path': outFile.path});
    return status ?? 'LAUNCHED';
  }

  static bool _isSemverNewer(String remote, String current) {
    final rParts = remote.split(RegExp(r'[^0-9]+')).where((e) => e.isNotEmpty).map(int.parse).toList();
    final cParts = current.split(RegExp(r'[^0-9]+')).where((e) => e.isNotEmpty).map(int.parse).toList();
    final len = rParts.length > cParts.length ? rParts.length : cParts.length;
    for (var i = 0; i < len; i++) {
      final r = i < rParts.length ? rParts[i] : 0;
      final c = i < cParts.length ? cParts[i] : 0;
      if (r > c) return true;
      if (r < c) return false;
    }
    return false;
  }
}

class _SingleDigestSink implements Sink<Digest> {
  final void Function(Digest) _onDigest;
  _SingleDigestSink(this._onDigest);

  @override
  void add(Digest data) => _onDigest(data);

  @override
  void close() {}
}
