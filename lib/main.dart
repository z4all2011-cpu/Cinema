import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:share_plus/share_plus.dart';
import 'package:app_links/app_links.dart';
import 'models/stremio_models.dart';
import 'screens/media_detail_sheet.dart';
import 'services/app_update_service.dart';
import 'services/break_game_controller.dart';
import 'services/stremio_service.dart';
import 'services/stream_resolver_service.dart';
import 'services/watch_party_sync_service.dart';
import 'widgets/break_game_tab.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const CinemaPartyApp());
}

class CinemaPartyApp extends StatelessWidget {
  const CinemaPartyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'سينما بارتي',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B0B0F),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7C3AED),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: const HomeWatchPartyScreen(),
    );
  }
}

class HomeWatchPartyScreen extends StatefulWidget {
  const HomeWatchPartyScreen({super.key});

  @override
  State<HomeWatchPartyScreen> createState() => _HomeWatchPartyScreenState();
}

class _HomeWatchPartyScreenState extends State<HomeWatchPartyScreen> {
  final _stremio = StremioService();
  final _resolver = StreamResolverService();
  final _sync = WatchPartySyncService();
  final _updater = AppUpdateService();
  late final _breakGame = BreakGameController(sync: _sync);

  late final Player _player = Player(
    configuration: const PlayerConfiguration(
      bufferSize: 32 * 1024 * 1024,
    ),
  );
  late final VideoController _videoController = VideoController(
    _player,
    configuration: const VideoControllerConfiguration(
      hwdec: 'no', // فك تشفير برمجي لتجنب تشوه الألوان على معالجات أندرويد/سامسونج
    ),
  );
  bool _safeColorMode = true;
  int _playRequestToken = 0;

  final _searchController = TextEditingController();
  final _addonController = TextEditingController();
  final _directLinkController = TextEditingController();
  final _chatController = TextEditingController();

  int _tabIndex = 0;
  String _selectedType = 'movie';
  StremioAddon? _selectedCatalogAddon;
  StremioCatalogRef? _selectedCatalog;
  List<CatalogItem> _catalogItems = [];
  bool _loadingCatalog = false;
  String? _catalogError;

  bool _resolvingStream = false;
  final ValueNotifier<TorrentProgress?> _torrentProgress = ValueNotifier(null);
  String? _nowPlayingTitle;
  String? _currentMediaType;
  String? _currentMediaId;
  StremioStream? _currentStream;

  String? _baseSubtitleContent;
  double _subtitleOffsetSec = 0.0;
  double _subtitleSize = 1.0; // مضاعف حجم الترجمة (1.0 = طبيعي)
  int _subFileSeq = 0;
  File? _lastSubFile;

  // مقياس سرعة الإنترنت (ValueNotifier لتجنب إعادة بناء الشاشة كاملة كل ثانية)
  final ValueNotifier<String> _networkSpeedText = ValueNotifier('لا يوجد تحميل نشط');
  bool _isBuffering = false;
  bool _isPlaying = false;

  bool _isRemoteAction = false;
  Timer? _remoteLockTimer;
  Timer? _driftTimer;
  Timer? _startupUpdateTimer;
  AppUpdateInfo? _availableUpdate;
  final List<StreamSubscription> _subs = [];

  // دعوة الغرفة التلقائية — منع التكرار عند إعادة البناء
  String? _lastAutoSharedRoomId;
  String? _pendingRoomId;
  bool _isAppReady = false;
  bool _isHandlingDeepLink = false;
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSub;

  @override
  void initState() {
    super.initState();
    _initAll();
  }

  Future<void> _initAll() async {
    await _configureAndroidAudioAndNetwork();
    await _stremio.init();
    unawaited(_breakGame.init());
    _pickDefaultCatalog();

    _subs.add(_resolver.progressStream.listen((p) {
      if (!mounted) return;
      _torrentProgress.value = p;
      _networkSpeedText.value = p.formattedSpeed;
    }));

    _subs.add(_player.stream.buffering.listen((buffering) {
      if (mounted && _isBuffering != buffering) {
        setState(() => _isBuffering = buffering);
      }
    }));

    _subs.add(_sync.events.listen(_handleSyncEvent));

    _subs.add(_player.stream.playing.listen((playing) {
      if (mounted && _isPlaying != playing) {
        setState(() => _isPlaying = playing);
      }
      if (_isRemoteAction || !_sync.canControlPlayback) return;
      _sync.sendEvent({
        'type': 'sync',
        'action': playing ? 'play' : 'pause',
        'posMs': _player.state.position.inMilliseconds,
      });
    }));

    _subs.add(_player.stream.error.listen((err) {
      if (err.isNotEmpty) _showToast('خطأ في المشغل: $err');
    }));

    _driftTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_sync.connectionState.value != RoomConnectionState.connected) return;
      if (!_sync.isHost || _currentStream == null || !_player.state.playing) return;
      _sync.sendEvent({
        'type': 'drift_check',
        'posMs': _player.state.position.inMilliseconds,
      });
    });

    await _initDeepLinks();

    _isAppReady = true;
    if (_pendingRoomId != null) {
      unawaited(_handlePendingRoom());
    }

    _startupUpdateTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_checkForUpdateSilently());
    });

    await _loadCatalog();
  }

  Future<void> _configureAndroidAudioAndNetwork() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      // تحويل الصوت متعدد القنوات (AC3/EAC3/DTS 5.1) إلى ستيريو ومنع خطأ Error decoding audio
      await platform.setProperty('audio-channels', 'stereo');
      await platform.setProperty('audio-spdif', '');
      await platform.setProperty('ao', 'audiotrack,opensles');
      await platform.setProperty('network-timeout', '30');
      await platform.setProperty('demuxer-readahead-secs', '20');
      await platform.setProperty('sub-visibility', 'yes');
      await platform.setProperty('hwdec', _safeColorMode ? 'no' : 'mediacodec-copy');
    } catch (_) {}
  }

  Future<void> _toggleColorMode() async {
    _safeColorMode = !_safeColorMode;
    final platform = _player.platform;
    if (platform is NativePlayer) {
      await platform.setProperty('hwdec', _safeColorMode ? 'no' : 'mediacodec-copy');
    }
    if (mounted) {
      setState(() {});
      _showToast(_safeColorMode ? 'تم تفعيل وضع الألوان الدقيقة' : 'تم تفعيل تسريع الهاردوير (mediacodec-copy)');
    }
  }

  void _pickDefaultCatalog() {
    for (final addon in _stremio.addons) {
      for (final cat in addon.catalogs) {
        if (cat.type == _selectedType) {
          _selectedCatalogAddon = addon;
          _selectedCatalog = cat;
          return;
        }
      }
    }
    _selectedCatalogAddon = null;
    _selectedCatalog = null;
  }

  Future<void> _loadCatalog({String? search, bool forceRefresh = false}) async {
    final addon = _selectedCatalogAddon;
    final cat = _selectedCatalog;
    if (addon == null || cat == null) {
      setState(() {
        _catalogItems = [];
        _catalogError = null;
      });
      return;
    }
    setState(() {
      _loadingCatalog = true;
      _catalogError = null;
    });
    try {
      final items = await _stremio.fetchCatalog(
        addon: addon,
        type: cat.type,
        catalogId: cat.id,
        search: search,
        forceRefresh: forceRefresh,
      );
      if (mounted) {
        setState(() {
          _catalogItems = items;
          _catalogError = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _catalogItems = [];
          _catalogError = _formatCatalogError(e);
        });
      }
      _showToast(_catalogError!);
    } finally {
      if (mounted) {
        setState(() => _loadingCatalog = false);
      }
    }
  }

  String _formatCatalogError(Object e) {
    if (e is TimeoutException) {
      return 'انتهت مهلة تحميل القائمة. تأكد من اتصالك بالإنترنت وحاول مرة أخرى.';
    }
    return 'تعذر تحميل القائمة: $e';
  }

  Future<void> _handleLibrarySearch(String query) async {
    final trimmed = query.trim();
    if (RegExp(r'^tt\d{5,}$').hasMatch(trimmed)) {
      setState(() => _loadingCatalog = true);
      try {
        final meta = await _stremio.fetchMeta(_selectedType, trimmed);
        if (meta != null && mounted) {
          setState(() {
            _catalogItems = [
              CatalogItem(
                id: meta.id,
                type: meta.type,
                name: meta.name,
                poster: meta.poster,
                description: meta.description,
                releaseInfo: meta.releaseInfo,
              ),
            ];
          });
          return;
        }
      } finally {
        if (mounted) setState(() => _loadingCatalog = false);
      }
    }
    await _loadCatalog(search: trimmed);
  }

  void _setRemoteLock() {
    _isRemoteAction = true;
    _remoteLockTimer?.cancel();
    _remoteLockTimer = Timer(const Duration(milliseconds: 900), () {
      _isRemoteAction = false;
    });
  }

  Future<void> _playStremioStream({
    required String title,
    required String mediaType,
    required String mediaId,
    required StremioStream stream,
    bool broadcast = true,
    int startPosMs = 0,
    bool startPaused = false,
  }) async {
    final myToken = ++_playRequestToken;

    _torrentProgress.value = null;
    setState(() {
      _resolvingStream = true;
      _nowPlayingTitle = title;
      _currentMediaType = mediaType;
      _currentMediaId = mediaId;
      _currentStream = stream;
    });

    if (broadcast && _sync.canControlPlayback) {
      _sync.sendEvent({
        'type': 'load_stream',
        'title': title,
        'mediaType': mediaType,
        'mediaId': mediaId,
        'stream': stream.toPayload(displayName: title),
        'posMs': startPosMs,
        'paused': startPaused,
      });
    }

    try {
      // إيقاف المشغل أولاً قبل إغلاق خادم التورنت المحلي لتفادي خطأ Connection refused
      _setRemoteLock();
      await _player.stop();

      final playableUrl = await _resolver.resolvePlayableUrl(stream);
      if (myToken != _playRequestToken || !mounted) return;

      _setRemoteLock();
      await _player.open(Media(playableUrl), play: !startPaused);
      if (_baseSubtitleContent != null && myToken == _playRequestToken && mounted) {
        await _applySubtitleToPlayer();
      }
      if (startPosMs > 1500) {
        await Future.delayed(const Duration(milliseconds: 400));
        if (myToken == _playRequestToken && mounted) {
          await _player.seek(Duration(milliseconds: startPosMs));
        }
      }
    } catch (e) {
      if (myToken == _playRequestToken) {
        _showToast(e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted && myToken == _playRequestToken) {
        setState(() => _resolvingStream = false);
      }
    }
  }

  Future<void> _handleSyncEvent(Map<String, dynamic> data) async {
    final type = data['type']?.toString();
    if (type == 'peer_joined' || type == 'request_state') {
      if (_sync.isHost && _currentStream != null) {
        _sync.sendEvent({
          'type': 'load_stream',
          'title': _nowPlayingTitle ?? 'فيديو',
          'mediaType': _currentMediaType ?? 'movie',
          'mediaId': _currentMediaId ?? '',
          'stream': _currentStream!.toPayload(displayName: _nowPlayingTitle),
          'posMs': _player.state.position.inMilliseconds,
          'paused': !_player.state.playing,
        });
      }
      if (_sync.isHost && _baseSubtitleContent != null) {
        _sync.sendEvent({
          'type': 'subtitle_data',
          'content': _baseSubtitleContent,
          'offset': _subtitleOffsetSec,
        });
      }
      return;
    }

    if (type == 'load_stream') {
      if (!_sync.isSenderAuthorized(data)) return;
      final streamMap = data['stream'] as Map<String, dynamic>?;
      if (streamMap == null) return;
      final stream = StremioStream.fromJson(
        (streamMap['addonName'] ?? 'Stremio').toString(),
        streamMap,
      );
      final rawUrl = stream.url?.trim();
      if (rawUrl != null && rawUrl.isNotEmpty) {
        final uri = Uri.tryParse(rawUrl);
        final scheme = uri?.scheme.toLowerCase();
        if (scheme != 'https' && scheme != 'http' && scheme != 'magnet') return;
      }
      await _playStremioStream(
        title: (data['title'] ?? stream.name).toString(),
        mediaType: (data['mediaType'] ?? 'movie').toString(),
        mediaId: (data['mediaId'] ?? '').toString(),
        stream: stream,
        broadcast: false,
        startPosMs: (data['posMs'] as num?)?.toInt() ?? 0,
        startPaused: data['paused'] == true,
      );
      return;
    }

    if (type == 'subtitle_data') {
      if (!_sync.isSenderAuthorized(data)) return;
      final raw = data['content']?.toString();
      if (raw != null && raw.isNotEmpty && raw.length <= 2 * 1024 * 1024) {
        _baseSubtitleContent = raw;
        _subtitleOffsetSec = (data['offset'] as num?)?.toDouble() ?? 0.0;
        await _applySubtitleToPlayer();
        _showToast('وصلت الترجمة من صديقك');
      }
      return;
    }

    if (type == 'subtitle_offset') {
      if (!_sync.isSenderAuthorized(data)) return;
      _subtitleOffsetSec = (data['offset'] as num?)?.toDouble() ?? 0.0;
      await _applySubtitleToPlayer();
      return;
    }

    if (type == 'drift_check') {
      if (!_sync.isSenderAuthorized(data)) return;
      // تجاهل تصحيح الانجراف أثناء التخزين المؤقت أو تجهيز البث لتجنب حلقات seek المتكررة
      if (_isBuffering || _resolvingStream || !_player.state.playing) return;
      final remoteMs = (data['posMs'] as num?)?.toInt();
      if (remoteMs == null) return;
      final diffMs = (_player.state.position.inMilliseconds - remoteMs).abs();
      if (diffMs > 2300) {
        _setRemoteLock();
        await _player.seek(Duration(milliseconds: remoteMs));
      }
      return;
    }

    if (type == 'sync') {
      if (!_sync.isSenderAuthorized(data)) return;
      final action = data['action']?.toString();
      final posMs = (data['posMs'] as num?)?.toInt() ?? 0;
      _setRemoteLock();
      final diffMs = (_player.state.position.inMilliseconds - posMs).abs();
      if (diffMs > 1500) {
        await _player.seek(Duration(milliseconds: posMs));
      }
      if (action == 'play') {
        await _player.play();
      } else if (action == 'pause') {
        await _player.pause();
      }
    }
  }

  Future<void> _openSubtitlesPicker() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF13131A),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.subtitles_outlined),
              title: const Text('جلب ترجمة من إضافات Stremio'),
              enabled: _currentMediaType != null && (_currentMediaId?.isNotEmpty ?? false),
              onTap: () => Navigator.pop(context, 'addon'),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open_outlined),
              title: const Text('اختيار ملف ترجمة من الهاتف (SRT / VTT)'),
              onTap: () => Navigator.pop(context, 'file'),
            ),
          ],
        ),
      ),
    );

    if (choice == 'file') {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['srt', 'vtt'],
      );
      final path = picked.isNotEmpty ? picked.first.path : null;
      if (path == null) return;
      final bytes = await File(path).readAsBytes();
      final content = utf8.decode(bytes, allowMalformed: true);
      _baseSubtitleContent = content;
      _subtitleOffsetSec = 0.0;
      await _applySubtitleToPlayer();
      _sync.sendEvent({'type': 'subtitle_data', 'content': content, 'offset': 0.0});
      _showToast('تم تحميل الترجمة ومشاركتها');
    } else if (choice == 'addon' && _currentMediaType != null && _currentMediaId != null) {
      final subs = await _stremio.fetchSubtitles(_currentMediaType!, _currentMediaId!);
      if (!mounted) return;
      if (subs.isEmpty) {
        _showToast('لا توجد ترجمات من الإضافات لهذا العمل');
        return;
      }
      final pickedSub = await showModalBottomSheet<StremioSubtitle>(
        context: context,
        backgroundColor: const Color(0xFF13131A),
        builder: (_) => ListView.builder(
          itemCount: subs.length,
          itemBuilder: (_, i) {
            final s = subs[i];
            final langName = _langName(s.lang);
            return ListTile(
              leading: const Icon(Icons.translate),
              title: Text('$langName (${s.lang})', style: const TextStyle(fontSize: 14)),
              subtitle: Text(
                'المصدر: إضافة ستريميو • ${s.id}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
              onTap: () => Navigator.pop(context, s),
            );
          },
        ),
      );
      if (pickedSub == null) return;
      try {
        final res = await http.get(Uri.parse(pickedSub.url)).timeout(const Duration(seconds: 12));
        if (res.statusCode == 200) {
          final decoded = utf8.decode(res.bodyBytes, allowMalformed: true);
          _baseSubtitleContent = decoded;
          _subtitleOffsetSec = 0.0;
          await _applySubtitleToPlayer();
          _sync.sendEvent({'type': 'subtitle_data', 'content': decoded, 'offset': 0.0});
          _showToast('تم تفعيل الترجمة (${pickedSub.lang})');
        }
      } catch (e) {
        _showToast('تعذر تحميل ملف الترجمة: $e');
      }
    }
  }

  Future<void> _applySubtitleToPlayer() async {
    final raw = _baseSubtitleContent;
    if (raw == null) return;
    final vtt = _toShiftedVtt(raw, _subtitleOffsetSec);
    // إزالة وسم <style> لأن mpv/FFmpeg لا يدعمه وقد يمنع ظهور الترجمة كلياً
    final prevFile = _lastSubFile;
    final file = File('${Directory.systemTemp.path}/cinema_party_sub_${++_subFileSeq}.vtt');
    await file.writeAsString(vtt, encoding: utf8);
    _lastSubFile = file;
    if (prevFile != null) {
      try {
        if (await prevFile.exists()) await prevFile.delete();
      } catch (_) {}
    }
    await _player.setSubtitleTrack(
      SubtitleTrack.uri(Uri.file(file.path).toString(), title: 'العربية', language: 'ar'),
    );
    if (mounted) setState(() {});
  }

  String _toShiftedVtt(String raw, double offsetSec) {
    var content = raw.replaceAll('\r\n', '\n').replaceFirst('\uFEFF', '');
    if (!content.trimLeft().startsWith('WEBVTT')) {
      content = 'WEBVTT\n\n${content.replaceAllMapped(RegExp(r'(\d{1,2}:\d{2}:\d{2}),(\d{3})'), (m) => '${m[1]}.${m[2]}')}';
    }
    if (offsetSec == 0.0) return content;

    return content.replaceAllMapped(
      RegExp(r'((?:\d{2}:)?\d{2}:\d{2}\.\d{3})\s*-->\s*((?:\d{2}:)?\d{2}:\d{2}\.\d{3})'),
      (m) => '${_shiftTs(m[1]!, offsetSec)} --> ${_shiftTs(m[2]!, offsetSec)}',
    );
  }

  String _langName(String code) {
    final c = code.toLowerCase();
    switch (c) {
      case 'ar': return 'العربية';
      case 'en': return 'الإنجليزية';
      case 'fr': return 'الفرنسية';
      case 'es': return 'الإسبانية';
      case 'tr': return 'التركية';
      case 'fa': return 'الفارسية';
      case 'ur': return 'الأردية';
      case 'id': return 'الإندونيسية';
      case 'pt': return 'البرتغالية';
      case 'ru': return 'الروسية';
      default: return code.toUpperCase();
    }
  }

  String _shiftTs(String ts, double offset) {
    final parts = ts.split(':').map(double.parse).toList();
    final baseSec = parts.length == 3
        ? parts[0] * 3600 + parts[1] * 60 + parts[2]
        : parts[0] * 60 + parts[1];
    final clamped = (baseSec + offset).clamp(0.0, 86400.0);
    final h = (clamped ~/ 3600).toString().padLeft(2, '0');
    final m = ((clamped % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (clamped % 60).toStringAsFixed(3).padLeft(6, '0');
    return '$h:$m:$s';
  }

  Future<void> _shiftSubtitle(double delta) async {
    _subtitleOffsetSec = ((_subtitleOffsetSec + delta) * 10).round() / 10.0;
    await _applySubtitleToPlayer();
    _sync.sendEvent({'type': 'subtitle_offset', 'offset': _subtitleOffsetSec});
  }

  // ===== مقياس سرعة الإنترنت =====
  // تُحدَّث السرعة مباشرة عبر مستمع progressStream الوحيد في _initAll().

  Future<void> _showRoomDialog() async {
    final codeCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161F),
        title: const Text('غرفة المشاهدة', style: TextStyle(fontSize: 16)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                final code = WatchPartySyncService.generateRoomCode();
                try {
                  await _sync.connect(code: code, asHost: true);
                  await Clipboard.setData(ClipboardData(text: code));
                  _showToast('تم إنشاء الغرفة $code ونسخ الكود');
                  // مشاركة تلقائية برابط الدعوة عند إنشاء الغرفة بنجاح (مرة واحدة لكل غرفة)
                  if (code != _lastAutoSharedRoomId) {
                    _lastAutoSharedRoomId = code;
                    _shareRoomLink(code);
                  }
                } catch (e) {
                  _showToast('فشل إنشاء الغرفة: $e');
                }
              },
              icon: const Icon(Icons.add_circle_outline),
              label: const Text('إنشاء غرفة جديدة'),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: codeCtrl,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              maxLength: 6,
              decoration: const InputDecoration(
                labelText: 'أو أدخل كود صديقك',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(
            onPressed: () async {
              final code = codeCtrl.text.trim().toUpperCase();
              if (code.length < 4) return;
              Navigator.pop(ctx);
              try {
                await _sync.connect(code: code, asHost: false);
                _showToast('تم الانضمام للغرفة $code');
              } catch (e) {
                _showToast('فشل الاتصال بالغرفة: $e');
              }
            },
            child: const Text('انضمام'),
          ),
        ],
      ),
    );
  }

  // ===== روابط دعوة الغرفة (Deep Links) =====

  Future<void> _initDeepLinks() async {
    try {
      // Warm start: التطبيق مفتوح بالفعل وتم النقر على رابط
      _linkSub = _appLinks.uriLinkStream.listen((uri) {
        final roomId = _parseRoomIdFromUri(uri);
        if (roomId != null) {
          _pendingRoomId = roomId;
          if (_isAppReady) {
            unawaited(_handlePendingRoom());
          }
        } else {
          _showToast('رابط الدعوة غير صالح');
        }
      });

      // Cold start: التطبيق أُطلق من خلال رابط
      final initialLink = await _appLinks.getInitialLink();
      if (initialLink != null) {
        final roomId = _parseRoomIdFromUri(initialLink);
        if (roomId != null) {
          _pendingRoomId = roomId;
          if (_isAppReady) {
            unawaited(_handlePendingRoom());
          }
        } else {
          _showToast('رابط الدعوة غير صالح');
        }
      }
    } catch (e) {
      debugPrint('Deep link init error: $e');
    }
  }

  String? _parseRoomIdFromUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    final host = uri.host.toLowerCase();
    final isCustomScheme = scheme == 'cinemaparty' && host == 'join';
    final isHttpsInvite = scheme == 'https' &&
        host == 'z4all2011-cpu.github.io' &&
        uri.path.startsWith('/Cinema');
    if (!isCustomScheme && !isHttpsInvite) return null;

    const params = ['room', 'roomId', 'code'];
    for (final p in params) {
      final v = uri.queryParameters[p];
      if (v != null && v.trim().isNotEmpty) {
        final normalized = v.trim().toUpperCase();
        if (RegExp(r'^[A-Z0-9]{4,12}$').hasMatch(normalized)) {
          return normalized;
        }
        return null;
      }
    }
    return null;
  }

  Future<void> _handlePendingRoom() async {
    if (!_isAppReady || _isHandlingDeepLink) return;
    final roomId = _pendingRoomId;
    if (roomId == null) return;
    _pendingRoomId = null;

    // إذا كنا متصلين بالفعل بهذه الغرفة، لا تفعل شيئًا
    if (_sync.roomCode == roomId && _sync.connectionState.value == RoomConnectionState.connected) {
      _showToast('أنت موجود بالفعل في الغرفة $roomId');
      return;
    }

    _isHandlingDeepLink = true;
    try {
      // إذا كان هناك اتصال قائم أو جاري، افصل أولاً
      if (_sync.connectionState.value != RoomConnectionState.disconnected) {
        await _sync.disconnect();
      }
      await _sync.connect(code: roomId, asHost: false);
      if (!mounted) return;
      _showToast('تم الانضمام للغرفة $roomId عبر رابط الدعوة');
    } catch (e) {
      _showToast('فشل الانضمام للغرفة $roomId: $e');
    } finally {
      _isHandlingDeepLink = false;
      // إذا وصل رابط جديد أثناء معالجة الرابط السابق
      if (_pendingRoomId != null && mounted) {
        unawaited(_handlePendingRoom());
      }
    }
  }

  void _shareRoomLink(String roomCode) {
    final httpsLink = 'https://z4all2011-cpu.github.io/Cinema/?room=$roomCode';
    final message =
        'انضم إليّ في سينما بارتي!\nاضغط على الرابط للانضمام:\n$httpsLink\n\nأو أدخل كود الغرفة: $roomCode';
    SharePlus.instance.share(
      ShareParams(text: message),
    );
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 4)));
  }

  Future<void> _checkForUpdateSilently() async {
    try {
      final info = await _updater.checkForUpdate();
      if (!mounted || !info.hasUpdate) return;
      setState(() => _availableUpdate = info);
      final shouldPrompt = await _updater.shouldPromptForUpdate(info);
      if (shouldPrompt && mounted) {
        await _showStartupUpdatePrompt(info);
      }
    } catch (_) {
      // تجاهل أخطاء الشبكة أو انتهاء المهلة بصمت عند بدء التشغيل
    }
  }

  Future<void> _showStartupUpdatePrompt(AppUpdateInfo info) async {
    final sizeLabel = info.formattedApkSize;
    final notesSummary = info.notes.trim();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF16161F),
        title: Row(
          children: [
            const Icon(Icons.system_update, color: Colors.purpleAccent, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'يتوفر تحديث جديد (v${info.latestVersion})',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sizeLabel != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.purple.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'حجم ملف التحديث: $sizeLabel',
                    style: const TextStyle(fontSize: 12, color: Color(0xFFD8B4FE)),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Text(
                notesSummary.isNotEmpty
                    ? notesSummary
                    : 'يتضمن هذا الإصدار تحسينات في الأداء والاستقرار.',
                style: TextStyle(fontSize: 12, height: 1.5, color: Colors.grey.shade300),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await _updater.dismissVersion(info.latestVersion);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('لاحقاً'),
          ),
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(ctx);
              _showUpdateDialog(initialInfo: info, autoStartDownload: true);
            },
            icon: const Icon(Icons.download_for_offline, size: 18),
            label: const Text('تحديث الآن'),
          ),
        ],
      ),
    );
  }

  Future<void> _showUpdateDialog({
    AppUpdateInfo? initialInfo,
    bool autoStartDownload = false,
  }) async {
    final pkg = await _updater.getCurrentPackageInfo();
    final directUrlCtrl = TextEditingController();
    AppUpdateInfo? foundInfo = initialInfo ?? _availableUpdate;
    String statusMsg = foundInfo != null && foundInfo.hasUpdate
        ? 'يتوفر إصدار جديد v${foundInfo.latestVersion}${foundInfo.formattedApkSize != null ? ' (${foundInfo.formattedApkSize})' : ''}!\n${foundInfo.notes}'
        : 'اضغط "فحص التحديثات" للتحقق من وجود إصدار أحدث.';
    bool busy = false;
    bool autoStarted = false;
    double? downloadProgress;

    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> installFromUrl(String url, {String? expectedSha256}) async {
            if (!ctx.mounted) return;
            setDialogState(() {
              busy = true;
              downloadProgress = 0.0;
              statusMsg = 'جاري تحميل التحديث...';
            });
            try {
              final res = await _updater.downloadAndInstallApk(
                url,
                onProgress: (p) {
                  if (ctx.mounted) setDialogState(() => downloadProgress = p);
                },
                expectedSha256: expectedSha256,
              );
              if (!ctx.mounted) return;
              setDialogState(() {
                busy = false;
                downloadProgress = null;
                statusMsg = res == 'NEED_PERMISSION'
                    ? 'فعّل خيار "السماح بتثبيت التطبيقات من هذا المصدر" ثم اضغط تثبيت مرة أخرى.'
                    : 'تم فتح شاشة التثبيت!';
              });
            } catch (e) {
              if (!ctx.mounted) return;
              setDialogState(() {
                busy = false;
                downloadProgress = null;
                statusMsg = e.toString().replaceFirst('Exception: ', '');
              });
            }
          }

          if (autoStartDownload &&
              !autoStarted &&
              foundInfo != null &&
              foundInfo!.apkUrl.isNotEmpty) {
            autoStarted = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (ctx.mounted && !busy) {
                unawaited(installFromUrl(
                  foundInfo!.apkUrl,
                  expectedSha256: foundInfo!.sha256,
                ));
              }
            });
          }

          return AlertDialog(
            backgroundColor: const Color(0xFF16161F),
            title: Text(
              'تحديث التطبيق (v${pkg.version}+${pkg.buildNumber})',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(statusMsg, style: TextStyle(fontSize: 12, color: Colors.grey.shade300)),
                  if (downloadProgress != null) ...[
                    const SizedBox(height: 10),
                    LinearProgressIndicator(value: downloadProgress),
                    const SizedBox(height: 4),
                    Text(
                      '${((downloadProgress ?? 0) * 100).toStringAsFixed(0)}%',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            setDialogState(() {
                              busy = true;
                              statusMsg = 'جاري البحث عن تحديث جديد...';
                            });
                            try {
                              final info = await _updater.checkForUpdate();
                              if (mounted) {
                                setState(() {
                                  _availableUpdate = info.hasUpdate ? info : null;
                                });
                              }
                              if (!ctx.mounted) return;
                              setDialogState(() {
                                foundInfo = info;
                                busy = false;
                                statusMsg = info.hasUpdate
                                    ? 'يتوفر إصدار جديد v${info.latestVersion}${info.formattedApkSize != null ? ' (${info.formattedApkSize})' : ''}!\n${info.notes}'
                                    : 'لديك أحدث إصدار بالفعل (v${info.latestVersion}).';
                              });
                            } catch (e) {
                              if (!ctx.mounted) return;
                              setDialogState(() {
                                busy = false;
                                statusMsg = e.toString().replaceFirst('Exception: ', '');
                              });
                            }
                          },
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('فحص التحديثات الآن'),
                  ),
                  if (foundInfo != null && foundInfo!.apkUrl.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: busy
                          ? null
                          : () => installFromUrl(
                                foundInfo!.apkUrl,
                                expectedSha256: foundInfo!.sha256,
                              ),
                      icon: const Icon(Icons.download_for_offline, size: 18),
                      label: Text('تحميل وتثبيت v${foundInfo!.latestVersion}'),
                    ),
                  ],
                  const Divider(height: 22),
                  Text(
                    'أو الصق رابط APK / Google Drive مباشر للتثبيت الفوري:',
                    style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: directUrlCtrl,
                    textDirection: TextDirection.ltr,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'https://.../app-release.apk',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: busy || directUrlCtrl.text.trim().isEmpty
                        ? null
                        : () => installFromUrl(directUrlCtrl.text.trim()),
                    child: const Text('تحميل وتثبيت من الرابط'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('إغلاق'),
              ),
            ],
          );
        },
      ),
    );
    directUrlCtrl.dispose();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _driftTimer?.cancel();
    _remoteLockTimer?.cancel();
    _startupUpdateTimer?.cancel();
    _linkSub?.cancel();
    try {
      _stremio.dispose();
    } catch (_) {}
    try {
      _player.stop();
    } catch (_) {}
    try {
      _resolver.stopTorrent();
    } catch (_) {}
    try {
      _resolver.dispose();
    } catch (_) {}
    try {
      _breakGame.dispose();
    } catch (_) {}
    try {
      _sync.dispose();
    } catch (_) {}
    try {
      _player.dispose();
    } catch (_) {}
    _torrentProgress.dispose();
    _networkSpeedText.dispose();
    _searchController.dispose();
    _addonController.dispose();
    _directLinkController.dispose();
    _chatController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF13131A),
        titleSpacing: 12,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('سينما بارتي', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ValueListenableBuilder<String>(
              valueListenable: _sync.statusText,
              builder: (_, text, _) => ValueListenableBuilder<int?>(
                valueListenable: _sync.latencyMs,
                builder: (_, ms, _) => Text(
                  ms == null ? text : '$text • ${ms}ms',
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _availableUpdate != null
                ? 'يتوفر تحديث جديد (v${_availableUpdate!.latestVersion})'
                : 'تحديث التطبيق',
            onPressed: _showUpdateDialog,
            icon: Badge(
              isLabelVisible: _availableUpdate != null,
              backgroundColor: Colors.redAccent,
              child: const Icon(Icons.system_update_outlined),
            ),
          ),
          ValueListenableBuilder<RoomConnectionState>(
            valueListenable: _sync.connectionState,
            builder: (_, state, _) {
              if (state == RoomConnectionState.connected && _sync.roomCode != null) {
                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'مشاركة رابط الغرفة',
                      onPressed: _sync.roomCode != null
                          ? () => _shareRoomLink(_sync.roomCode!)
                          : null,
                      icon: const Icon(Icons.share),
                    ),
                    IconButton(
                      tooltip: 'مغادرة الغرفة',
                      onPressed: () => _sync.disconnect(),
                      icon: const Icon(Icons.link_off, color: Colors.redAccent),
                    ),
                  ],
                );
              }
              return Padding(
                padding: const EdgeInsets.only(left: 8),
                child: FilledButton.icon(
                  onPressed: _showRoomDialog,
                  icon: const Icon(Icons.group_add, size: 18),
                  label: const Text('الغرفة', style: TextStyle(fontSize: 12)),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // مشغل الفيديو
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              children: [
                Container(
                  color: Colors.black,
                  child: Video(
                    controller: _videoController,
                    subtitleViewConfiguration: SubtitleViewConfiguration(
                      style: TextStyle(
                        height: 1.4,
                        fontSize: 22.0 * _subtitleSize,
                        letterSpacing: 0.0,
                        wordSpacing: 0.0,
                        color: const Color(0xffffffff),
                        fontWeight: FontWeight.w600,
                        backgroundColor: const Color(0x88000000),
                      ),
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    ),
                  ),
                ),
                // مقياس سرعة الإنترنت (يظهر فوق الفيديو)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.white24, width: 1),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wifi, size: 14, color: Colors.cyanAccent),
                        const SizedBox(width: 6),
                        ValueListenableBuilder<String>(
                          valueListenable: _networkSpeedText,
                          builder: (_, speedText, _) => Text(
                            'سرعة النت: $speedText',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Colors.white,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_resolvingStream)
                  Container(
                    color: Colors.black87,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        const SizedBox(height: 12),
                        ValueListenableBuilder<TorrentProgress?>(
                          valueListenable: _torrentProgress,
                          builder: (_, progress, _) => Text(
                            progress == null
                                ? 'جاري تجهيز البث والبحث عن المصادر...'
                                : 'جاري تحميل التورنت: ${progress.bufferProgress}% • ${progress.seeds} Seeds • ${progress.formattedSpeed}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
            // مؤشر التخزين المؤقت (buffering) الفعلي أثناء التشغيل
            if (_nowPlayingTitle != null && _isBuffering && !_resolvingStream)
              Container(
                color: Colors.black87,
                alignment: Alignment.center,
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 12),
                    Text(
                      'جاري التخزين المؤقت قبل التشغيل...',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  ],
                ),
              ),
            // زر "استراحة سريعة" عند الإيقاف المؤقت أو التحميل دون تعطيل المشغل
            if (((_nowPlayingTitle != null && (!_isPlaying || _isBuffering)) ||
                    _resolvingStream) &&
                _tabIndex != 3)
              Positioned(
                top: 8,
                right: 8,
                child: Material(
                  color: const Color(0xFF7C3AED).withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      _breakGame.clearUnreadActivity();
                      setState(() => _tabIndex = 3);
                    },
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.sports_esports_outlined,
                              size: 14, color: Colors.white),
                          SizedBox(width: 5),
                          Text(
                            'استراحة سريعة',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
            ),
          ),

          // شريط التحكم السريع
          Container(
            color: const Color(0xFF13131A),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.sync, size: 16),
                    label: const Text('مزامنة الآن', style: TextStyle(fontSize: 12)),
                    onPressed: () {
                      _sync.sendEvent({
                        'type': 'sync',
                        'action': _player.state.playing ? 'play' : 'pause',
                        'posMs': _player.state.position.inMilliseconds,
                      });
                      _showToast('تم إرسال المزامنة');
                    },
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.subtitles, size: 16),
                    label: const Text('الترجمة', style: TextStyle(fontSize: 12)),
                    onPressed: _openSubtitlesPicker,
                  ),
                  if (_baseSubtitleContent != null) ...[
                    const SizedBox(width: 6),
                    ActionChip(
                      label: const Text('حجم -', style: TextStyle(fontSize: 11)),
                      onPressed: () {
                        setState(() {
                          _subtitleSize = (_subtitleSize - 0.2).clamp(0.6, 2.0);
                        });
                      },
                    ),
                    ActionChip(
                      label: const Text('حجم +', style: TextStyle(fontSize: 11)),
                      onPressed: () {
                        setState(() {
                          _subtitleSize = (_subtitleSize + 0.2).clamp(0.6, 2.0);
                        });
                      },
                    ),
                    const SizedBox(width: 6),
                    ActionChip(
                      label: const Text('-0.5s', style: TextStyle(fontSize: 11)),
                      onPressed: () => _shiftSubtitle(-0.5),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        '${_subtitleOffsetSec >= 0 ? '+' : ''}${_subtitleOffsetSec.toStringAsFixed(1)}s',
                        style: const TextStyle(fontSize: 11, color: Colors.purpleAccent),
                      ),
                    ),
                    ActionChip(
                      label: const Text('+0.5s', style: TextStyle(fontSize: 11)),
                      onPressed: () => _shiftSubtitle(0.5),
                    ),
                    Text(
                      'حجم: ${(_subtitleSize * 100).toInt()}%',
                      style: const TextStyle(fontSize: 11, color: Colors.purpleAccent),
                    ),
                  ],
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: Icon(_safeColorMode ? Icons.palette : Icons.speed, size: 16),
                    label: Text(_safeColorMode ? 'ألوان دقيقة' : 'تسريع هاردوير', style: const TextStyle(fontSize: 12)),
                    onPressed: _toggleColorMode,
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<bool>(
                    valueListenable: _sync.hostLocked,
                    builder: (_, locked, _) => ActionChip(
                      avatar: Icon(locked ? Icons.lock : Icons.lock_open, size: 16),
                      label: Text(locked ? 'تحكم المضيف' : 'تحكم الجميع', style: const TextStyle(fontSize: 12)),
                      onPressed: () {
                        if (!_sync.isHost) {
                          _showToast('المضيف فقط يغير قفل التحكم');
                          return;
                        }
                        _sync.setHostLock(!locked);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),

          // محتوى التبويبات
          Expanded(
            child: IndexedStack(
              index: _tabIndex,
              children: [
                _buildLibraryTab(),
                _buildAddonsTab(),
                _buildChatTab(),
                BreakGameTab(controller: _breakGame, onToast: _showToast),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: ListenableBuilder(
        listenable: _breakGame,
        builder: (_, _) {
          if (_tabIndex == 3 && _breakGame.hasUnreadGameActivity) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && _tabIndex == 3) {
                _breakGame.clearUnreadActivity();
              }
            });
          }
          return NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (i) {
              if (i == 3) _breakGame.clearUnreadActivity();
              setState(() => _tabIndex = i);
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.movie_filter_outlined),
                label: 'المكتبة',
              ),
              const NavigationDestination(
                icon: Icon(Icons.extension_outlined),
                label: 'إضافات Stremio',
              ),
              const NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline),
                label: 'الدردشة',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: _tabIndex != 3 && _breakGame.hasUnreadGameActivity,
                  backgroundColor: Colors.pinkAccent,
                  child: const Icon(Icons.sports_esports_outlined),
                ),
                label: 'استراحة',
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildLibraryTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'movie', label: Text('أفلام', style: TextStyle(fontSize: 12))),
                  ButtonSegment(value: 'series', label: Text('مسلسلات', style: TextStyle(fontSize: 12))),
                ],
                selected: {_selectedType},
                onSelectionChanged: (s) {
                  setState(() => _selectedType = s.first);
                  _pickDefaultCatalog();
                  _loadCatalog(search: _searchController.text);
                },
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (v) => _handleLibrarySearch(v),
                  decoration: InputDecoration(
                    hintText: 'ابحث بالاسم أو معرّف IMDb (tt...)',
                    isDense: true,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: () => _handleLibrarySearch(_searchController.text),
                    ),
                  ),
                ),
                ),
              ],
            ),
          ),
        Expanded(
          child: _loadingCatalog
              ? const Center(child: CircularProgressIndicator())
              : _catalogItems.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_catalogError != null) ...[
                            const Icon(Icons.error_outline, color: Colors.redAccent, size: 48),
                            const SizedBox(height: 10),
                            Text(
                              _catalogError!,
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: Colors.redAccent.shade200),
                            ),
                            const SizedBox(height: 10),
                          ],
                          const Text('لا توجد عناصر. تأكد من الاتصال بالإنترنت.'),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: () async {
                              await _stremio.init();
                              _pickDefaultCatalog();
                              await _loadCatalog(
                                search: _searchController.text,
                                forceRefresh: true,
                              );
                            },
                            icon: const Icon(Icons.refresh),
                            label: const Text('إعادة المحاولة'),
                          ),
                        ],
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        childAspectRatio: 0.58,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: _catalogItems.length,
                      itemBuilder: (_, i) {
                        final item = _catalogItems[i];
                        return InkWell(
                          onTap: () {
                            showModalBottomSheet(
                              context: context,
                              isScrollControlled: true,
                              backgroundColor: Colors.transparent,
                              builder: (_) => MediaDetailSheet(
                                stremio: _stremio,
                                item: item,
                                onSelectStream: ({
                                  required title,
                                  required mediaType,
                                  required mediaId,
                                  required stream,
                                }) => _playStremioStream(
                                  title: title,
                                  mediaType: mediaType,
                                  mediaId: mediaId,
                                  stream: stream,
                                ),
                              ),
                            );
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFF13131A),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.grey.shade800),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                Expanded(
                                  child: item.poster != null
                                      ? Image.network(
                                          item.poster!,
                                          width: double.infinity,
                                          fit: BoxFit.cover,
                                          cacheWidth: 320,
                                          filterQuality: FilterQuality.low,
                                          errorBuilder: (_, _, _) => const Icon(Icons.movie, size: 32),
                                        )
                                      : const Icon(Icons.movie, size: 32),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Text(
                                    item.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildAddonsTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        const Text('إضافة Stremio Addon جديدة', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(
          'الصق رابط manifest.json الخاص بأي إضافة (مثل Torrentio أو MediaFusion أو غيرها):',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _addonController,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  hintText: 'https://.../manifest.json',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () async {
                final url = _addonController.text.trim();
                if (url.isEmpty) return;
                if (StreamResolverService.isYouTubeUrl(url) ||
                    StreamResolverService.isGoogleDriveUrl(url)) {
                  _showToast('هذا رابط فيديو وليس إضافة Stremio؛ الصقه في خانة "تشغيل رابط مباشر" بالأسفل.');
                  return;
                }
                try {
                  final added = await _stremio.addAddon(url);
                  _addonController.clear();
                  setState(() {});
                  _showToast('تمت إضافة: ${added.name}');
                } catch (e) {
                  _showToast('فشل إضافة الـ Addon: $e');
                }
              },
              child: const Text('إضافة'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('أو تشغيل رابط YouTube / Google Drive / Magnet / MP4 مباشر',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _directLinkController,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(
                  hintText: 'https://youtu.be/... أو drive.google.com/... أو magnet:',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () {
                final raw = _directLinkController.text.trim();
                if (raw.isEmpty) return;
                final isMagnet = raw.startsWith('magnet:');
                String? hash;
                if (isMagnet) {
                  final match = RegExp(r'btih:([a-zA-Z0-9]+)', caseSensitive: false).firstMatch(raw);
                  hash = match?.group(1);
                }
                final stream = StremioStream(
                  addonName: 'رابط مباشر',
                  name: isMagnet ? 'بث تورنت مباشر' : 'رابط فيديو مباشر',
                  title: raw,
                  url: isMagnet ? null : raw,
                  infoHash: hash,
                );
                _playStremioStream(
                  title: stream.name,
                  mediaType: 'movie',
                  mediaId: '',
                  stream: stream,
                );
              },
              child: const Text('تشغيل'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Card(
          color: const Color(0xFF13131A),
          child: ListTile(
            leading: const Icon(Icons.system_update, color: Colors.purpleAccent),
            title: const Text('تحديث التطبيق من الداخل', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
            subtitle: const Text('فحص وتثبيت أحدث نسخة APK مباشرة دون تنزيل يدوي', style: TextStyle(fontSize: 11)),
            trailing: FilledButton(
              onPressed: _showUpdateDialog,
              child: const Text('تحديث'),
            ),
          ),
        ),
        const SizedBox(height: 14),
        const Text('الإضافات المثبتة', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ..._stremio.addons.map((addon) {
          final isBuiltin = StremioService.defaultAddonUrls.contains(addon.manifestUrl);
          return Card(
            color: const Color(0xFF13131A),
            child: ListTile(
              title: Text('${addon.name} (v${addon.version})', style: const TextStyle(fontSize: 13)),
              subtitle: Text(
                'الموارد: ${addon.resources.join(', ')}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade400),
              ),
              trailing: isBuiltin
                  ? const Icon(Icons.verified, color: Colors.purpleAccent, size: 18)
                  : IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () async {
                        await _stremio.removeAddon(addon);
                        setState(() {});
                      },
                    ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildChatTab() {
    return Column(
      children: [
        Expanded(
          child: ValueListenableBuilder<List<ChatEntry>>(
            valueListenable: _sync.chatMessages,
            builder: (_, msgs, _) {
              if (msgs.isEmpty) {
                return const Center(child: Text('أنشئ غرفة أو انضم لصديقك لبدء الدردشة'));
              }
              return ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: msgs.length,
                itemBuilder: (_, i) {
                  final m = msgs[i];
                  return Align(
                    alignment: m.isMe ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: m.isMe ? Colors.purple.shade800 : const Color(0xFF1A1A24),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text('${m.sender}: ${m.text}', style: const TextStyle(fontSize: 13)),
                    ),
                  );
                },
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatController,
                  onSubmitted: (v) {
                    _sync.sendChat(v);
                    _chatController.clear();
                  },
                  decoration: const InputDecoration(
                    hintText: 'اكتب رسالة لصديقك...',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  _sync.sendChat(_chatController.text);
                  _chatController.clear();
                },
                child: const Text('إرسال'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
