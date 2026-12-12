import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../models/stremio_models.dart';

class TorrentProgress {
  final double progress;
  final int bufferProgress;
  final int seeds;
  final int downloadSpeedBytes;

  const TorrentProgress({
    this.progress = 0,
    this.bufferProgress = 0,
    this.seeds = 0,
    this.downloadSpeedBytes = 0,
  });

  String get formattedSpeed {
    if (downloadSpeedBytes >= 1024 * 1024) {
      return '${(downloadSpeedBytes / (1024 * 1024)).toStringAsFixed(1)} MB/s';
    }
    return '${(downloadSpeedBytes / 1024).toStringAsFixed(0)} KB/s';
  }
}

/// خدمة تجريدية لتحويل أي StremioStream إلى رابط قابل للتشغيل:
/// - الروابط المباشرة (HTTPS/HTTP) تعمل على Android و iOS مباشرة.
/// - روابط التورنت (infoHash) تعمل محلياً على Android عبر TorrentStream،
///   ومعزولة عبر واجهة واضحة لتسهيل ربط محرك iOS أو Debrid مستقبلاً.
class StreamResolverService {
  static const _methodChannel = MethodChannel('com.cinemaparty/torrent');
  static const _eventChannel = EventChannel('com.cinemaparty/torrent_events');

  final _progressController = StreamController<TorrentProgress>.broadcast();
  StreamSubscription? _nativeSub;
  Completer<String>? _readyCompleter;

  Stream<TorrentProgress> get progressStream => _progressController.stream;

  void _ensureNativeListener() {
    if (_nativeSub != null || !Platform.isAndroid) return;
    _nativeSub = _eventChannel.receiveBroadcastStream().listen((dynamic event) {
      if (event is! Map) return;
      final type = event['event']?.toString();
      if (type == 'progress') {
        _progressController.add(
          TorrentProgress(
            progress: (event['progress'] as num?)?.toDouble() ?? 0,
            bufferProgress: (event['bufferProgress'] as num?)?.toInt() ?? 0,
            seeds: (event['seeds'] as num?)?.toInt() ?? 0,
            downloadSpeedBytes: (event['downloadSpeed'] as num?)?.toInt() ?? 0,
          ),
        );
      } else if (type == 'ready') {
        final url = event['url']?.toString();
        if (url != null && _readyCompleter != null && !_readyCompleter!.isCompleted) {
          _readyCompleter!.complete(url);
        }
      } else if (type == 'error') {
        final msg = event['message']?.toString() ?? 'فشل بث التورنت';
        if (_readyCompleter != null && !_readyCompleter!.isCompleted) {
          _readyCompleter!.completeError(Exception(msg));
        }
      }
    });
  }

  static bool isYouTubeUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 'youtu.be' ||
        host.endsWith('.youtu.be') ||
        host == 'youtube.com' ||
        host.endsWith('.youtube.com');
  }

  static bool isGoogleDriveUrl(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return host == 'drive.google.com' || host == 'docs.google.com';
  }

  static String normalizeDirectVideoUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    final driveMatch = RegExp(
      r'https?://drive\.google\.com/(?:file/d/|open\?id=|uc\?id=)([a-zA-Z0-9_-]+)',
    ).firstMatch(trimmed);
    if (driveMatch != null) {
      final id = driveMatch.group(1)!;
      return 'https://drive.usercontent.google.com/download?id=$id&export=download&confirm=t';
    }
    return trimmed;
  }

  Future<String> _resolveYouTubeUrl(String url) async {
    final yt = YoutubeExplode();
    try {
      final rawId = VideoId.parseVideoId(url);
      if (rawId == null) {
        throw Exception('تعذر استخراج معرّف فيديو يوتيوب من الرابط');
      }
      final videoId = VideoId(rawId);
      final manifest = await yt.videos.streamsClient.getManifest(videoId);
      final muxed = manifest.muxed.toList()
        ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
      if (muxed.isNotEmpty) {
        return muxed.first.url.toString();
      }
      final hlsUrl = await yt.videos.streamsClient.getHttpLiveStreamUrl(videoId);
      if (hlsUrl.isNotEmpty) {
        return hlsUrl;
      }
      throw Exception('لم يتم العثور على بث قابل للتشغيل لهذا الفيديو');
    } finally {
      yt.close();
    }
  }

  Future<String> resolvePlayableUrl(StremioStream stream) async {
    if (!stream.isTorrent && stream.url != null && stream.url!.isNotEmpty) {
      await stopTorrent();
      final rawUrl = stream.url!.trim();
      if (isYouTubeUrl(rawUrl)) {
        return _resolveYouTubeUrl(rawUrl);
      }
      return normalizeDirectVideoUrl(rawUrl);
    }

    final magnet = stream.buildMagnetUri();
    if (magnet.isEmpty) {
      throw Exception('مصدر الفيديو لا يحتوي على رابط أو infoHash صالح');
    }

    if (Platform.isAndroid) {
      _ensureNativeListener();
      _readyCompleter = Completer<String>();
      await _methodChannel.invokeMethod('startStream', {
        'uri': magnet,
        'fileIdx': stream.fileIdx,
      });
      return _readyCompleter!.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () => throw Exception('انتهت مهلة العثور على مصادر (Peers) للتورنت'),
      );
    }

    if (Platform.isIOS) {
      throw UnsupportedError(
        'بث التورنت المباشر قيد التجهيز لنسخة iOS؛ استخدم حالياً إضافة تدعم روابط HTTPS/Debrid.',
      );
    }

    throw UnsupportedError('المنصة الحالية لا تدعم بث التورنت المدمج');
  }

  Future<void> stopTorrent() async {
    if (_readyCompleter != null && !_readyCompleter!.isCompleted) {
      _readyCompleter!.completeError(Exception('تم إيقاف البث'));
    }
    _readyCompleter = null;
    if (Platform.isAndroid) {
      try {
        await _methodChannel.invokeMethod('stopStream');
      } catch (_) {}
    }
  }

  void dispose() {
    _nativeSub?.cancel();
    _progressController.close();
  }
}
