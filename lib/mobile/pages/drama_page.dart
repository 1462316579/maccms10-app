import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

import '../core/api/mobile_api.dart';
import '../reference/services/download_manager.dart';
import '../reference/models/user_model.dart' as legacy_user;
import '../core/models/json_utils.dart';
import '../core/models/paged.dart';
import '../core/models/video.dart';
import '../core/navigation.dart';
import '../reference/models/ads_model.dart';
import '../core/app_config.dart';
import '../theme/glass_theme.dart';
import '../widgets/filter_edge_fade.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/poster_card.dart';
import '../widgets/state_views.dart';
import '../widgets/app_loading_gif.dart';
import '../widgets/drama_speed.dart';
import 'detail_page.dart';
import '../utils/sniff_webview.dart';
import 'module_search_page.dart';

part 'drama_detail_page.dart';

bool _looksLikeDirectMediaUrl(String url) {
  final lower = url.toLowerCase().split('?').first.split('#').first;
  return lower.endsWith('.m3u8') ||
      lower.endsWith('.mp4') ||
      lower.endsWith('.flv') ||
      lower.endsWith('.mp3') ||
      lower.endsWith('.m4a') ||
      lower.endsWith('.ts') ||
      lower.endsWith('.mkv') ||
      lower.endsWith('.webm');
}

Future<String> _extractPlayableFromPage(String candidate) async {
  final v = candidate.trim();
  if (!isValidPlayUrl(v)) return '';
  if (_looksLikeDirectMediaUrl(v)) return v;
  try {
    final resp = await http
        .get(
          Uri.parse(v),
          headers: const {
            'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
            'Range': 'bytes=0-0',
          },
        )
        .timeout(const Duration(seconds: 8));
    final ct = (resp.headers['content-type'] ?? '').toLowerCase();
    final isMedia =
        ct.contains('video') ||
        ct.contains('audio') ||
        ct.contains('mpegurl') ||
        ct.contains('application/vnd.apple') ||
        ct.contains('application/octet-stream');
    if (isMedia) return v;
    if (!ct.contains('html') && !ct.contains('json') && !ct.contains('text')) {
      return v;
    }
    final full = await http
        .get(
          Uri.parse(v),
          headers: const {
            'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
          },
        )
        .timeout(const Duration(seconds: 8));
    final body = full.body;
    final m =
        RegExp(r'''(https?:\/\/[^\s"'<>]+?\.m3u8[^\s"'<>]*)''')
            .firstMatch(body) ??
        RegExp(r'''(https?:\/\/[^\s"'<>]+?\.mp4[^\s"'<>]*)''').firstMatch(body);
    final found = (m?.group(1) ?? '').replaceAll(r'\/', '/').trim();
    if (isValidPlayUrl(found)) return found;
  } catch (_) {}
  return v;
}

Future<String> _resolveDramaPlayUrl(
  BuildContext context, {
  required MobileApi api,
  required String rawUrl,
  required PlaySource source,
}) async {
  final raw = rawUrl.trim().replaceAll(r'\/', '/');
  final needsParse = source.needsParse;
  final from = source.code.isNotEmpty ? source.code : source.show;
  final parseUrl = source.parseUrl.trim();

  // 解析由后端接口完成（不在客户端直连第三方解析接口）
  try {
    final resolved = await resolveWithSniff(
      context,
      api: api,
      rawUrl: raw,
      customParseUrl: parseUrl.isNotEmpty ? parseUrl : null,
      needsParse: needsParse,
      from: from,
      module: 'drama',
      mid: 13,
    );
    final v = (resolved ?? '').trim();
    if (isValidPlayUrl(v)) {
      final playable = await _extractPlayableFromPage(v);
      if (isValidPlayUrl(playable)) return playable;
      return v;
    }
  } catch (_) {}

  // 兜底：再请求后端解析
  try {
    final parsed = await api.resolvePlayDetailed(
      raw,
      customParseUrl: parseUrl.isNotEmpty ? parseUrl : null,
      needsParse: true,
      from: from,
      module: 'drama',
      mid: 13,
    );
    final u = parsed.url.trim();
    if (isValidPlayUrl(u)) {
      final playable = await _extractPlayableFromPage(u);
      if (isValidPlayUrl(playable)) return playable;
      return u;
    }
  } catch (_) {}

  // 直连源兜底：原始地址（必要时从分享页提取真实媒体地址）
  if (isValidPlayUrl(raw)) {
    if (!needsParse) {
      final playable = await _extractPlayableFromPage(raw);
      if (isValidPlayUrl(playable)) return playable;
    }
    if (_looksLikeDirectMediaUrl(raw)) return raw;
    return raw;
  }
  return '';
}

/// 短剧模块：分类、搜索、分页列表与短剧详情。
class DramaPage extends StatefulWidget {
  const DramaPage({
    super.key,
    this.asTab = false,
    this.tabActive = true,
    this.onFeedModeChanged,
  });

  final bool asTab;
  final bool tabActive;
  final ValueChanged<bool>? onFeedModeChanged;

  @override
  State<DramaPage> createState() => _DramaPageState();
}

class _DramaListCache {
  const _DramaListCache({required this.items, required this.page});
  final List<Map<String, dynamic>> items;
  final int page;
}

class _DramaPageState extends State<DramaPage> {
  final _api = MobileApi.instance;
  final PageController _feedController = PageController();
  final ScrollController _extendScrollController = ScrollController();
  final ScrollController _categoryScrollController = ScrollController();
  late Future<List<dynamic>> _categoriesFuture;
  List<Map<String, dynamic>> _items = const [];
  int _selectedCategory = 0;
  int _page = 1;
  bool _loading = true;
  bool _loadingMore = false;
  String _keyword = '';
  String? _error;
  int _generation = 0;
  final _random = Random();
  int _activeIndex = 0;
  int _recommendationGeneration = 0;
  final Map<int, VideoDetail> _recommendedDetails = {};
  final Map<int, int> _recommendedEpisodes = {};
  final Map<int, int> _recommendedSources = {};
  final Map<int, int> _recommendedPositions = {};
  bool _detailOpen = false;
  final Map<String, _DramaListCache> _listCache = {};

  Map<String, List<String>> _extendOptions = {};
  String _selectedClass = '全部';
  String _selectedSort = 'new';

  bool _initialLoaded = false;

  @override
  void initState() {
    unawaited(AdsManager.instance.showInterstitialAd());
    super.initState();
    if (widget.tabActive || !widget.asTab) {
      _categoriesFuture = _api.fetchTypes(mid: AppConfig.dramaMid);
      _initialLoaded = true;
      _load(refresh: true);
    } else {
      // 短剧分类懒加载：进入 tab 时再加载
      _categoriesFuture = Future.value(const <dynamic>[]);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _notifyFeedMode());
  }

  @override
  void didUpdateWidget(covariant DramaPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tabActive && !oldWidget.tabActive) {
      // 每次进入短剧页都重新加载分类和列表
      setState(() {
        _categoriesFuture = _api.fetchTypes(mid: AppConfig.dramaMid);
        _page = 1;
        _items = const [];
      });
      _load(refresh: true);
      WidgetsBinding.instance.addPostFrameCallback((_) => _notifyFeedMode());
    }
  }

  @override
  void dispose() {
    _feedController.dispose();
    _extendScrollController.dispose();
    _categoryScrollController.dispose();
    super.dispose();
  }

  bool get _hasExtendFilter => _selectedClass != '全部' || _selectedSort != 'new';

  Future<void> _fetchExtends() async {
    if (_selectedCategory <= 0) {
      if (mounted) setState(() => _extendOptions = {});
      return;
    }
    try {
      final res = await _api.fetchVodExtends(
        typeId: _selectedCategory,
        mid: AppConfig.dramaMid,
      );
      if (!mounted) return;
      List<String> pick(String key) {
        final raw = res[key];
        if (raw is List)
          return raw
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList();
        if (raw is String && raw.isNotEmpty)
          return raw
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toList();
        return const [];
      }

      setState(() {
        _extendOptions = {
          'area': pick('area'),
          'lang': pick('lang'),
          'year': pick('year'),
          'class': pick('class'),
        };
      });
    } catch (_) {
      if (mounted) setState(() => _extendOptions = {});
    }
  }

  String get _listCacheKey {
    final cls = _selectedClass == '全部' ? '' : _selectedClass;
    return '${_selectedCategory}|${_keyword.trim()}|$cls|$_selectedSort|$_isFeedMode|$_hasExtendFilter';
  }

  Future<void> _load({bool refresh = false}) async {
    if (refresh) {
      _page = 1;
      _items = const [];
    }
    if (_loadingMore && !refresh) return;
    final generation = ++_generation;
    final page = _page;
    setState(() {
      _loading = page == 1;
      _loadingMore = page > 1;
      if (page == 1) _error = null;
    });
    try {
      late final Paged<Map<String, dynamic>> result;
      if (!_isFeedMode && _hasExtendFilter) {
        result = await _api.fetchVodExtendList(
          typeId: _selectedCategory,
          mid: AppConfig.dramaMid,
          page: page,
          limit: 20,
          className: _selectedClass == '全部' ? '' : _selectedClass,
          sort: _selectedSort,
        );
      } else {
        result = await _api.fetchDramaList(
          typeId: _selectedCategory,
          keyword: _keyword,
          page: page,
          limit: 20,
        );
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        final pageItems = [...result.items];
        if (page == 1 && _keyword.isEmpty && _isFeedMode)
          pageItems.shuffle(_random);
        _items = page == 1 ? pageItems : [..._items, ...pageItems];
        _loading = false;
        _loadingMore = false;
        _listCache[_listCacheKey] = _DramaListCache(items: _items, page: page);
      });
      if (page == 1 && result.items.isNotEmpty && _isFeedMode) {
        _activeIndex = 0;
        _recommendationGeneration++;
        _startRandomFeedAt(_activeIndex);
      }
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = error.toString();
      });
      showGlassMessage(context, '加载短剧失败：$error');
    }
  }

  void _resetExtends() {
    _selectedClass = '全部';
    _selectedSort = 'new';
  }

  bool get _isFeedMode => _selectedCategory == 0 && _keyword.isEmpty;

  void _notifyFeedMode() {
    widget.onFeedModeChanged?.call(_isFeedMode);
  }

  @override
  Widget build(BuildContext context) {
    final feedMode = _isFeedMode;
    const dramaGradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF2B1F5C), Color(0xFF1B2F5E), Color(0xFF183B5A)],
    );
    return Scaffold(
      // 推荐页纯黑背景（全屏播放器）；分类页保留短剧渐变背景。
      backgroundColor: feedMode ? Colors.black : Colors.transparent,
      body: feedMode
          ? ColoredBox(color: Colors.black, child: _buildFeed(context))
          : DecoratedBox(
              decoration: const BoxDecoration(gradient: dramaGradient),
              child: _buildCategoryGrid(context),
            ),
    );
  }

  Widget _buildFeed(BuildContext context) {
    // 短剧推荐是全屏播放器；顶部叠加分类/推荐栏，方便切换到分类筛选。
    final feed = _items.isEmpty && !_loading
        ? const GlassEmpty(message: '暂无短剧')
        : PageView.builder(
            controller: _feedController,
            scrollDirection: Axis.vertical,
            itemCount: _items.length,
            onPageChanged: (index) {
              final forward = index > _activeIndex;
              setState(() {
                if (forward) _recommendedPositions[index] = 0;
                _activeIndex = index;
                _recommendationGeneration++;
              });
              _startRandomFeedAt(index);
              if (index >= _items.length - 2 && !_loadingMore) {
                _page++;
                _load();
              }
            },
            itemBuilder: (context, index) {
              if (index >= _items.length) {
                return const Center(child: CircularProgressIndicator());
              }
              final item = _items[index];
              final id = asInt(
                item['vod_id'] ?? item['drama_id'] ?? item['id'],
              );
              return _DramaFeedCard(
                key: ValueKey('${item['vod_id'] ?? item['id']}:$index'),
                item: VideoItem.fromJson(item),
                api: _api,
                isActive:
                    index == _activeIndex && widget.tabActive && !_detailOpen,
                detail: _recommendedDetails[index],
                initialEpisodeIndex: _recommendedEpisodes[index] ?? 0,
                initialSourceIndex: _recommendedSources[index] ?? 0,
                initialPositionSeconds: _recommendedPositions[index] ?? 0,
                onPositionChanged: (pos) => _recommendedPositions[index] = pos,
                onNext: () {
                  if (index + 1 < _items.length && _feedController.hasClients) {
                    _recommendedPositions[index + 1] = 0;
                    _feedController.nextPage(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeOut,
                    );
                  }
                },
                onOpen: (sourceIndex, episodeIndex, positionSeconds) async {
                  if (id <= 0) return;
                  final detail = _recommendedDetails[index];
                  _recommendedSources[index] = sourceIndex;
                  _recommendedEpisodes[index] = episodeIndex;
                  _recommendedPositions[index] = positionSeconds;
                  setState(() => _detailOpen = true);
                  final result = await Navigator.of(context)
                      .push<Map<String, dynamic>>(
                        MaterialPageRoute(
                          builder: (_) => DramaDetailPage(
                            vodId: id,
                            initialDetail: detail,
                            initialSourceIndex: sourceIndex,
                            initialEpisodeIndex: episodeIndex,
                            initialPositionSeconds: positionSeconds,
                          ),
                        ),
                      );
                  if (!mounted) return;
                  setState(() {
                    _detailOpen = false;
                    if (result != null) {
                      _recommendedSources[index] = asInt(
                        result['sourceIndex'],
                        sourceIndex,
                      );
                      _recommendedEpisodes[index] = asInt(
                        result['episodeIndex'],
                        episodeIndex,
                      );
                      _recommendedPositions[index] = asInt(
                        result['positionSeconds'],
                        positionSeconds,
                      );
                    }
                    _recommendationGeneration++;
                  });
                  if (_activeIndex == index) _startRandomFeedAt(index);
                },
              );
            },
          );
    return Stack(
      children: [
        Positioned.fill(child: feed),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Container(
            padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xAA000000), Color(0x00000000)],
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTopBar(dark: true),
                _buildCategoryTabs(dark: true),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryGrid(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          _buildTopBar(dark: dark),
          _buildCategoryTabs(dark: dark),
          if (_selectedCategory > 0) _buildExtendSelector(),
          Expanded(
            child: _loading && _items.isEmpty
                ? const GlassLoading()
                : _error != null && _items.isEmpty
                ? GlassErrorView(
                    message: _error!,
                    onRetry: () => _load(refresh: true),
                  )
                : _items.isEmpty
                ? GlassEmpty(message: _keyword.isEmpty ? '暂无短剧' : '没有找到相关短剧')
                : RefreshIndicator(
                    onRefresh: () async {
                      await _fetchExtends();
                      await _load(refresh: true);
                    },
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (notification) {
                        if (notification.metrics.extentAfter < 320 &&
                            !_loadingMore &&
                            !_loading) {
                          _page++;
                          _load();
                        }
                        return false;
                      },
                      child: GridView.builder(
                        cacheExtent: 800,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 10,
                              childAspectRatio: 0.55,
                            ),
                        itemCount: _items.length + (_loadingMore ? 1 : 0),
                        itemBuilder: (context, index) {
                          if (index >= _items.length) {
                            return const Center(
                              child: CircularProgressIndicator(strokeWidth: 2),
                            );
                          }
                          final item = VideoItem.fromJson(_items[index]);
                          return PosterCard(
                            video: item,
                            onTap: () => openGlassPage(
                              context,
                              DramaDetailPage(vodId: item.id),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildExtendSelector() {
    final hasOptions = _extendOptions.values.any((v) => v.isNotEmpty);
    if (!hasOptions) return const SizedBox.shrink();
    Widget chip(String text, bool selected, VoidCallback onTap) {
      return GlassPill(
        label: text,
        selected: selected,
        compact: true,
        onTap: onTap,
      );
    }

    Widget row(
      String key,
      String selected,
      List<String> options,
      ValueChanged<String> onChanged,
    ) {
      final all = ['全部', ...options.where((e) => e != '全部')];
      return FilterEdgeFade(
        child: SingleChildScrollView(
          controller: key == 'class' ? _extendScrollController : null,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (final opt in all)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: chip(opt, selected == opt && opt != '全部', () {
                    if (selected != opt) onChanged(opt);
                  }),
                ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((_extendOptions['class'] ?? []).isNotEmpty)
            row('class', _selectedClass, _extendOptions['class']!, (v) {
              setState(() => _selectedClass = v);
              _load(refresh: true);
            }),
        ],
      ),
    );
  }

  Widget _buildTopBar({required bool dark}) {
    final fg = dark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final fill = dark
        ? Colors.black.withValues(alpha: .35)
        : const Color(0xFFF2F3F5);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: GestureDetector(
        onTap: () => openGlassPage(
          context,
          const ModuleSearchPage(title: '短剧', mid: 13),
        ),
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: Theme.of(context).brightness == Brightness.dark
                ? Colors.white.withValues(alpha: 0.08)
                : const Color(0xFFF2F3F5),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Icon(
                Icons.search_rounded,
                size: 20,
                color: Theme.of(context).colorScheme.onSurface
                    .withValues(alpha: 0.55),
              ),
              const SizedBox(width: 8),
              Text(
                '搜索短剧',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.45),
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoryTabs({required bool dark}) {
    final fg = dark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    return SizedBox(
      height: 44,
      child: FutureBuilder<List<dynamic>>(
        future: _categoriesFuture,
        builder: (context, snapshot) {
          final categories = snapshot.data ?? const [];
          return ListView(
            controller: _categoryScrollController,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              _feedCategory(0, '推荐', dark: dark, fg: fg),
              for (final category in categories)
                _feedCategory(category.id, category.name, dark: dark, fg: fg),
            ],
          );
        },
      ),
    );
  }

  legacy_user.WatchHistoryItem? _watchedDrama(int playId) {
    for (final h in legacy_user.UserStore().watchHistory) {
      if (h.mid == 13 && h.videoId == playId.toString()) return h;
    }
    return null;
  }

  (int sourceIndex, int episodeIndex, int positionSeconds) _pickDramaStart(
    VideoDetail detail,
    int playId,
  ) {
    final sources = detail.playSources
        .where((s) => s.episodes.isNotEmpty)
        .toList();
    if (sources.isEmpty) return (0, 0, 0);
    final watched = _watchedDrama(playId);
    if (watched != null) {
      var si = detail.playSources.indexWhere(
        (s) => s.code == watched.playFrom && s.episodes.isNotEmpty,
      );
      if (si < 0)
        si = detail.playSources.indexWhere((s) => s.episodes.isNotEmpty);
      si = si < 0 ? 0 : si;
      final maxEp = detail.playSources[si].episodes.length - 1;
      final ei = watched.episodeIndex.clamp(0, maxEp < 0 ? 0 : maxEp);
      return (si, ei, watched.positionSeconds);
    }
    final source = sources.first;
    final si = detail.playSources.indexOf(source);
    return (si < 0 ? 0 : si, 0, 0);
  }

  Future<void> _startRandomFeedAt(int index) async {
    if (!_isFeedMode) return;
    if (index < 0 || index >= _items.length) return;
    final generation = _recommendationGeneration;
    final playId = asInt(_items[index]['vod_id'] ?? _items[index]['id']);
    if (playId <= 0) return;
    if (_recommendedDetails.containsKey(index)) {
      final detail = _recommendedDetails[index]!;
      if (detail.playSources.any((s) => s.episodes.isNotEmpty)) {
        final pick = _pickDramaStart(detail, playId);
        setState(() {
          _recommendedSources[index] = pick.$1;
          _recommendedEpisodes[index] = pick.$2;
          _recommendedPositions[index] = pick.$3;
        });
        return;
      }
    }
    try {
      final detail = await _api.fetchDramaVideoDetail(playId);
      if (!mounted || generation != _recommendationGeneration) return;
      if (!detail.playSources.any((s) => s.episodes.isNotEmpty)) return;
      final pick = _pickDramaStart(detail, playId);
      if (mounted && generation == _recommendationGeneration) {
        setState(() {
          _recommendedDetails[index] = detail;
          _recommendedEpisodes[index] = pick.$2;
          _recommendedSources[index] = pick.$1;
          _recommendedPositions[index] = pick.$3;
        });
      }
    } catch (_) {
      // Keep the poster visible if random recommendation playback cannot load.
    }
  }

  Widget _feedCategory(
    int id,
    String label, {
    required bool dark,
    required Color fg,
  }) => Padding(
    padding: const EdgeInsets.only(right: 16),
    child: InkWell(
      onTap: () async {
        if (_selectedCategory == id) return;
        setState(() {
          _selectedCategory = id;
          _page = 1;
          _activeIndex = 0;
          _resetExtends();
        });
        _notifyFeedMode();
        final key = _listCacheKey;
        final cached = _listCache[key];
        if (cached != null && cached.items.isNotEmpty) {
          setState(() {
            _items = cached.items;
            _page = cached.page;
            _loading = false;
            _loadingMore = false;
            _error = null;
          });
          unawaited(_fetchExtends());
          return;
        }
        setState(() {
          _items = const [];
        });
        // 内容优先加载，筛选项并行预加载
        unawaited(_fetchExtends());
        _load(refresh: true);
      },
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            color: _selectedCategory == id ? fg : fg.withValues(alpha: 0.65),
            fontSize: 16,
            fontWeight: _selectedCategory == id
                ? FontWeight.bold
                : FontWeight.normal,
          ),
        ),
      ),
    ),
  );
}

class _DramaFeedCard extends StatefulWidget {
  const _DramaFeedCard({
    super.key,
    required this.item,
    required this.api,
    required this.onOpen,
    required this.isActive,
    required this.detail,
    required this.initialEpisodeIndex,
    required this.initialSourceIndex,
    this.initialPositionSeconds = 0,
    required this.onNext,
    this.onPositionChanged,
  });
  final VideoItem item;
  final MobileApi api;
  final void Function(int sourceIndex, int episodeIndex, int positionSeconds)
  onOpen;
  final bool isActive;
  final VideoDetail? detail;
  final int initialEpisodeIndex;
  final int initialSourceIndex;
  final int initialPositionSeconds;
  final VoidCallback onNext;
  final ValueChanged<int>? onPositionChanged;

  @override
  State<_DramaFeedCard> createState() => _DramaFeedCardState();
}

class _DramaFeedCardState extends State<_DramaFeedCard> {
  VideoPlayerController? _controller;
  int _playGeneration = 0;
  bool _videoLoading = false;
  String? _videoError;
  bool _danmaku = true;
  bool _favorite = false;
  bool _liked = false;
  bool _busy = false;
  bool _showHeartAnim = false;
  Timer? _heartAnimTimer;
  int? _sourceIndexOverride;
  int? _episodeIndexOverride;
  int _lastHistorySaveSecond = -1;
  bool _isPlaying = false;
  bool _userPaused = false;
  final _speed = DramaSpeedController();
  bool _completionOpened = false;
  final _commentController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _speed.onSpeedChanged = _setSpeed;
    _restoreStatus();
    _syncPlayback();
  }

  @override
  void didUpdateWidget(covariant _DramaFeedCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final contentChanged =
        oldWidget.detail != widget.detail ||
        oldWidget.initialEpisodeIndex != widget.initialEpisodeIndex ||
        oldWidget.initialSourceIndex != widget.initialSourceIndex;
    if (contentChanged) {
      _sourceIndexOverride = null;
      _episodeIndexOverride = null;
      _completionOpened = false;
    }
    if (oldWidget.isActive != widget.isActive || contentChanged) {
      _syncPlayback();
    }
  }

  @override
  void dispose() {
    _speed.onSpeedChanged = null;
    _speed.dispose();
    _heartAnimTimer?.cancel();
    _saveWatchProgress();
    _playGeneration++;
    _controller?.dispose();
    _commentController.dispose();
    super.dispose();
  }

  Future<void> _setSpeed(double speed) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.setPlaybackSpeed(speed);
    } catch (_) {}
  }

  Future<void> _syncPlayback() async {
    final generation = ++_playGeneration;
    _completionOpened = false;
    final oldController = _controller;
    _controller = null;
    _isPlaying = false;
    if (oldController != null) {
      _saveWatchProgress(oldController);
      await oldController.dispose();
    }
    if (!widget.isActive || !mounted) return;
    final detail = widget.detail;
    if (detail == null || detail.playSources.isEmpty) return;
    final sourceIndex = (_sourceIndexOverride ?? widget.initialSourceIndex)
        .clamp(0, detail.playSources.length - 1);
    final source = detail.playSources[sourceIndex];
    if (source.episodes.isEmpty) return;
    final episodeIndex = (_episodeIndexOverride ?? widget.initialEpisodeIndex)
        .clamp(0, source.episodes.length - 1);
    setState(() {
      _videoLoading = true;
      _videoError = null;
    });
    try {
      final resolvedUrl = await _resolveDramaPlayUrl(
        context,
        api: widget.api,
        rawUrl: source.episodes[episodeIndex].url,
        source: source,
      );
      if (!mounted || generation != _playGeneration) return;
      if (!isValidPlayUrl(resolvedUrl)) {
        setState(() {
          _videoLoading = false;
          _videoError = '播放失败';
        });
        return;
      }
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(resolvedUrl),
        httpHeaders: {
          if (source.referer.isNotEmpty) 'Referer': source.referer,
          'User-Agent': 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 Chrome/124.0 Mobile Safari/537.36',
        },
      );
      try {
        await controller.initialize();
      } catch (_) {
        await controller.dispose();
        rethrow;
      }
      if (!mounted || generation != _playGeneration) {
        await controller.dispose();
        return;
      }
      controller.setLooping(false);
      controller.addListener(() => _onVideoChanged(controller));
      setState(() {
        _controller = controller;
        _videoLoading = false;
        _isPlaying = true;
        _userPaused = false;
      });
      await controller.play();
      await controller.setPlaybackSpeed(_speed.currentSpeed);
      final seekTo = widget.initialPositionSeconds;
      if (seekTo > 0) {
        await controller.seekTo(Duration(seconds: seekTo));
      }
      unawaited(
        legacy_user.UserStore().addWatchHistory(
          legacy_user.WatchHistoryItem(
            mid: 13,
            videoId: widget.item.id.toString(),
            episodeIndex: episodeIndex,
            positionSeconds: seekTo > 0 ? seekTo : 0,
            playFrom: source.code,
            timestamp: DateTime.now(),
            videoTitle: widget.item.name,
            videoCover: widget.item.pic,
          ),
        ),
      );
    } catch (error) {
      final failedController = _controller;
      _controller = null;
      _isPlaying = false;
      await failedController?.dispose();
      if (!mounted || generation != _playGeneration) return;
      setState(() {
        _videoLoading = false;
        _videoError = '播放失败';
      });
    }
  }

  void _saveWatchProgress([VideoPlayerController? c]) {
    final controller = c ?? _controller;
    final detail = widget.detail;
    if (controller == null || detail == null || detail.playSources.isEmpty)
      return;
    final si = (_sourceIndexOverride ?? widget.initialSourceIndex).clamp(
      0,
      detail.playSources.length - 1,
    );
    final source = detail.playSources[si];
    if (source.episodes.isEmpty) return;
    final ei = (_episodeIndexOverride ?? widget.initialEpisodeIndex).clamp(
      0,
      source.episodes.length - 1,
    );
    final pos = controller.value.position.inSeconds;
    if (pos == _lastHistorySaveSecond) return;
    _lastHistorySaveSecond = pos;
    widget.onPositionChanged?.call(pos);
    unawaited(
      legacy_user.UserStore().addWatchHistory(
        legacy_user.WatchHistoryItem(
          mid: 13,
          videoId: widget.item.id.toString(),
          episodeIndex: ei,
          positionSeconds: pos,
          playFrom: source.code,
          timestamp: DateTime.now(),
          videoTitle: widget.item.name,
          videoCover: widget.item.pic,
        ),
      ),
    );
  }

  void _onVideoChanged(VideoPlayerController controller) {
    if (!mounted || !identical(controller, _controller)) return;
    if (controller.value.hasError) {
      setState(() {
        _videoLoading = false;
        _isPlaying = false;
        _videoError = '播放失败';
      });
      return;
    }
    final playing = controller.value.isPlaying;
    final pos = controller.value.position.inSeconds;
    if (playing != _isPlaying) {
      setState(() => _isPlaying = playing);
    }
    if (pos - _lastHistorySaveSecond >= 5 || controller.value.isCompleted) {
      _saveWatchProgress(controller);
    }
    if (controller.value.isCompleted && !_completionOpened) {
      _completionOpened = true;
      _controller?.pause();
      _openDetail();
    }
  }

  Future<void> _restoreStatus() async {
    try {
      final values = await Future.wait<bool>([
        widget.api.isFavorite(widget.item.id, mid: AppConfig.dramaMid),
        widget.api.isLiked(widget.item.id, mid: AppConfig.dramaMid),
      ]);
      if (mounted) {
        setState(() {
          _favorite = values[0];
          _liked = values[1];
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleFavorite() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _favorite = !_favorite;
    });
    try {
      await widget.api.toggleFavorite(
        vodId: widget.item.id,
        favorite: _favorite,
        mid: AppConfig.dramaMid,
      );
    } catch (_) {
      if (mounted) setState(() => _favorite = !_favorite);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleLike() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _liked = !_liked;
    });
    try {
      await widget.api.toggleLike(
        vodId: widget.item.id,
        like: _liked,
        mid: AppConfig.dramaMid,
      );
    } catch (_) {
      if (mounted) setState(() => _liked = !_liked);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _onDoubleTapLike() async {
    // 双击只点赞，不取消点赞
    _heartAnimTimer?.cancel();
    setState(() => _showHeartAnim = true);
    _heartAnimTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) setState(() => _showHeartAnim = false);
    });
    if (_liked || _busy) return;
    setState(() {
      _busy = true;
      _liked = true;
    });
    try {
      await widget.api.toggleLike(
        vodId: widget.item.id,
        like: true,
        mid: AppConfig.dramaMid,
      );
    } catch (_) {
      if (mounted) setState(() => _liked = false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _downloadCurrent() async {
    final detail = widget.detail;
    if (detail == null || detail.playSources.isEmpty) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('暂无可下载资源')));
      return;
    }
    final si = (_sourceIndexOverride ?? widget.initialSourceIndex).clamp(
      0,
      detail.playSources.length - 1,
    );
    final source = detail.playSources[si];
    if (source.episodes.isEmpty) return;
    final ei = (_episodeIndexOverride ?? widget.initialEpisodeIndex).clamp(
      0,
      source.episodes.length - 1,
    );
    final ep = source.episodes[ei];
    try {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('开始解析下载地址...'),
            duration: Duration(seconds: 1),
          ),
        );
      final resolvedUrl = await _resolveDramaPlayUrl(
        context,
        api: widget.api,
        rawUrl: ep.url,
        source: source,
      );
      if (resolvedUrl.isEmpty) {
        throw Exception('无法获取下载地址');
      }
      DownloadManager().addAndStartTask(
        vodId: widget.item.id.toString(),
        vodName: widget.item.name,
        vodPic: widget.item.pic,
        url: resolvedUrl,
        referer: '',
        episode: ep.name.isNotEmpty ? ep.name : '第${ei + 1}集',
        forceFormat:
            resolvedUrl.toLowerCase().split('?').first.endsWith('.m3u8')
            ? 'hls'
            : 'mp4',
        mid: AppConfig.dramaMid,
        contentType: 'drama',
      );
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('已加入下载队列')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('下载失败：$e')));
    }
  }

  Future<void> _openComments() async {
    try {
      final comments = await widget.api.fetchComments(
        widget.item.id,
        mid: AppConfig.dramaMid,
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              18,
              18,
              MediaQuery.viewInsetsOf(sheetContext).bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconButton(
                      icon: const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Colors.white,
                      ),
                      onPressed: () => Navigator.of(sheetContext).pop(),
                    ),
                    Expanded(
                      child: Text(
                        '评论和剧评 ${comments.total}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 260,
                  child: comments.items.isEmpty
                      ? const Center(
                          child: Text(
                            '暂无评论',
                            style: TextStyle(color: Colors.white70),
                          ),
                        )
                      : ListView(
                          children: [
                            for (final comment in comments.items)
                              ListTile(
                                title: Text(
                                  comment.name,
                                  style: const TextStyle(color: Colors.white70),
                                ),
                                subtitle: Text(
                                  comment.content,
                                  style: const TextStyle(color: Colors.white),
                                ),
                              ),
                          ],
                        ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _commentController,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: '说点什么…',
                          hintStyle: TextStyle(
                            color: Colors.white.withValues(alpha: 0.45),
                          ),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.08),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () async {
                        final text = _commentController.text.trim();
                        if (text.isEmpty) return;
                        try {
                          await widget.api.addComment(
                            widget.item.id,
                            text,
                            mid: AppConfig.dramaMid,
                          );
                          _commentController.clear();
                          if (sheetContext.mounted) {
                            Navigator.of(sheetContext).pop();
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(
                              context,
                            ).showSnackBar(SnackBar(content: Text('评论失败：$e')));
                          }
                        }
                      },
                      icon: const Icon(Icons.send_rounded, color: Colors.white),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('加载评论失败：$e')));
      }
    }
  }

  void _openDetail() {
    final c = _controller;
    final pos = c?.value.position.inSeconds ?? 0;
    final detail = widget.detail;
    final si = detail == null || detail.playSources.isEmpty
        ? 0
        : (_sourceIndexOverride ?? widget.initialSourceIndex).clamp(
            0,
            detail.playSources.length - 1,
          );
    final ei =
        detail == null ||
            detail.playSources.isEmpty ||
            detail.playSources[si].episodes.isEmpty
        ? 0
        : (_episodeIndexOverride ?? widget.initialEpisodeIndex).clamp(
            0,
            detail.playSources[si].episodes.length - 1,
          );
    c?.pause();
    widget.onOpen(si, ei, pos);
  }

  Future<void> _switchSource() async {
    final detail = widget.detail;
    if (detail == null || detail.playSources.isEmpty) {
      showGlassMessage(context, '暂无可切换源');
      return;
    }
    final current = (_sourceIndexOverride ?? widget.initialSourceIndex).clamp(
      0,
      detail.playSources.length - 1,
    );
    final selected = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '切换播放源',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            for (var i = 0; i < detail.playSources.length; i++)
              ListTile(
                title: Text(
                  detail.playSources[i].show,
                  style: TextStyle(
                    color: i == current ? GlassPalette.accent : Colors.white,
                  ),
                ),
                trailing: i == current
                    ? const Icon(Icons.check, color: GlassPalette.accent)
                    : null,
                onTap: () => Navigator.of(ctx).pop(i),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (selected == null || selected == current) return;
    setState(() {
      _sourceIndexOverride = selected;
      _episodeIndexOverride = 0;
    });
    _syncPlayback();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onDoubleTap: _onDoubleTapLike,
      onTap: () {
        final c = _controller;
        if (c == null || !c.value.isInitialized) return;
        if (c.value.isPlaying) {
          c.pause();
          setState(() => _userPaused = true);
        } else {
          c.play();
          setState(() => _userPaused = false);
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF2B1F5C),
                  Color(0xFF1B2F5E),
                  Color(0xFF183B5A),
                ],
              ),
            ),
          ),
          if (widget.item.pic.trim().isNotEmpty)
            Positioned.fill(
              child: CachedNetworkImage(
                imageUrl: widget.api.imageUrl(widget.item.pic),
                fit: BoxFit.cover,
                fadeInDuration: Duration.zero,
                fadeOutDuration: Duration.zero,
                placeholder: (_, __) => const SizedBox.shrink(),
                errorWidget: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          if (_controller != null &&
              _controller!.value.isInitialized &&
              (_controller!.value.isPlaying ||
                  _controller!.value.position.inMilliseconds > 0))
            Center(
              child: SizedBox.expand(
                child: FittedBox(
                  fit: _controller!.value.aspectRatio >= 1
                      ? BoxFit.contain
                      : BoxFit.cover,
                  child: SizedBox(
                    width: _controller!.value.size.width,
                    height: _controller!.value.size.height,
                    child: VideoPlayer(_controller!),
                  ),
                ),
              ),
            ),
          if (_controller == null || !_controller!.value.isInitialized)
            Center(
              child: _videoLoading
                  ? const CircularProgressIndicator(color: Colors.white)
                  : Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.black45,
                        borderRadius: BorderRadius.circular(32),
                        border: Border.all(color: Colors.white70),
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 42,
                      ),
                    ),
            ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x99000000),
                  Colors.transparent,
                  Color(0xD9000000),
                ],
                stops: [0, .38, 1],
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: MediaQuery.sizeOf(context).width * .34,
            child: DramaSideSpeedGesture(speed: _speed),
          ),
          Positioned(
            right: 12,
            bottom: 28,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _action(
                  Icons.swap_horiz_rounded,
                  Colors.white,
                  '换源',
                  _switchSource,
                ),
                _action(
                  Icons.star_rounded,
                  _favorite ? Colors.amber : Colors.white,
                  '收藏',
                  _toggleFavorite,
                ),
                _action(
                  Icons.chat_bubble_rounded,
                  Colors.white,
                  '评论',
                  _openComments,
                ),
                _action(
                  Icons.favorite_rounded,
                  _liked ? Colors.redAccent : Colors.white,
                  '点赞',
                  _toggleLike,
                ),
                _action(
                  Icons.download_rounded,
                  Colors.white,
                  '下载',
                  _downloadCurrent,
                ),
                _action(
                  Icons.share_rounded,
                  Colors.white,
                  '分享',
                  () => Share.share(
                    '${widget.item.name} ${widget.api.baseUrl}/v1/drama/detail?vod_id=${widget.item.id}',
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 16,
            right: 86,
            bottom: 60,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                InkWell(
                  onTap: () => setState(() => _danmaku = !_danmaku),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      _danmaku
                          ? Icons.subtitles_rounded
                          : Icons.subtitles_off_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: _openDetail,
              child: Container(
                color: const Color(0xCC1A1A1A),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            color: Colors.white24,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.play_arrow_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '观看完整短剧·全${widget.detail?.playSources.isNotEmpty == true ? widget.detail!.playSources.first.episodes.length : '...'}集',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.chevron_right_rounded,
                          color: Colors.white70,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_controller != null && _controller!.value.isInitialized)
                      VideoProgressIndicator(
                        _controller!,
                        allowScrubbing: true,
                        padding: EdgeInsets.zero,
                        colors: const VideoProgressColors(
                          playedColor: Colors.white,
                          bufferedColor: Colors.white38,
                          backgroundColor: Colors.white24,
                        ),
                      )
                    else
                      Container(height: 2, color: Colors.white24),
                  ],
                ),
              ),
            ),
          ),
          if (_showHeartAnim)
            const Center(
              child: Icon(Icons.favorite, color: Colors.redAccent, size: 94),
            ),
          if (_userPaused && !_videoLoading && _videoError == null)
            const Center(
              child: Icon(
                Icons.play_circle_outline_rounded,
                color: Colors.white70,
                size: 68,
              ),
            ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 110,
            left: 0,
            right: 0,
            child: Center(child: DramaSpeedIndicator(speed: _speed)),
          ),
          if (_videoLoading) const Center(child: AppLoadingGif(size: 56)),
          if (_videoError != null)
            const Positioned.fill(
              child: Center(
                child: Text('播放失败', style: TextStyle(color: Colors.white70)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _action(
    IconData icon,
    Color color,
    String label,
    VoidCallback onTap,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: InkWell(
      onTap: onTap,
      child: Column(
        children: [
          Icon(icon, color: color, size: 32),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
        ],
      ),
    ),
  );
}
