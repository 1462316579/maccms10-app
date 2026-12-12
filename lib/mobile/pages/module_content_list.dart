import 'package:cached_network_image/cached_network_image.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api/mobile_api.dart';
import '../core/models/json_utils.dart';
import '../core/models/paged.dart';
import '../theme/glass_theme.dart';
import '../widgets/app_image_fallback.dart';
import '../widgets/filter_edge_fade.dart';
import '../widgets/liquid_glass.dart';
import '../widgets/state_views.dart';
import '../core/navigation.dart';
import 'module_search_page.dart';

/// Shared search, category and paginated list used by novel, comic and drama.
class ModuleContentList extends StatefulWidget {
  const ModuleContentList({
    super.key,
    required this.title,
    required this.mid,
    required this.asTab,
    required this.onItemTap,
    this.grid = true,
    this.showFeatured = true,
  });

  final String title;
  final int mid;
  final bool asTab;
  final bool grid;
  final bool showFeatured;
  final ValueChanged<Map<String, dynamic>> onItemTap;

  @override
  State<ModuleContentList> createState() => _ModuleContentListState();
}

class _ModuleListCache {
  const _ModuleListCache({
    required this.items,
    required this.page,
    required this.total,
    required this.hasMore,
  });
  final List<Map<String, dynamic>> items;
  final int page;
  final int total;
  final bool hasMore;
}

class _ModuleContentListState extends State<ModuleContentList>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  final _api = MobileApi.instance;
  final _scrollController = ScrollController();
  final ScrollController _categoryScrollController = ScrollController();
  List<dynamic> _categories = const [];
  List<Map<String, dynamic>> _items = const [];
  int _category = 0;
  int _page = 1;
  int _total = 0;
  int _generation = 0;
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String _keyword = '';
  String? _error;
  final Map<String, _ModuleListCache> _listCache = {};

  Map<String, List<String>> _extendOptions = {};
  String _selectedArea = '全部';
  String _selectedLang = '全部';
  String _selectedYear = '全部';
  String _selectedClass = '全部';
  String _selectedSort = 'new';
  bool _sortExplicitlySelected = false;

  bool get _showExtendAreaLangYear => widget.mid != 12 && widget.mid != 2;

  bool get _hasExtendFilter =>
      (_showExtendAreaLangYear && _selectedArea != '全部') ||
      (_showExtendAreaLangYear && _selectedLang != '全部') ||
      (_showExtendAreaLangYear && _selectedYear != '全部') ||
      _selectedClass != '全部' ||
      _selectedSort != 'new';

  bool get _recommendationOnly => _category == 0 && _keyword.isEmpty;

  void _resetExtends() {
    _selectedArea = '全部';
    _selectedLang = '全部';
    _selectedYear = '全部';
    _selectedClass = '全部';
    _selectedSort = 'new';
    _sortExplicitlySelected = false;
  }

  Future<void> _fetchExtends() async {
    if (_category <= 0) {
      if (mounted) setState(() => _extendOptions = {});
      return;
    }
    try {
      final res = await _api.fetchVodExtends(
        typeId: _category,
        mid: widget.mid,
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

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _loadCategories();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loading || _loadingMore || !_hasMore)
      return;
    final pos = _scrollController.position;
    if (pos.maxScrollExtent <= 0 || pos.pixels >= pos.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    _page += 1;
    await _load();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _categoryScrollController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    // 内容优先加载，分类/筛选并行预加载
    _load();
    try {
      final categories = await _api.fetchTypes(mid: widget.mid);
      if (!mounted) return;
      setState(() {
        _categories = categories;
      });
      // 预加载当前分类筛选项（不阻塞内容）
      if (_category > 0) unawaited(_fetchExtends());
    } catch (_) {
      // Keep the curated category available when category loading fails.
    }
  }

  String get _listCacheKey {
    final cls = _selectedClass == '全部' ? '' : _selectedClass;
    final area = _selectedArea == '全部' ? '' : _selectedArea;
    final lang = _selectedLang == '全部' ? '' : _selectedLang;
    final year = _selectedYear == '全部' ? '' : _selectedYear;
    return '${widget.mid}|$_category|${_keyword.trim()}|$area|$lang|$year|$cls|$_selectedSort|$_sortExplicitlySelected';
  }

  Future<void> _load({bool refresh = false}) async {
    if (!mounted) return;
    if (refresh) {
      _page = 1;
      _hasMore = true;
      _items = const [];
    }
    if (_loadingMore && !refresh) return;
    final generation = ++_generation;
    final requestedPage = _page;
    setState(() {
      _error = null;
      if (_page == 1) {
        _loading = true;
      } else {
        _loadingMore = true;
      }
    });
    try {
      late final Paged<Map<String, dynamic>> result;
      if (_category > 0 && _hasExtendFilter) {
        result = await _api.fetchVodExtendList(
          typeId: _category,
          mid: widget.mid,
          page: requestedPage,
          limit: 20,
          area: (_showExtendAreaLangYear && _selectedArea != '全部')
              ? _selectedArea
              : '',
          lang: (_showExtendAreaLangYear && _selectedLang != '全部')
              ? _selectedLang
              : '',
          year: (_showExtendAreaLangYear && _selectedYear != '全部')
              ? _selectedYear
              : '',
          className: _selectedClass == '全部' ? '' : _selectedClass,
          sort: _selectedSort,
        );
      } else {
        result = switch (widget.mid) {
          2 => await _api.fetchNovelList(
            typeId: _category,
            keyword: _keyword,
            // 小说不显示轮播；推荐页只做随机推荐
            order: _recommendationOnly ? 'rand' : '',
            page: requestedPage,
            limit: 20,
          ),
          12 => await _api.fetchComicList(
            typeId: _category,
            keyword: _keyword,
            // 漫画不显示轮播；推荐页随机推荐，显式排序优先。
            order: _selectedSort == 'hot'
                ? 'hits'
                : (_recommendationOnly &&
                          _selectedSort == 'new' &&
                          !_sortExplicitlySelected
                      ? 'rand'
                      : ''),
            page: requestedPage,
            limit: 20,
          ),
          _ => await _api.fetchDramaList(
            typeId: _category,
            keyword: _keyword,
            page: requestedPage,
            limit: 20,
          ),
        };
      }
      if (!mounted || generation != _generation) return;
      setState(() {
        _items = requestedPage == 1
            ? result.items
            : [..._items, ...result.items];
        _total = result.total;
        _page = requestedPage;
        _hasMore = _items.length < _total;
        _loading = false;
        _loadingMore = false;
        _listCache[_listCacheKey] = _ModuleListCache(
          items: _items,
          page: _page,
          total: _total,
          hasMore: _hasMore,
        );
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onScroll();
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error.toString();
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _selectCategory(int id) async {
    if (_category == id && _keyword.isEmpty) return;
    setState(() {
      _category = id;
      _keyword = '';
      _resetExtends();
    });
    final key = _listCacheKey;
    final cached = _listCache[key];
    if (cached != null && cached.items.isNotEmpty) {
      setState(() {
        _items = cached.items;
        _page = cached.page;
        _total = cached.total;
        _hasMore = cached.hasMore;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
      unawaited(_fetchExtends());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _onScroll();
      });
      return;
    }
    setState(() {
      _items = const [];
      _page = 1;
      _hasMore = true;
      _total = 0;
    });
    // 内容优先加载，筛选项并行预加载
    unawaited(_fetchExtends());
    _load(refresh: true);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: AuroraBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    if (!widget.asTab) ...[
                      GlassIconButton(
                        icon: Icons.arrow_back_ios_new_rounded,
                        size: 40,
                        iconSize: 18,
                        onTap: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: GestureDetector(
                        onTap: () => openGlassPage(
                          context,
                          ModuleSearchPage(
                            title: widget.title,
                            mid: widget.mid,
                          ),
                        ),
                        child: Container(
                          height: 40,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : const Color(0xFFF2F3F5),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.search_rounded,
                                size: 20,
                                color: theme.colorScheme.onSurface.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '搜索${widget.title}',
                                style: TextStyle(
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.45,
                                  ),
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              FilterEdgeFade(
                child: ListView(
                  controller: _categoryScrollController,
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    if (widget.showFeatured)
                      _categoryChip(0, '精选')
                    else
                      _categoryChip(0, '推荐'),
                    for (final category in _categories)
                      _categoryChip(category.id, category.name),
                  ],
                ),
              ),
              _buildExtendSelector(),
              Expanded(child: _body()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExtendSelector() {
    final hasOptions = _extendOptions.values.any((v) => v.isNotEmpty);
    final isComic = widget.mid == 12;
    if (!hasOptions && !isComic) return const SizedBox.shrink();

    const comicSorts = <String, String>{'new': '最新', 'hot': '最热'};

    bool chipActive(String selected, String value) =>
        selected == value && value != '全部';

    Widget chip(String text, bool selected, VoidCallback onTap) {
      return GlassPill(
        label: text,
        selected: selected,
        compact: true,
        onTap: onTap,
      );
    }

    List<MapEntry<String, String>> all(List<String> options) => [
      const MapEntry('全部', '全部'),
      for (final opt in options.where((e) => e != '全部')) MapEntry(opt, opt),
    ];

    Widget sheetGroup(
      StateSetter setSheetState,
      String title,
      List<MapEntry<String, String>> options,
      String selected,
      ValueChanged<String> onChanged,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Text(
              title,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                chip(
                  option.value,
                  chipActive(selected, option.key),
                  () => onChanged(option.key),
                ),
            ],
          ),
        ],
      );
    }

    Future<void> openFilterSheet() async {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) => StatefulBuilder(
          builder: (context, setSheetState) {
            void apply(VoidCallback mutate) {
              setSheetState(mutate);
              setState(() {});
              _load(refresh: true);
            }

            return SafeArea(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(context).size.height * 0.66,
                ),
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          '全部筛选',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            apply(() {
                              _selectedArea = '全部';
                              _selectedLang = '全部';
                              _selectedYear = '全部';
                              _selectedClass = '全部';
                              _selectedSort = 'new';
                              _sortExplicitlySelected = false;
                            });
                          },
                          child: const Text('重置'),
                        ),
                      ],
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          if (isComic)
                            sheetGroup(
                              setSheetState,
                              '排序',
                              [
                                for (final e in comicSorts.entries)
                                  MapEntry(e.key, e.value),
                              ],
                              _selectedSort,
                              (v) => apply(() {
                                _selectedSort = v;
                                _sortExplicitlySelected = true;
                              }),
                            ),
                          if ((_extendOptions['class'] ?? []).isNotEmpty)
                            sheetGroup(
                              setSheetState,
                              widget.mid == 12 ? '类型' : '分类',
                              all(_extendOptions['class']!),
                              _selectedClass,
                              (v) => apply(() => _selectedClass = v),
                            ),
                          if (_showExtendAreaLangYear &&
                              (_extendOptions['area'] ?? []).isNotEmpty)
                            sheetGroup(
                              setSheetState,
                              '地区',
                              all(_extendOptions['area']!),
                              _selectedArea,
                              (v) => apply(() => _selectedArea = v),
                            ),
                          if (_showExtendAreaLangYear &&
                              (_extendOptions['lang'] ?? []).isNotEmpty)
                            sheetGroup(
                              setSheetState,
                              '语言',
                              all(_extendOptions['lang']!),
                              _selectedLang,
                              (v) => apply(() => _selectedLang = v),
                            ),
                          if (_showExtendAreaLangYear &&
                              (_extendOptions['year'] ?? []).isNotEmpty)
                            sheetGroup(
                              setSheetState,
                              '年份',
                              all(_extendOptions['year']!),
                              _selectedYear,
                              (v) => apply(() => _selectedYear = v),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('确定'),
                        onPressed: () => Navigator.of(sheetContext).pop(),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    final activeCount =
        (_selectedClass != '全部' ? 1 : 0) +
        ((_selectedSort != 'new' || _sortExplicitlySelected) && isComic
            ? 1
            : 0) +
        (_showExtendAreaLangYear && _selectedArea != '全部' ? 1 : 0) +
        (_showExtendAreaLangYear && _selectedLang != '全部' ? 1 : 0) +
        (_showExtendAreaLangYear && _selectedYear != '全部' ? 1 : 0);

    Widget quickChip(String text, bool selected, VoidCallback onTap) {
      final cs = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: selected
                  ? cs.primary
                  : (Theme.of(context).brightness == Brightness.dark
                        ? Colors.white.withValues(alpha: 0.12)
                        : const Color(0xFFF5F5F5)),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              text,
              style: TextStyle(
                color: selected
                    ? Colors.white
                    : Theme.of(context).colorScheme.onSurface,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        ),
      );
    }

    final classOptions = _extendOptions['class'] ?? const <String>[];
    final showClassChips = classOptions.isNotEmpty;
    final sortOptions = <MapEntry<String, String>>[
      if (isComic) ...comicSorts.entries,
    ];

    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                quickChip(
                  '全部',
                  _selectedClass == '全部' &&
                      _selectedSort == 'new' &&
                      !(_sortExplicitlySelected && isComic) &&
                      _selectedArea == '全部' &&
                      _selectedLang == '全部' &&
                      _selectedYear == '全部',
                  () {
                    setState(() {
                      _selectedArea = '全部';
                      _selectedLang = '全部';
                      _selectedYear = '全部';
                      _selectedClass = '全部';
                      _selectedSort = 'new';
                      _sortExplicitlySelected = false;
                    });
                    _load(refresh: true);
                  },
                ),
                for (final e in sortOptions)
                  quickChip(
                    e.value,
                    _selectedSort == e.key &&
                        (_sortExplicitlySelected || e.key == 'new'
                            ? _selectedSort == e.key
                            : false),
                    () {
                      setState(() {
                        _selectedSort = e.key;
                        _sortExplicitlySelected = true;
                      });
                      _load(refresh: true);
                    },
                  ),
                if (showClassChips)
                  for (final c in classOptions.take(12))
                    quickChip(c, _selectedClass == c, () {
                      setState(
                        () => _selectedClass = _selectedClass == c ? '全部' : c,
                      );
                      _load(refresh: true);
                    }),
              ],
            ),
          ),
          GestureDetector(
            onTap: openFilterSheet,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: activeCount > 0
                        ? Theme.of(context).colorScheme.primary
                        : Colors.grey,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '筛选',
                    style: TextStyle(
                      fontSize: 12,
                      color: activeCount > 0
                          ? Theme.of(context).colorScheme.primary
                          : Colors.grey,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _categoryChip(int id, String name) {
    final selected = _category == id;
    final theme = Theme.of(context);
    final fg = theme.colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(right: 18),
      child: GestureDetector(
        onTap: () => _selectCategory(id),
        behavior: HitTestBehavior.opaque,
        child: Center(
          child: Text(
            name,
            style: TextStyle(
              fontSize: 16,
              fontWeight: selected ? FontWeight.bold : FontWeight.normal,
              color: selected ? fg : fg.withValues(alpha: 0.65),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading && _items.isEmpty) return const GlassLoading();
    if (_error != null && _items.isEmpty) {
      return GlassErrorView(
        message: _error!,
        onRetry: () => _load(refresh: true),
      );
    }
    if (_items.isEmpty) return GlassEmpty(message: '暂无${widget.title}数据');
    return RefreshIndicator(
      onRefresh: () => _load(refresh: true),
      child: CustomScrollView(
        controller: _scrollController,
        cacheExtent: 900,
        slivers: [
          if (_items.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 40),
                child: GlassEmpty(message: '暂无${widget.title}数据'),
              ),
            )
          else if (widget.grid)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              sliver: SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.56,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _card(_items[index], grid: true),
                  childCount: _items.length,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) => _card(_items[index], grid: false),
                  childCount: _items.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> item, {required bool grid}) {
    final name = asString(
      item['vod_name'] ??
          item['drama_name'] ??
          item['art_name'] ??
          item['manga_name'] ??
          item['name'] ??
          item['title'],
    );
    final image = _api.imageUrl(
      asString(
        item['vod_pic'] ??
            item['drama_pic'] ??
            item['art_pic'] ??
            item['manga_pic'] ??
            item['pic'] ??
            item['cover'],
      ),
    );
    final subtitle = asString(
      item['vod_remarks'] ??
          item['drama_remarks'] ??
          item['art_author'] ??
          item['manga_remarks'] ??
          item['remarks'] ??
          item['author'] ??
          item['art_blurb'],
    );
    return Padding(
      padding: EdgeInsets.only(bottom: grid ? 0 : 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => widget.onItemTap(item),
        child: grid
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(aspectRatio: 3 / 4, child: _cover(image)),
                  const SizedBox(height: 5),
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  if (subtitle.isNotEmpty)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface
                            .withValues(alpha: 0.6),
                        fontSize: 10,
                      ),
                    ),
                ],
              )
            : LiquidGlass(
                radius: GlassPalette.radiusMd,
                padding: const EdgeInsets.all(10),
                child: Row(
                  children: [
                    SizedBox(width: 64, height: 86, child: _cover(image)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (subtitle.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                subtitle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.onSurface
                                      .withValues(alpha: 0.65),
                                  fontSize: 11,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Widget _cover(String image) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: image.isEmpty
          ? const AppImageFallback(icon: Icons.auto_stories_rounded)
          : CachedNetworkImage(
              imageUrl: image,
              width: double.infinity,
              height: double.infinity,
              fit: BoxFit.cover,
              memCacheWidth: 600,
              memCacheHeight: 900,
              placeholder: (_, _) => const AppImageFallback(loading: true),
              errorWidget: (_, _, _) => const AppImageFallback(),
            ),
    );
  }
}
