import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/mobile_api.dart';
import '../../core/models/content_models.dart';
import '../../core/models/video.dart';
import '../../theme/glass_theme.dart';
import '../../widgets/app_loading_gif.dart';
import '../../widgets/poster_card.dart';
import '../../widgets/state_views.dart';
import '../../core/navigation.dart';
import '../services/download_manager.dart';
import 'models/mediakit_video_controller.dart';

class VideoDetailPage extends StatefulWidget {
  const VideoDetailPage({
    super.key,
    required this.vodId,
    this.initialEpisodeIndex = 0,
    this.initialPlayFrom,
    this.initialPositionSeconds = 0,
    this.initialPlayUrl,
  });

  final int vodId;
  final int initialEpisodeIndex;
  final String? initialPlayFrom;
  final int initialPositionSeconds;
  final String? initialPlayUrl;

  @override
  State<VideoDetailPage> createState() => _VideoDetailPageState();
}

class _VideoDetailPageState extends State<VideoDetailPage> {
  final MobileApi _api = MobileApi.instance;

  VideoDetail? _detail;
  bool _loading = true;
  String? _error;

  int _sourceIndex = 0;
  int _episodeIndex = 0;
  bool _opening = false;
  String? _playError;

  bool _liked = false;
  bool _favorited = false;
  int? _favoriteId;

  List<VideoItem> _recommendations = const [];
  List<CommentItem> _comments = const [];
  bool _loadingComments = false;
  final TextEditingController _commentController = TextEditingController();
  bool _sendingComment = false;

  MediaKitVideoController? _controller;

  @override
  void initState() {
    super.initState();
    _fetchDetail();
  }

  @override
  void dispose() {
    _commentController.dispose();
    final c = _controller;
    _controller = null;
    c?.disposeSafely();
    super.dispose();
  }

  Future<void> _fetchDetail() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await _api
          .fetchDetail(widget.vodId)
          .timeout(const Duration(seconds: 20));
      if (!mounted) return;
      var sourceIndex = 0;
      if (widget.initialPlayFrom != null &&
          widget.initialPlayFrom!.isNotEmpty) {
        final idx = detail.playSources.indexWhere(
          (s) =>
              s.code == widget.initialPlayFrom ||
              s.show == widget.initialPlayFrom,
        );
        if (idx >= 0) sourceIndex = idx;
      }
      final maxEp = detail.playSources.isEmpty
          ? 0
          : detail.playSources[sourceIndex].episodes.length;
      final epIndex = widget.initialEpisodeIndex.clamp(
        0,
        maxEp == 0 ? 0 : maxEp - 1,
      );
      setState(() {
        _detail = detail;
        _sourceIndex = sourceIndex;
        _episodeIndex = epIndex;
        _loading = false;
      });
      unawaited(_loadActions(detail));
      unawaited(_loadRecommendations(detail));
      unawaited(_loadComments());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _loadActions(VideoDetail detail) async {
    try {
      final liked = await _api.isLiked(detail.item.id);
      final fav = await _api.isFavorite(detail.item.id);
      if (!mounted) return;
      setState(() {
        _liked = liked;
        _favorited = fav;
      });
    } catch (_) {}
  }

  Future<void> _loadRecommendations(VideoDetail detail) async {
    try {
      final typeId = detail.item.typeId;
      if (typeId <= 0) return;
      final page = await _api.fetchClassify(typeId: typeId, page: 1, limit: 12);
      if (!mounted) return;
      final items = page.items
          .where((e) => e.id != detail.item.id)
          .take(12)
          .toList(growable: false);
      setState(() => _recommendations = items);
    } catch (_) {}
  }

  Future<void> _loadComments() async {
    if (_loadingComments) return;
    setState(() => _loadingComments = true);
    try {
      final page = await _api.fetchComments(widget.vodId, page: 1, limit: 30);
      if (!mounted) return;
      setState(() => _comments = page.items);
    } catch (_) {
      // ignore
    } finally {
      if (mounted) setState(() => _loadingComments = false);
    }
  }

  PlaySource? get _currentSource {
    final d = _detail;
    if (d == null || d.playSources.isEmpty) return null;
    final i = _sourceIndex.clamp(0, d.playSources.length - 1);
    return d.playSources[i];
  }

  PlayEpisode? get _currentEpisode {
    final s = _currentSource;
    if (s == null || s.episodes.isEmpty) return null;
    final i = _episodeIndex.clamp(0, s.episodes.length - 1);
    return s.episodes[i];
  }

  Future<void> _playEpisode({
    required int sourceIndex,
    required int episodeIndex,
  }) async {
    final detail = _detail;
    if (detail == null) return;
    if (sourceIndex < 0 || sourceIndex >= detail.playSources.length) return;
    final source = detail.playSources[sourceIndex];
    if (episodeIndex < 0 || episodeIndex >= source.episodes.length) return;
    final episode = source.episodes[episodeIndex];

    setState(() {
      _sourceIndex = sourceIndex;
      _episodeIndex = episodeIndex;
      _opening = true;
      _playError = null;
    });

    try {
      final resolved = await _api.resolvePlayDetailed(
        episode.url,
        customParseUrl: source.parseUrl.isNotEmpty ? source.parseUrl : null,
        needsParse: source.needsParse,
        from: source.code.isNotEmpty ? source.code : source.show,
        module: 'vod',
      );
      final playUrl = resolved.url.isNotEmpty ? resolved.url : episode.url;
      if (playUrl.isEmpty) throw Exception('未获取到可播放地址');
      if (resolved.sniff && resolved.url.isEmpty) {
        throw Exception('该线路需要嗅探解析，当前页面暂不支持');
      }

      final controller = _controller ?? MediaKitVideoController();
      _controller = controller;
      await controller.open(
        playUrl,
        headers: resolved.headers.isNotEmpty ? resolved.headers : null,
        play: true,
      );
      if (!mounted) return;
      setState(() => _opening = false);
      unawaited(
        _api.addHistory(
          vodId: detail.item.id,
          episodeIndex: episodeIndex,
          playSource: source.code.isNotEmpty ? source.code : source.show,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _opening = false;
        _playError = e.toString();
      });
    }
  }

  Future<void> _togglePlay() async {
    final c = _controller;
    if (c == null) {
      await _playEpisode(
        sourceIndex: _sourceIndex,
        episodeIndex: _episodeIndex,
      );
      return;
    }
    await c.playOrPause();
  }

  Future<void> _enterFullscreen() async {
    final c = _controller;
    if (c == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FullscreenPlayerPage(controller: c, title: _title),
      ),
    );
    if (!mounted) return;
    await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  Future<void> _toggleLike() async {
    final detail = _detail;
    if (detail == null) return;
    final next = !_liked;
    setState(() => _liked = next);
    try {
      final ok = await _api.toggleLike(vodId: detail.item.id, like: next);
      if (mounted) setState(() => _liked = ok);
    } catch (_) {
      if (mounted) setState(() => _liked = !next);
    }
  }

  Future<void> _toggleFavorite() async {
    final detail = _detail;
    if (detail == null) return;
    final next = !_favorited;
    setState(() => _favorited = next);
    try {
      final id = await _api.toggleFavorite(
        vodId: detail.item.id,
        favorite: next,
        favoriteId: _favoriteId,
      );
      if (!mounted) return;
      setState(() {
        _favorited = next;
        _favoriteId = id;
      });
    } catch (_) {
      if (mounted) setState(() => _favorited = !next);
    }
  }

  Future<void> _share() async {
    final detail = _detail;
    if (detail == null) return;
    final ep = _currentEpisode;
    final text = '《${detail.item.name}》${ep == null ? '' : ' ${ep.name}'}';
    await Share.share(text);
  }

  Future<void> _downloadCurrent() async {
    final detail = _detail;
    final source = _currentSource;
    final ep = _currentEpisode;
    if (detail == null || source == null || ep == null) {
      _toast('请先选择可下载的剧集');
      return;
    }
    try {
      DownloadManager().addAndStartTask(
        vodId: detail.item.id.toString(),
        vodName: detail.item.name,
        vodPic: detail.item.pic,
        url: ep.url,
        referer: source.referer,
        episode: ep.name,
        forceFormat: '',
      );
      _toast('已加入下载队列');
    } catch (e) {
      _toast('下载失败：$e');
    }
  }

  Future<void> _sendComment() async {
    final detail = _detail;
    final text = _commentController.text.trim();
    if (detail == null || text.isEmpty || _sendingComment) return;
    setState(() => _sendingComment = true);
    try {
      await _api.addComment(detail.item.id, text);
      _commentController.clear();
      await _loadComments();
      _toast('评论成功');
    } catch (e) {
      _toast('评论失败：$e');
    } finally {
      if (mounted) setState(() => _sendingComment = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String get _title => _detail?.item.name ?? '视频详情';

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      backgroundColor: GlassPalette.bgTop,
      appBar: AppBar(
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: _loading
          ? const Center(child: AppLoadingGif())
          : _error != null
          ? GlassErrorView(message: _error!, onRetry: _fetchDetail)
          : detail == null
          ? const GlassEmpty(message: '暂无详情')
          : _buildContent(detail),
    );
  }

  Widget _buildContent(VideoDetail detail) {
    final source = _currentSource;
    final episode = _currentEpisode;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
      children: [
        _buildPlayer(),
        const SizedBox(height: 10),
        if (_playError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _InlineError(
              message: _playError!,
              onRetry: () => _playEpisode(
                sourceIndex: _sourceIndex,
                episodeIndex: _episodeIndex,
              ),
            ),
          ),
        Text(
          detail.item.name,
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: GlassPalette.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _metaLine(detail),
          style: const TextStyle(fontSize: 13, color: GlassPalette.inkSoft),
        ),
        const SizedBox(height: 10),
        _buildActions(),
        if (detail.content.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            detail.content,
            style: const TextStyle(
              fontSize: 14,
              color: GlassPalette.inkSoft,
              height: 1.5,
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (detail.playSources.isEmpty)
          const GlassEmpty(message: '暂无可用播放线路')
        else ...[
          const Text(
            '播放线路',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: GlassPalette.ink,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < detail.playSources.length; i++)
                ChoiceChip(
                  label: Text(detail.playSources[i].show),
                  selected: i == _sourceIndex,
                  onSelected: (_) {
                    if (_sourceIndex == i) return;
                    setState(() {
                      _sourceIndex = i;
                      _episodeIndex = 0;
                      _playError = null;
                    });
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  '选集',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: GlassPalette.ink,
                  ),
                ),
              ),
              if (source != null)
                Text(
                  '${source.episodes.length} 集',
                  style: const TextStyle(
                    fontSize: 12,
                    color: GlassPalette.inkFaint,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (source == null || source.episodes.isEmpty)
            const Text('暂无选集', style: TextStyle(color: GlassPalette.inkSoft))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < source.episodes.length; i++)
                  ChoiceChip(
                    label: Text(source.episodes[i].name),
                    selected: i == _episodeIndex,
                    onSelected: (_) => _playEpisode(
                      sourceIndex: _sourceIndex,
                      episodeIndex: i,
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 10),
          if (episode != null)
            Text(
              '当前：${source?.show ?? ''} · ${episode.name}',
              style: const TextStyle(
                fontSize: 12,
                color: GlassPalette.inkFaint,
              ),
            ),
        ],
        const SizedBox(height: 18),
        _buildRecommendations(),
        const SizedBox(height: 18),
        _buildComments(),
      ],
    );
  }

  Widget _buildActions() {
    Widget btn(
      IconData icon,
      String label,
      VoidCallback onTap, {
      bool active = false,
    }) {
      final color = active ? GlassPalette.accent : GlassPalette.inkSoft;
      return InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(height: 4),
              Text(label, style: TextStyle(fontSize: 12, color: color)),
            ],
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        btn(
          _liked ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
          '点赞',
          _toggleLike,
          active: _liked,
        ),
        btn(
          _favorited ? Icons.star_rounded : Icons.star_outline_rounded,
          '收藏',
          _toggleFavorite,
          active: _favorited,
        ),
        btn(Icons.download_rounded, '下载', _downloadCurrent),
        btn(Icons.share_rounded, '分享', _share),
        btn(Icons.swap_horiz_rounded, '换源', () {
          // 换源：滚动到线路区域已在页面中；这里聚焦提示
          _toast('请在下方“播放线路”中切换线路');
        }),
      ],
    );
  }

  Widget _buildRecommendations() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '相关推荐',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: GlassPalette.ink,
          ),
        ),
        const SizedBox(height: 10),
        if (_recommendations.isEmpty)
          const Text('暂无相关推荐', style: TextStyle(color: GlassPalette.inkSoft))
        else
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _recommendations.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final v = _recommendations[index];
                return SizedBox(
                  width: 110,
                  child: PosterCard(
                    video: v,
                    onTap: () =>
                        openGlassPage(context, VideoDetailPage(vodId: v.id)),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildComments() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '评论',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: GlassPalette.ink,
                ),
              ),
            ),
            if (_loadingComments)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _commentController,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  hintText: '说点什么...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _sendingComment ? null : _sendComment,
              child: const Text('发送'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (_comments.isEmpty && !_loadingComments)
          const Text('暂无评论', style: TextStyle(color: GlassPalette.inkSoft))
        else
          ..._comments.map((c) => _CommentTile(comment: c)),
      ],
    );
  }

  Widget _buildPlayer() {
    final c = _controller;
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (c != null)
                ValueListenableBuilder<PlayerValue>(
                  valueListenable: c,
                  builder: (context, value, _) {
                    return c.buildView(fit: BoxFit.contain);
                  },
                )
              else
                const Center(child: AppLoadingGif(size: 72)),
              if (_opening)
                const Positioned.fill(
                  child: ColoredBox(
                    color: Color(0x33000000),
                    child: Center(child: AppLoadingGif(size: 64)),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _PlayerControls(
                  controller: c,
                  onPlayPause: _togglePlay,
                  onFullscreen: _enterFullscreen,
                ),
              ),
              if (c == null && !_opening)
                Positioned.fill(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => _playEpisode(
                        sourceIndex: _sourceIndex,
                        episodeIndex: _episodeIndex,
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.play_circle_fill_rounded,
                          color: Colors.white,
                          size: 64,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _metaLine(VideoDetail detail) {
    final parts = <String>[];
    if (detail.year.isNotEmpty) parts.add(detail.year);
    if (detail.area.isNotEmpty) parts.add(detail.area);
    if (detail.lang.isNotEmpty) parts.add(detail.lang);
    if (detail.score > 0) parts.add('${detail.score.toStringAsFixed(1)}分');
    if (detail.isEnd) parts.add('已完结');
    return parts.isEmpty ? '暂无信息' : parts.join(' · ');
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment});
  final CommentItem comment;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            comment.name,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: GlassPalette.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            comment.content,
            style: const TextStyle(color: GlassPalette.inkSoft, height: 1.4),
          ),
          const Divider(height: 16),
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              message,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

class _PlayerControls extends StatelessWidget {
  const _PlayerControls({
    required this.controller,
    required this.onPlayPause,
    required this.onFullscreen,
  });

  final MediaKitVideoController? controller;
  final VoidCallback onPlayPause;
  final VoidCallback onFullscreen;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return ValueListenableBuilder<PlayerValue>(
      valueListenable: c ?? ValueNotifier(const PlayerValue()),
      builder: (context, value, _) {
        final dur = value.duration;
        final pos = value.position;
        final maxMs = dur.inMilliseconds <= 0
            ? 1.0
            : dur.inMilliseconds.toDouble();
        final posMs = pos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble();
        return Container(
          padding: const EdgeInsets.fromLTRB(8, 24, 8, 6),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0xAA000000)],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 6,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 10,
                  ),
                ),
                child: Slider(
                  value: posMs,
                  min: 0,
                  max: maxMs,
                  onChanged: c == null
                      ? null
                      : (v) => c.seekTo(Duration(milliseconds: v.round())),
                ),
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: c == null ? null : onPlayPause,
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    '${_fmt(pos)} / ${_fmt(dur)}',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: c == null ? null : onFullscreen,
                    icon: const Icon(
                      Icons.fullscreen_rounded,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  String _fmt(Duration d) {
    final s = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    if (h > 0) {
      return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}';
  }
}

class _FullscreenPlayerPage extends StatefulWidget {
  const _FullscreenPlayerPage({required this.controller, required this.title});
  final MediaKitVideoController controller;
  final String title;

  @override
  State<_FullscreenPlayerPage> createState() => _FullscreenPlayerPageState();
}

class _FullscreenPlayerPageState extends State<_FullscreenPlayerPage> {
  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(child: widget.controller.buildView(fit: BoxFit.contain)),
            Positioned(
              top: 8,
              left: 8,
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _PlayerControls(
                controller: widget.controller,
                onPlayPause: () => widget.controller.playOrPause(),
                onFullscreen: () => Navigator.of(context).maybePop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
