class StremioCatalogRef {
  final String type;
  final String id;
  final String name;
  final bool supportsSearch;

  const StremioCatalogRef({
    required this.type,
    required this.id,
    required this.name,
    this.supportsSearch = false,
  });

  factory StremioCatalogRef.fromJson(Map<String, dynamic> json) {
    final extra = (json['extra'] as List?) ?? const [];
    final canSearch = extra.any(
      (e) => e is Map && e['name'] == 'search',
    );
    return StremioCatalogRef(
      type: (json['type'] ?? 'movie').toString(),
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? json['id'] ?? '').toString(),
      supportsSearch: canSearch,
    );
  }
}

class StremioAddon {
  final String id;
  final String name;
  final String version;
  final String description;
  final String manifestUrl;
  final String baseUrl;
  final List<String> resources;
  final List<String> types;
  final List<StremioCatalogRef> catalogs;

  const StremioAddon({
    required this.id,
    required this.name,
    required this.version,
    required this.description,
    required this.manifestUrl,
    required this.baseUrl,
    required this.resources,
    required this.types,
    required this.catalogs,
  });

  bool supportsResource(String name, String type) {
    if (!resources.contains(name)) return false;
    return types.isEmpty || types.contains(type);
  }

  factory StremioAddon.fromManifest(
    String manifestUrl,
    Map<String, dynamic> json,
  ) {
    final normalized = manifestUrl.replaceFirst(RegExp(r'/manifest\.json.*$'), '');
    final rawResources = (json['resources'] as List?) ?? const [];
    final parsedResources = rawResources.map((r) {
      if (r is String) return r;
      if (r is Map && r['name'] != null) return r['name'].toString();
      return '';
    }).where((r) => r.isNotEmpty).toList();

    final rawCatalogs = (json['catalogs'] as List?) ?? const [];
    return StremioAddon(
      id: (json['id'] ?? manifestUrl).toString(),
      name: (json['name'] ?? 'Addon').toString(),
      version: (json['version'] ?? '1.0.0').toString(),
      description: (json['description'] ?? '').toString(),
      manifestUrl: manifestUrl,
      baseUrl: normalized,
      resources: parsedResources,
      types: ((json['types'] as List?) ?? const []).map((e) => e.toString()).toList(),
      catalogs: rawCatalogs
          .whereType<Map<String, dynamic>>()
          .map(StremioCatalogRef.fromJson)
          .toList(),
    );
  }
}

class CatalogItem {
  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? description;
  final String? releaseInfo;

  const CatalogItem({
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.description,
    this.releaseInfo,
  });

  factory CatalogItem.fromJson(Map<String, dynamic> json) {
    return CatalogItem(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'movie').toString(),
      name: (json['name'] ?? 'بدون عنوان').toString(),
      poster: json['poster']?.toString(),
      description: json['description']?.toString(),
      releaseInfo: json['releaseInfo']?.toString(),
    );
  }
}

class EpisodeVideo {
  final String id;
  final String title;
  final int season;
  final int episode;
  final String? thumbnail;

  const EpisodeVideo({
    required this.id,
    required this.title,
    required this.season,
    required this.episode,
    this.thumbnail,
  });

  factory EpisodeVideo.fromJson(Map<String, dynamic> json) {
    return EpisodeVideo(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? json['name'] ?? '').toString(),
      season: int.tryParse((json['season'] ?? 1).toString()) ?? 1,
      episode: int.tryParse((json['episode'] ?? json['number'] ?? 1).toString()) ?? 1,
      thumbnail: json['thumbnail']?.toString(),
    );
  }
}

class MediaMeta {
  final String id;
  final String type;
  final String name;
  final String? poster;
  final String? background;
  final String? description;
  final String? releaseInfo;
  final List<EpisodeVideo> videos;

  const MediaMeta({
    required this.id,
    required this.type,
    required this.name,
    this.poster,
    this.background,
    this.description,
    this.releaseInfo,
    this.videos = const [],
  });

  factory MediaMeta.fromJson(Map<String, dynamic> json) {
    final rawVideos = (json['videos'] as List?) ?? const [];
    return MediaMeta(
      id: (json['id'] ?? '').toString(),
      type: (json['type'] ?? 'movie').toString(),
      name: (json['name'] ?? 'بدون عنوان').toString(),
      poster: json['poster']?.toString(),
      background: json['background']?.toString(),
      description: json['description']?.toString(),
      releaseInfo: json['releaseInfo']?.toString(),
      videos: rawVideos
          .whereType<Map<String, dynamic>>()
          .map(EpisodeVideo.fromJson)
          .toList(),
    );
  }
}

class StremioStream {
  final String addonName;
  final String name;
  final String title;
  final String? url;
  final String? infoHash;
  final int? fileIdx;
  final List<String> sources;

  const StremioStream({
    required this.addonName,
    required this.name,
    required this.title,
    this.url,
    this.infoHash,
    this.fileIdx,
    this.sources = const [],
  });

  bool get isTorrent => (infoHash != null && infoHash!.isNotEmpty) && (url == null || url!.isEmpty);

  String get qualityLabel {
    final combined = '$name $title';
    final match = RegExp(r'(2160p|4k|1080p|720p|480p|CAM|HDRip|WEB-?DL|BluRay)', caseSensitive: false)
        .firstMatch(combined);
    return match?.group(1)?.toUpperCase() ?? (isTorrent ? 'Torrent' : 'Direct');
  }

  int get seedersCount {
    final m = RegExp(r'👤\s*(\d+)').firstMatch(title);
    if (m != null) return int.tryParse(m.group(1)!) ?? 0;
    final alt = RegExp(r'seeds?\s*[:=]?\s*(\d+)', caseSensitive: false).firstMatch(title);
    return alt != null ? (int.tryParse(alt.group(1)!) ?? 0) : 0;
  }

  String? get sizeLabel {
    final m = RegExp(r'💾\s*([\d.]+\s*[GMKT]B)', caseSensitive: false).firstMatch(title);
    if (m != null) return m.group(1)?.trim();
    final alt = RegExp(r'\b(\d+(?:\.\d+)?\s*(?:GB|MB))\b', caseSensitive: false).firstMatch(title);
    return alt?.group(1)?.trim();
  }

  String get cleanFileName {
    final lines = title.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) return name;
    // استبعاد السطر الذي يحتوي فقط على الإحصائيات (👤 / 💾)
    final fileLines = lines.where((l) => !l.startsWith('👤') && !l.startsWith('💾')).toList();
    return fileLines.isNotEmpty ? fileLines.join(' • ') : lines.first;
  }

  String buildMagnetUri() {
    if (infoHash == null || infoHash!.isEmpty) return '';
    final buffer = StringBuffer('magnet:?xt=urn:btih:${infoHash!}');
    final trackers = <String>{};
    for (final src in sources) {
      if (src.startsWith('tracker:')) {
        trackers.add(src.substring('tracker:'.length));
      }
    }
    // إضافة متتبعات موثوقة دائماً لتسريع العثور على الميتاداتا والمصادر
    trackers.addAll(const [
      'udp://tracker.opentrackr.org:1337/announce',
      'udp://open.stealth.si:80/announce',
      'udp://tracker.torrent.eu.org:451/announce',
      'udp://exodus.desync.com:6969/announce',
      'udp://tracker.moeking.me:6969/announce',
      'udp://open.demonii.com:1337/announce',
    ]);
    for (final tr in trackers) {
      buffer.write('&tr=${Uri.encodeComponent(tr)}');
    }
    return buffer.toString();
  }

  Map<String, dynamic> toPayload({String? displayName}) => {
        'addonName': addonName,
        'name': displayName ?? name,
        'title': title,
        'url': url,
        'infoHash': infoHash,
        'fileIdx': fileIdx,
        'sources': sources,
      };

  factory StremioStream.fromJson(
    String addonName,
    Map<String, dynamic> json,
  ) {
    return StremioStream(
      addonName: addonName,
      name: (json['name'] ?? addonName).toString(),
      title: (json['title'] ?? json['description'] ?? json['name'] ?? 'مصدر فيديو').toString(),
      url: json['url']?.toString(),
      infoHash: json['infoHash']?.toString(),
      fileIdx: json['fileIdx'] is int ? json['fileIdx'] as int : int.tryParse('${json['fileIdx']}'),
      sources: ((json['sources'] as List?) ?? const []).map((e) => e.toString()).toList(),
    );
  }
}

class StremioSubtitle {
  final String id;
  final String url;
  final String lang;

  const StremioSubtitle({
    required this.id,
    required this.url,
    required this.lang,
  });

  factory StremioSubtitle.fromJson(Map<String, dynamic> json) {
    return StremioSubtitle(
      id: (json['id'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      lang: (json['lang'] ?? 'unknown').toString(),
    );
  }
}
