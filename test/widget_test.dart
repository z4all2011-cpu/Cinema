import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;
import 'package:flutter_test/flutter_test.dart';
import 'package:cinema_party_app/models/stremio_models.dart';
import 'package:cinema_party_app/services/app_update_service.dart';
import 'package:cinema_party_app/services/stremio_service.dart';
import 'package:cinema_party_app/services/watch_party_sync_service.dart';

void main() {
  test('StremioService normalizes stremio:// and manifest URLs', () {
    final service = StremioService();
    expect(
      service.normalizeManifestUrl('stremio://torrentio.strem.fun/manifest.json'),
      'https://torrentio.strem.fun/manifest.json',
    );
    expect(
      service.normalizeManifestUrl('https://v3-cinemeta.strem.io'),
      'https://v3-cinemeta.strem.io/manifest.json',
    );
  });

  test('StremioStream builds magnet URI with trackers from infoHash', () {
    const stream = StremioStream(
      addonName: 'Torrentio',
      name: '1080p',
      title: 'Test Movie',
      infoHash: 'ABCDEF1234567890ABCDEF1234567890ABCDEF12',
    );
    final magnet = stream.buildMagnetUri();
    expect(stream.isTorrent, isTrue);
    expect(magnet, startsWith('magnet:?xt=urn:btih:ABCDEF1234567890'));
    expect(magnet, contains('&tr='));
  });

  test('StremioStream parses Torrentio quality, seeders, size, and clean file name', () {
    const stream = StremioStream(
      addonName: 'Torrentio',
      name: 'Torrentio\n1080p',
      title: 'From.S01E01.1080p.WEB-DL\n👤 142 💾 1.85 GB ⚙️ EZTV',
      infoHash: 'ABCDEF1234567890ABCDEF1234567890ABCDEF12',
    );
    expect(stream.qualityLabel, '1080P');
    expect(stream.seedersCount, 142);
    expect(stream.sizeLabel, '1.85 GB');
    expect(stream.cleanFileName, contains('From.S01E01.1080p.WEB-DL'));
  });

  test('StremioService includes Cinemeta IMDb and Torrentio in defaults', () {
    expect(StremioService.defaultAddonUrls, contains('https://v3-cinemeta.strem.io/manifest.json'));
    expect(StremioService.defaultAddonUrls, contains('https://torrentio.strem.fun/manifest.json'));
  });

  test('WatchPartySyncService generates 6-char room codes', () {
    final code = WatchPartySyncService.generateRoomCode();
    expect(code.length, 6);
    expect(RegExp(r'^[A-Z0-9]{6}$').hasMatch(code), isTrue);
  });

  test('AppUpdateService converts Google Drive share links to direct download', () {
    final svc = AppUpdateService();
    expect(
      svc.normalizeDirectApkUrl('https://drive.google.com/file/d/19X7o1x0nItg4-1KuMcLMwA3S9fGd_NN2/view?usp=drivesdk'),
      'https://drive.usercontent.google.com/download?id=19X7o1x0nItg4-1KuMcLMwA3S9fGd_NN2&export=download&confirm=t',
    );
  });

  test('StremioService.compareStreams sorts streams by seeders then quality', () {
    final dead4k = StremioStream(
      addonName: 'A',
      name: '4K',
      title: 'Movie 👤 0 💾 10 GB',
      infoHash: 'dead',
    );
    final seeder720 = StremioStream(
      addonName: 'B',
      name: '720p',
      title: 'Movie 👤 5 💾 1 GB',
      infoHash: 'a',
    );
    final seeder1080 = StremioStream(
      addonName: 'C',
      name: '1080p',
      title: 'Movie 👤 5 💾 2 GB',
      infoHash: 'b',
    );
    final direct = StremioStream(
      addonName: 'D',
      name: 'Direct',
      title: 'Direct Stream',
      url: 'https://example.com/video.mp4',
    );

    final list = [dead4k, direct, seeder720, seeder1080]..sort(StremioService.compareStreams);

    // أعلى سيدرز أولاً، وعند التعادل تُفضَّل الدقة الأعلى (1080p قبل 720p)
    expect(list.first, seeder1080);
    expect(list[1], seeder720);
    // البث الميت والروابط المباشرة (صفر سيدر) في الأسفل، لكنها تبقى صالحة للاستخدام
    expect(list.last, direct);
    expect(list.length, 4);
    expect(list.any((s) => s.url != null), isTrue);
  });

  test('StremioService caches catalog/search results in memory (~10 min TTL key)', () async {
    int callCount = 0;
    final responses = <String, String>{
      'https://v3-cinemeta.strem.io/catalog/movie/top.json': jsonEncode({
        'metas': [
          {'id': 'tt1', 'type': 'movie', 'name': 'Movie One', 'poster': 'https://example.com/p1.jpg'},
        ],
      }),
    };
    final client = http_testing.MockClient((request) async {
      callCount++;
      final body = responses[request.url.toString()];
      if (body == null) throw Exception('لا يوجد استجابة وهمية للرابط: ${request.url}');
      return http.Response(body, 200);
    });
    final service = StremioService(client: client);
    final addon = const StremioAddon(
      id: 'com.linvo.cinemeta',
      name: 'Cinemeta (IMDb)',
      version: '3.0.13',
      description: 'IMDb movies and series catalog',
      manifestUrl: 'https://v3-cinemeta.strem.io/manifest.json',
      baseUrl: 'https://v3-cinemeta.strem.io',
      resources: ['catalog', 'meta'],
      types: ['movie', 'series'],
      catalogs: [
        StremioCatalogRef(type: 'movie', id: 'top', name: 'Popular', supportsSearch: true),
      ],
    );

    final first = await service.fetchCatalog(addon: addon, type: 'movie', catalogId: 'top');
    final second = await service.fetchCatalog(addon: addon, type: 'movie', catalogId: 'top');

    expect(first.length, 1);
    expect(first.first.name, 'Movie One');
    // النتيجة الثانية تُخدم من الذاكرة المؤقتة دون طلب شبكة جديد
    expect(second, equals(first));
    expect(callCount, 1);

    // استعلام بحث مختلف يُخزَّن بمفتاح منفصل
    final searchUrl =
        'https://v3-cinemeta.strem.io/catalog/movie/top/search=${Uri.encodeComponent('أه')}.json';
    responses[searchUrl] = jsonEncode({'metas': []});
    final searchResult = await service.fetchCatalog(
      addon: addon,
      type: 'movie',
      catalogId: 'top',
      search: 'أه',
    );
    expect(searchResult, isEmpty);
    expect(callCount, 2);

    // الإعادة القسرية تتجاوز الذاكرة المؤقتة وتعيد طلب الشبكة
    await service.fetchCatalog(addon: addon, type: 'movie', catalogId: 'top', forceRefresh: true);
    expect(callCount, 3);
  });

  final abisAssets = [
    {
      'name': 'app-armeabi-v7a.apk',
      'browser_download_url': 'https://github.com/z4all2011-cpu/Cinema/releases/download/v1.0.2/app-armeabi-v7a.apk',
    },
    {
      'name': 'app-arm64-v8a.apk',
      'browser_download_url': 'https://github.com/z4all2011-cpu/Cinema/releases/download/v1.0.2/app-arm64-v8a.apk',
    },
    {
      'name': 'app-x86_64.apk',
      'browser_download_url': 'https://github.com/z4all2011-cpu/Cinema/releases/download/v1.0.2/app-x86_64.apk',
    },
    {
      'name': 'app-release.apk',
      'browser_download_url': 'https://github.com/z4all2011-cpu/Cinema/releases/download/v1.0.2/app-release.apk',
    },
  ];

  test('AppUpdateService.selectApkUrlForAbis picks arm64-v8a for 64-bit devices', () {
    final url = AppUpdateService.selectApkUrlForAbis(abisAssets, ['arm64-v8a', 'armeabi-v7a']);
    expect(url, contains('app-arm64-v8a.apk'));
  });

  test('AppUpdateService.selectApkUrlForAbis picks armeabi-v7a for 32-bit devices', () {
    final url = AppUpdateService.selectApkUrlForAbis(abisAssets, ['armeabi-v7a']);
    expect(url, contains('app-armeabi-v7a.apk'));
  });

  test('AppUpdateService.selectApkUrlForAbis falls back to app-release.apk', () {
    final noX86Assets = abisAssets.where((a) => (a['name'] as String).contains('x86_64') == false).toList();
    final url = AppUpdateService.selectApkUrlForAbis(noX86Assets, ['x86_64']);
    expect(url, contains('app-release.apk'));
  });

  test('AppUpdateService.selectApkUrlForAbis falls back to first apk when no match', () {
    final onlyV7a = [
      {
        'name': 'app-armeabi-v7a.apk',
        'browser_download_url': 'https://github.com/z4all2011-cpu/Cinema/releases/download/v1.0.2/app-armeabi-v7a.apk',
      },
    ];
    final url = AppUpdateService.selectApkUrlForAbis(onlyV7a, ['x86_64']);
    expect(url, contains('app-armeabi-v7a.apk'));
  });

  test('AppUpdateService.selectApkUrlForAbis returns empty for no assets', () {
    final url = AppUpdateService.selectApkUrlForAbis(<dynamic>[], ['arm64-v8a']);
    expect(url, isEmpty);
  });
}
