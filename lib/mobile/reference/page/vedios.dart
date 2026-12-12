import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/api/mobile_api.dart';
import '../../core/models/video.dart';
import '../../theme/glass_theme.dart';
import '../../widgets/app_loading_gif.dart';
import '../../widgets/state_views.dart';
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

  MediaKitVideoController? _controller;

  @override
  void initState() {
    super.initState();
    _fetchDetail();
  }

  @override
  void dispose() {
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
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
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
      if (playUrl.isEmpty) {
        throw Exception('未获取到可播放地址');
      }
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
