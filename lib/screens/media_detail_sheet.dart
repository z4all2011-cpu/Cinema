import 'package:flutter/material.dart';
import '../models/stremio_models.dart';
import '../services/stremio_service.dart';

class MediaDetailSheet extends StatefulWidget {
  final StremioService stremio;
  final CatalogItem item;
  final void Function({
    required String title,
    required String mediaType,
    required String mediaId,
    required StremioStream stream,
  }) onSelectStream;

  const MediaDetailSheet({
    super.key,
    required this.stremio,
    required this.item,
    required this.onSelectStream,
  });

  @override
  State<MediaDetailSheet> createState() => _MediaDetailSheetState();
}

class _MediaDetailSheetState extends State<MediaDetailSheet> {
  MediaMeta? _meta;
  bool _loadingMeta = true;
  bool _loadingStreams = false;
  List<StremioStream> _streams = [];
  int _selectedSeason = 1;
  String? _activeTargetId;
  String _activeTargetTitle = '';

  @override
  void initState() {
    super.initState();
    _loadMeta();
  }

  Future<void> _loadMeta() async {
    setState(() => _loadingMeta = true);
    final meta = await widget.stremio.fetchMeta(widget.item.type, widget.item.id);
    if (!mounted) return;
    setState(() {
      _meta = meta;
      _loadingMeta = false;
      if (meta != null && meta.videos.isNotEmpty) {
        final seasons = meta.videos.map((v) => v.season).toSet().toList()..sort();
        _selectedSeason = seasons.first;
      }
    });

    if (widget.item.type == 'movie') {
      _loadStreams(widget.item.id, widget.item.name);
    }
  }

  Future<void> _loadStreams(String targetId, String targetTitle) async {
    setState(() {
      _loadingStreams = true;
      _activeTargetId = targetId;
      _activeTargetTitle = targetTitle;
      _streams = [];
    });
    final streams = await widget.stremio.fetchStreams(widget.item.type, targetId);
    if (!mounted) return;
    setState(() {
      _streams = streams;
      _loadingStreams = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final videos = _meta?.videos ?? const [];
    final seasons = videos.map((v) => v.season).toSet().toList()..sort();
    final seasonEpisodes = videos.where((v) => v.season == _selectedSeason).toList()
      ..sort((a, b) => a.episode.compareTo(b.episode));

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.5,
      maxChildSize: 0.96,
      expand: false,
      builder: (_, scrollController) {
        return Container(
          decoration: const BoxDecoration(
            color: Color(0xFF13131A),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: ListView(
            controller: scrollController,
            padding: const EdgeInsets.all(16),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade700,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: widget.item.poster != null
                        ? Image.network(
                            widget.item.poster!,
                            width: 92,
                            height: 136,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _posterFallback(),
                          )
                        : _posterFallback(),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _meta?.name ?? widget.item.name,
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                        if ((_meta?.releaseInfo ?? widget.item.releaseInfo) != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              (_meta?.releaseInfo ?? widget.item.releaseInfo)!,
                              style: TextStyle(fontSize: 12, color: Colors.purple.shade200),
                            ),
                          ),
                        const SizedBox(height: 8),
                        Text(
                          _meta?.description ?? widget.item.description ?? '',
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade400),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_loadingMeta)
                const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
              if (!_loadingMeta && seasons.isNotEmpty) ...[
                const Text('المواسم والحلقات', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 8),
                SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: seasons.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final s = seasons[i];
                      final selected = s == _selectedSeason;
                      return ChoiceChip(
                        label: Text('موسم $s'),
                        selected: selected,
                        onSelected: (_) => setState(() => _selectedSeason = s),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 140,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: seasonEpisodes.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final ep = seasonEpisodes[i];
                      final isSelected = _activeTargetId == ep.id;
                      return InkWell(
                        onTap: () => _loadStreams(
                          ep.id,
                          '${_meta?.name ?? widget.item.name} - م${ep.season} ح${ep.episode}',
                        ),
                        child: Container(
                          width: 150,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isSelected ? Colors.purple.shade900 : const Color(0xFF1A1A24),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected ? Colors.purpleAccent : Colors.grey.shade800,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                'الحلقة ${ep.episode}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                ep.title.isNotEmpty ? ep.title : 'اضغط لجلب المصادر',
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: Colors.grey.shade300),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (_activeTargetId != null) ...[
                Text(
                  'المصادر المتاحة: $_activeTargetTitle',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(height: 8),
                if (_loadingStreams)
                  const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator()))
                else if (_streams.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1A1A24),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade800),
                    ),
                    child: const Text(
                      'لم يتم العثور على مصادر لهذا العمل. تأكد من إضافة Addon للمصادر في تبويب الإضافات.',
                      style: TextStyle(fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  ..._streams.map((stream) {
                    final seeds = stream.seedersCount;
                    final size = stream.sizeLabel;
                    final quality = stream.qualityLabel;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1A24),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.grey.shade800),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.purple.shade800,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  quality,
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (size != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1E3A5F),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '💾 $size',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF93C5FD),
                                    ),
                                  ),
                                ),
                              if (size != null) const SizedBox(width: 6),
                              if (stream.isTorrent)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: seeds >= 10 ? const Color(0xFF14532D) : const Color(0xFF451A03),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '👤 $seeds سيدر',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: seeds >= 10 ? const Color(0xFF86EFAC) : const Color(0xFFFCD34D),
                                    ),
                                  ),
                                ),
                              const Spacer(),
                              Text(
                                stream.addonName,
                                style: TextStyle(fontSize: 10, color: Colors.grey.shade400),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            stream.cleanFileName,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(fontSize: 12, color: Colors.grey.shade200),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.of(context).pop();
                                widget.onSelectStream(
                                  title: _activeTargetTitle,
                                  mediaType: widget.item.type,
                                  mediaId: _activeTargetId!,
                                  stream: stream,
                                );
                              },
                              icon: Icon(
                                stream.isTorrent ? Icons.downloading_rounded : Icons.play_arrow_rounded,
                                size: 18,
                              ),
                              label: const Text('تشغيل ومشاركة مع الغرفة'),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _posterFallback() {
    return Container(
      width: 92,
      height: 136,
      color: const Color(0xFF1D1D28),
      child: const Icon(Icons.movie_outlined, size: 36, color: Colors.grey),
    );
  }
}
