import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/stremio_models.dart';

class _CachedCatalog {
  final List<CatalogItem> items;
  final DateTime expiry;
  _CachedCatalog(this.items, this.expiry);
  bool get isExpired => DateTime.now().isAfter(expiry);
}

class StremioService {
  static const _prefsKey = 'stremio_addon_urls_v2';

  static const defaultAddonUrls = [
    'https://v3-cinemeta.strem.io/manifest.json',
    'https://torrentio.strem.fun/manifest.json',
    'https://opensubtitles-v3.strem.io/manifest.json',
  ];

  /// مدة بقاء نتائج المجلدات/البحث في ذاكرة التخزين المؤقت (حوالي 10 دقائق).
  static const Duration _catalogTtl = Duration(minutes: 10);
  final Map<String, _CachedCatalog> _catalogCache = {};

  /// مفتاح التخزين المؤقت لكل مجموعة من نتائج المجلد/البحث.
  String _catalogCacheKey(String baseUrl, String type, String catalogId, String? search) =>
      '$baseUrl|$type|$catalogId|${search ?? ''}';

  /// مسح ذاكرة التخزين المؤقت للمجلدات (يُستخدم عند الإعادة القسرية بعد خطأ).
  void clearCatalogCache() => _catalogCache.clear();

  final http.Client _client;
  StremioService({http.Client? client}) : _client = client ?? http.Client();
  final List<StremioAddon> _addons = [];

  List<StremioAddon> get addons => List.unmodifiable(_addons);

  String normalizeManifestUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.startsWith('stremio://')) {
      trimmed = 'https://${trimmed.substring('stremio://'.length)}';
    }
    if (!trimmed.endsWith('manifest.json') && !trimmed.contains('manifest.json?')) {
      trimmed = trimmed.endsWith('/') ? '${trimmed}manifest.json' : '$trimmed/manifest.json';
    }
    return trimmed;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? <String>[];
    final urls = <String>[
      ...defaultAddonUrls,
      ...saved.where((u) => !defaultAddonUrls.contains(u)),
    ];

    _addons.clear();
    await Future.wait(urls.map((url) async {
      try {
        final addon = await fetchManifest(url);
        _addons.add(addon);
      } catch (_) {
        final fallback = _fallbackBuiltinAddon(url);
        if (fallback != null) _addons.add(fallback);
      }
    }));
    await _persistUrls();
  }

  StremioAddon? _fallbackBuiltinAddon(String url) {
    if (url.contains('v3-cinemeta.strem.io')) {
      return const StremioAddon(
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
          StremioCatalogRef(type: 'series', id: 'top', name: 'Popular', supportsSearch: true),
        ],
      );
    }
    if (url.contains('torrentio.strem.fun')) {
      return const StremioAddon(
        id: 'com.stremio.torrentio.addon',
        name: 'Torrentio',
        version: '0.0.14',
        description: 'Provides torrent streams from scraped torrent providers',
        manifestUrl: 'https://torrentio.strem.fun/manifest.json',
        baseUrl: 'https://torrentio.strem.fun',
        resources: ['stream'],
        types: ['movie', 'series'],
        catalogs: [],
      );
    }
    return null;
  }

  Future<void> _persistUrls() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _prefsKey,
      _addons.map((a) => a.manifestUrl).toList(),
    );
  }

  Future<StremioAddon> fetchManifest(String rawUrl) async {
    final url = normalizeManifestUrl(rawUrl);
    final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('فشل تحميل الإضافة (HTTP ${res.statusCode})');
    }
    final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
    return StremioAddon.fromManifest(url, jsonMap);
  }

  Future<StremioAddon> addAddon(String rawUrl) async {
    final addon = await fetchManifest(rawUrl);
    _addons.removeWhere((a) => a.manifestUrl == addon.manifestUrl || a.id == addon.id);
    _addons.add(addon);
    await _persistUrls();
    return addon;
  }

  Future<void> removeAddon(StremioAddon addon) async {
    _addons.removeWhere((a) => a.manifestUrl == addon.manifestUrl);
    await _persistUrls();
  }

  Future<List<CatalogItem>> fetchCatalog({
    required StremioAddon addon,
    required String type,
    required String catalogId,
    String? search,
    bool forceRefresh = false,
  }) async {
    final cacheKey = _catalogCacheKey(addon.baseUrl, type, catalogId, search);
    if (!forceRefresh) {
      final cached = _catalogCache[cacheKey];
      if (cached != null && !cached.isExpired) return cached.items;
    }

    final path = (search != null && search.trim().isNotEmpty)
        ? '${addon.baseUrl}/catalog/$type/$catalogId/search=${Uri.encodeComponent(search.trim())}.json'
        : '${addon.baseUrl}/catalog/$type/$catalogId.json';
    final res = await _client.get(Uri.parse(path)).timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) return [];
    final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
    final metas = (jsonMap['metas'] as List?) ?? const [];
    final items = metas
        .whereType<Map<String, dynamic>>()
        .map(CatalogItem.fromJson)
        .toList();
    _catalogCache[cacheKey] = _CachedCatalog(items, DateTime.now().add(_catalogTtl));
    return items;
  }

  Future<MediaMeta?> fetchMeta(String type, String id) async {
    final candidates = _addons.where((a) => a.supportsResource('meta', type)).toList();
    for (final addon in candidates) {
      try {
        final url = '${addon.baseUrl}/meta/$type/${Uri.encodeComponent(id)}.json';
        final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
        if (res.statusCode != 200) continue;
        final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
        final meta = jsonMap['meta'];
        if (meta is Map<String, dynamic>) {
          return MediaMeta.fromJson(meta);
        }
      } catch (_) {
        // تجربة الإضافة التالية
      }
    }
    return null;
  }

  Future<List<StremioStream>> fetchStreams(String type, String id) async {
    final candidates = _addons.where((a) => a.supportsResource('stream', type)).toList();
    final results = await Future.wait(candidates.map((addon) async {
      try {
        final url = '${addon.baseUrl}/stream/$type/${Uri.encodeComponent(id)}.json';
        final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 25));
        if (res.statusCode != 200) return <StremioStream>[];
        final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
        final streams = (jsonMap['streams'] as List?) ?? const [];
        return streams
            .whereType<Map<String, dynamic>>()
            .map((s) => StremioStream.fromJson(addon.name, s))
            .where((s) => (s.url != null && s.url!.isNotEmpty) || (s.infoHash != null && s.infoHash!.isNotEmpty))
            .toList();
      } catch (_) {
        return <StremioStream>[];
      }
    }));
    final all = results.expand((list) => list).toList();
    // السيدرز الأعلى أولاً؛ البث الميت (0 سيدر) يؤخر للأسفل؛ عند التعادل تُفضَّل الدقة الأعلى.
    all.sort(compareStreams);
    return all;
  }

  Future<List<StremioSubtitle>> fetchSubtitles(String type, String id) async {
    final candidates = _addons.where((a) => a.supportsResource('subtitles', type)).toList();
    final results = await Future.wait(candidates.map((addon) async {
      try {
        final url = '${addon.baseUrl}/subtitles/$type/${Uri.encodeComponent(id)}.json';
        final res = await _client.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
        if (res.statusCode != 200) return <StremioSubtitle>[];
        final jsonMap = jsonDecode(res.body) as Map<String, dynamic>;
        final subs = (jsonMap['subtitles'] as List?) ?? const [];
        return subs
            .whereType<Map<String, dynamic>>()
            .map(StremioSubtitle.fromJson)
            .where((s) => s.url.isNotEmpty)
            .toList();
      } catch (_) {
        return <StremioSubtitle>[];
      }
    }));

    final all = results.expand((list) => list).toList();
    // ترتيب العربية والإنجليزية في المقدمة
    all.sort((a, b) {
      int score(String lang) {
        final l = lang.toLowerCase();
        if (l.startsWith('ara') || l == 'ar') return 0;
        if (l.startsWith('eng') || l == 'en') return 1;
        return 2;
      }
      return score(a.lang).compareTo(score(b.lang));
    });
    return all;
  }

  /// يقارن بين مصادر البث لترتيب عرضها:
  /// السيدرز الأعلى أولاً، ثم البث ذو الدقة الأعلى عند تساوي السيدرز.
  /// البث الميت (صفر سيدر) يؤخر إلى الأسفل مع بقاء الروابط المباشرة صالحة للعمل.
  static int compareStreams(StremioStream a, StremioStream b) {
    if (a.seedersCount != b.seedersCount) {
      return b.seedersCount.compareTo(a.seedersCount);
    }
    return _qualityRank(b).compareTo(_qualityRank(a));
  }

  static int _qualityRank(StremioStream s) {
    final q = s.qualityLabel.toUpperCase();
    if (q.contains('2160') || q.contains('4K')) return 4;
    if (q.contains('1080')) return 3;
    if (q.contains('720')) return 2;
    if (q.contains('480')) return 1;
    return 0;
  }

  void dispose() {
    _client.close();
  }
}
