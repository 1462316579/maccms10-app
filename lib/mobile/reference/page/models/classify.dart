import 'package:idsfun/mobile/core/app_log.dart';
import 'package:flutter/material.dart';
import 'package:idsfun/mobile/reference/utils/navigation_guard.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:idsfun/mobile/reference/services/api/ssl_management.dart';
import 'package:idsfun/mobile/reference/page/vedios.dart'; // 导入视频详情页面
import 'package:idsfun/mobile/reference/models/user_model.dart';
import 'package:idsfun/mobile/core/api/mobile_api.dart';
import 'package:idsfun/mobile/reference/utils/responsive.dart';
import 'package:idsfun/mobile/reference/utils/platform_support.dart';
import 'package:idsfun/mobile/reference/widgets/fade_in.dart';
import 'package:idsfun/mobile/reference/widgets/scroll_away_header.dart';
import 'package:idsfun/mobile/widgets/app_image_fallback.dart';
import 'package:idsfun/mobile/widgets/liquid_glass.dart';

// 支持扩展分1
class ClassifyModule extends StatefulWidget {
  final String title;
  final int typeId;
  final Function(int) onItemTap;
  final Function() onMoreTap;
  final bool showTitle;
  final bool showAllItems;

  const ClassifyModule({
    super.key,
    required this.title,
    required this.typeId,
    required this.onItemTap,
    required this.onMoreTap,
    this.showTitle = true,
    this.showAllItems = false,
  });

  @override
  State<ClassifyModule> createState() => _ClassifyModuleState();
}

class _ClassifyModuleState extends State<ClassifyModule> {
  final OvoApiManager _apiManager = OvoApiManager();
  List<dynamic> _videos = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _fetchVideos();
  }

  Future<void> _fetchVideos() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      dynamic result;
      if (widget.typeId == -1) {
        final hot = await _apiManager.getHotVedios();
        result = {'list': hot};
      } else {
        result = await _apiManager.getVideosByType(
          typeId: widget.typeId,
          page: 1,
          limit: widget.showAllItems ? 30 : 6, // 如果显示所有项目，则获取更多数据
        );
      }

      if (mounted) {
        setState(() {
          if (result.containsKey('list') && result['list'] is List) {
            _videos = result['list'];
          } else {
            _videos = [];
          }
          _isLoading = false;
        });
      }
    } catch (e) {
      appLog('获取分类视频失败: $e');
      if (mounted) {
        setState(() {
          _errorMessage = '获取分类视频失败: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _refresh() async {
    await _fetchVideos();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 标题栏 - 如果不显示标题则跳过
        if (widget.showTitle)
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 10.0,
              vertical: 8.0,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ShaderMask(
                      shaderCallback: (bounds) => const LinearGradient(
                        colors: [
                          Color(0xFF00B0F0),
                          Color(0xFF4F8CFF),
                          Color(0xFF7A5CFF),
                        ],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ).createShader(bounds),
                      child: Text(
                        widget.title,
                        style: const TextStyle(
                          fontFamily: 'AlibabaPuHuiTi',
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (widget.title.isNotEmpty) // 确保标题不为空
                      Positioned(
                        left: 0,
                        bottom: -2, // 调整下划线与文字的间距
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            // 计算第一个字的宽度
                            final TextPainter textPainter = TextPainter(
                              text: TextSpan(
                                text: widget.title.substring(0, 1), // 获取第一个字
                                style: const TextStyle(
                                  fontFamily: 'AlibabaPuHuiTi',
                                  fontWeight: FontWeight.w700,
                                  fontSize: 16,
                                ),
                              ),
                              textDirection: TextDirection.ltr,
                            )..layout();
                            final double firstCharWidth = textPainter.width;

                            return Container(
                              width: firstCharWidth + 4,
                              height: 2, // 下划线高度1
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    Colors.blue.withValues(alpha: 0.6),
                                    Colors.blue.withValues(alpha: 0.0),
                                  ],
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
                GestureDetector(
                  onTap: widget.onMoreTap,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(1.0),
                        decoration: BoxDecoration(
                          color: Color(0xFF00B0F0), // 使用应用主色调
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.chevron_right, // 您可以替换成其他图标
                          size: 20, // 将图标大小调整为14
                          color: Colors.white, // 图标颜色可以根据背景调整
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

        // 内容区域
        _buildContent(),
      ],
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return const SizedBox(
        height: 180,
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2.0,
            color: Color(0xFF00B0F0), // 使用应用主色调
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return SizedBox(
        height: 180,
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _refresh,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00B0F0), // 使用应用主色调
                ),
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }

    if (_videos.isEmpty) {
      return const SizedBox(height: 180, child: Center(child: Text('暂无数据')));
    }

    // 计算要显示的行数
    final int itemsPerRow = Responsive.gridCount(context);
    final int rowCount = widget.showAllItems
        ? (_videos.length / itemsPerRow).ceil()
        : (_videos.length / itemsPerRow).ceil() > 2
        ? 2
        : (_videos.length / itemsPerRow).ceil();
    final int itemsToShow = widget.showAllItems
        ? _videos.length
        : rowCount * itemsPerRow > _videos.length
        ? _videos.length
        : rowCount * itemsPerRow;

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(), // 禁止滚动，避免与外层滚动冲突
      padding: const EdgeInsets.symmetric(horizontal: 10.0),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: Responsive.gridCount(context),
        childAspectRatio: 0.62,
        crossAxisSpacing: 8.0,
        mainAxisSpacing: 12.0,
      ),
      itemCount: itemsToShow,
      itemBuilder: (context, index) {
        final video = _videos[index];
        final String imageUrl = _apiManager.resolveServerUrl(
          Uri.decodeFull(video['vod_pic'].toString().replaceAll(r'\/', '/')),
        );

        return FadeInItem(
          index: index,
          child: GestureDetector(
            onTap: () {
              final int vodId = video['vod_id'] is int
                  ? video['vod_id']
                  : int.tryParse(video['vod_id'].toString()) ?? 0;
              widget.onItemTap(vodId);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 视频封面
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8.0),
                    child: Stack(
                      children: [
                        // 使用CachedNetworkImage提升性能
                        CachedNetworkImage(
                          imageUrl: imageUrl,
                          memCacheWidth: 600,
                          memCacheHeight: 900,
                          fit: BoxFit.cover,
                          width: double.infinity,
                          height: double.infinity,
                          placeholder: (context, url) =>
                              const AppImageFallback(loading: true),
                          errorWidget: (context, url, error) =>
                              const AppImageFallback(),
                        ),

                        // 更新至XX集（右上角）- 与截图一致
                        if (video['vod_remarks'] != null &&
                            video['vod_remarks'].toString().isNotEmpty)
                          Positioned(
                            bottom: 0,
                            left: 0,
                            child: Container(
                              padding: EdgeInsets.only(left: 2),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.transparent,
                                    Colors.grey.withValues(alpha: 0.8),
                                  ],
                                ),
                              ),
                              child: Text(
                                '${video['vod_remarks']}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                // 视频标题
                Padding(
                  padding: const EdgeInsets.only(top: 6.0),
                  child: Text(
                    video['vod_name'] ?? '未知标题',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.0,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),

                // 视频副标题（演员或标签）
                if (video['vod_actor'] != null &&
                    video['vod_actor'].toString().isNotEmpty)
                  Text(
                    video['vod_actor'].toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.0, color: Colors.grey[600]),
                  )
                else if (video['vod_tag'] != null &&
                    video['vod_tag'].toString().isNotEmpty)
                  Text(
                    video['vod_tag'].toString(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.0, color: Colors.grey[600]),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// 分类更多页面
class ClassifyMorePage extends StatefulWidget {
  final int typeId;
  final String title;

  const ClassifyMorePage({
    super.key,
    required this.typeId,
    required this.title,
  });

  @override
  State<ClassifyMorePage> createState() => _ClassifyMorePageState();
}

class _ClassifyMorePageState extends State<ClassifyMorePage> {
  final OvoApiManager _apiManager = OvoApiManager();
  List<dynamic> _videos = [];
  bool _isLoading = true;
  String? _errorMessage;
  bool _hasMore = true;
  int _currentPage = 1;
  final int _pageSize = 20;
  final ScrollController _scrollController = ScrollController();
  bool _isLoadingMore = false;
  // 扩展分类相关
  Map<String, List<String>> _extendOptions = {};
  String _selectedArea = '全部';
  String _selectedLang = '全部';
  String _selectedYear = '全部';
  String _selectedClass = '全部';
  String _selectedSort = 'new';

  @override
  void initState() {
    super.initState();
    _fetchExtends();
    _fetchVideos();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchExtends() async {
    try {
      Map<String, dynamic>? res;
      // 先请求服务端，避免旧缓存缺少 class；失败时再回退缓存。
      try {
        final apiRes = await MobileApi.instance.fetchVodExtends(
          typeId: widget.typeId,
        );
        if (apiRes.isNotEmpty) {
          res = apiRes;
          await UserStore.saveExtends(widget.typeId, res);
        }
      } catch (e) {
        appLog('请求扩展筛选失败，回退缓存: $e');
      }
      res ??= await UserStore.getExtends(widget.typeId);
      if (res != null) {
        res = Map<String, dynamic>.from(res);
        // 处理area排序：中国优先，其次其他，全部始终第一
        List<String> areaList =
            (res['area'] as List?)?.map((e) => e.toString()).toList() ?? [];
        areaList.removeWhere((e) => e == '全部');
        if (areaList.contains('中国')) {
          areaList.remove('中国');
          areaList = ['全部', '中国', ...areaList];
        } else {
          areaList = ['全部', ...areaList];
        }
        // 年份从大到小排序
        List<String> yearList =
            (res['year'] as List?)?.map((e) => e.toString()).toList() ?? [];
        yearList.sort((a, b) {
          int? ay = int.tryParse(a);
          int? by = int.tryParse(b);
          if (ay != null && by != null) return by.compareTo(ay);
          return b.compareTo(a);
        });
        // 语言、扩展分类保持后台配置顺序
        List<String> langList =
            (res['lang'] as List?)?.map((e) => e.toString()).toList() ?? [];
        List<String> classList =
            (res['class'] as List?)?.map((e) => e.toString()).toList() ?? [];
        classList.removeWhere((e) => e == '全部');
        if (mounted) {
          setState(() {
            _extendOptions = {
              'area': areaList,
              'lang': langList,
              'year': yearList,
              'class': classList,
            };
          });
        }
      }
    } catch (e) {
      appLog('获取扩展分类失败: $e');
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients ||
        _isLoading ||
        _isLoadingMore ||
        !_hasMore)
      return;
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0 ||
        position.pixels >= position.maxScrollExtent * 0.8) {
      _loadMoreVideos();
    }
  }

  Future<void> _fetchVideos() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        _videos = const [];
        _currentPage = 1;
        _hasMore = false;
        _isLoadingMore = false;
      });
    }

    try {
      Map<String, String> params = {
        'type_id': widget.typeId.toString(),
        'page': '1',
        'limit': _pageSize.toString(),
      };
      if (_selectedArea != '全部') params['area'] = _selectedArea;
      if (_selectedLang != '全部') params['lang'] = _selectedLang;
      if (_selectedYear != '全部') params['year'] = _selectedYear;
      if (_selectedClass != '全部') params['class'] = _selectedClass;
      params['sort'] = _selectedSort;

      final bool useExtendApi =
          _selectedArea != '全部' ||
          _selectedLang != '全部' ||
          _selectedYear != '全部' ||
          _selectedClass != '全部' ||
          _selectedSort != 'new';
      final result = useExtendApi
          ? await _apiManager.get(
              '/v1/vod_extend_list',
              queryParameters: params,
            )
          : await _apiManager.getVideosByType(
              typeId: widget.typeId,
              page: 1,
              limit: _pageSize,
            );

      if (mounted) {
        setState(() {
          if (result is Map &&
              result.containsKey('list') &&
              result['list'] is List) {
            _videos = result['list'];
          } else {
            _videos = [];
          }
          _currentPage = 1;
          _hasMore = (result is Map && result['total'] != null)
              ? result['total'] > _videos.length
              : false;
          _isLoading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onScroll();
        });
      }
    } catch (e) {
      appLog('获取分类视频失败: $e');
      if (mounted) {
        setState(() {
          _errorMessage = '获取分类视频失败: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadMoreVideos() async {
    if (_isLoadingMore || !_hasMore) return;

    if (mounted) {
      setState(() {
        _isLoadingMore = true;
      });
    }

    try {
      Map<String, String> params = {
        'type_id': widget.typeId.toString(),
        'page': (_currentPage + 1).toString(),
        'limit': _pageSize.toString(),
      };
      if (_selectedArea != '全部') params['area'] = _selectedArea;
      if (_selectedLang != '全部') params['lang'] = _selectedLang;
      if (_selectedYear != '全部') params['year'] = _selectedYear;
      if (_selectedClass != '全部') params['class'] = _selectedClass;
      params['sort'] = _selectedSort;
      final bool useExtendApi =
          _selectedArea != '全部' ||
          _selectedLang != '全部' ||
          _selectedYear != '全部' ||
          _selectedClass != '全部' ||
          _selectedSort != 'new';
      final result = useExtendApi
          ? await _apiManager.get(
              '/v1/vod_extend_list',
              queryParameters: params,
            )
          : await _apiManager.getVideosByType(
              typeId: widget.typeId,
              page: _currentPage + 1,
              limit: _pageSize,
            );

      if (mounted) {
        setState(() {
          final newItems = (result is Map && result['list'] is List)
              ? (result['list'] as List)
              : const [];
          if (newItems.isNotEmpty) {
            _videos.addAll(newItems);
            _currentPage++;
          }
          final total = (result is Map && result['total'] != null)
              ? (result['total'] as num).toInt()
              : _videos.length;
          _hasMore = newItems.isNotEmpty && _videos.length < total;
          _isLoadingMore = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onScroll();
        });
      }
    } catch (e) {
      appLog('加载更多分类视频失败: $e');
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _refresh() async {
    await _fetchExtends();
    await _fetchVideos();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // 手机端返回/标题始终在最上方，筛选栏其次且不再被滚动收起。
            () {
              final header = Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // 自定义顶部导航区域
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        // 返回按钮
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 8),
                        // 标题
                        Expanded(
                          child: Text(
                            widget.title,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // 扩展分类选择器
                  _buildExtendSelector(),
                ],
              );
              return isMobilePlatform
                  ? header
                  : ScrollAwayHeader(child: header);
            }(),

            // 内容区域
            Expanded(child: _buildContent()),
          ],
        ),
      ),
    );
  }

  Widget _buildExtendSelector() {
    const sorts = <String, String>{
      'new': '最新',
      'hot': '最热',
      'score': '高分',
      'comments': '评论最多',
    };

    bool chipActive(String selected, String value, {bool allowAll = false}) {
      if (selected != value) return false;
      return allowAll || value != '全部';
    }

    Widget filterGroup(
      StateSetter setSheetState,
      String title,
      List<MapEntry<String, String>> options,
      String selected,
      ValueChanged<String> onSelect,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface
                    .withValues(alpha: 0.72),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                GlassPill(
                  label: option.value,
                  selected: chipActive(selected, option.key),
                  compact: true,
                  onTap: () => onSelect(option.key),
                ),
            ],
          ),
        ],
      );
    }

    List<MapEntry<String, String>> allOptions(List<String> options) => [
      const MapEntry('全部', '全部'),
      for (final option in options.where((e) => e != '全部'))
        MapEntry(option, option),
    ];

    Future<void> openFilterSheet() async {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (sheetContext) {
          return StatefulBuilder(
            builder: (context, setSheetState) {
              void apply(VoidCallback mutate) {
                setSheetState(mutate);
                setState(() {});
                _fetchVideos();
              }

              return SafeArea(
                child: Container(
                  height: MediaQuery.of(context).size.height * 0.66,
                  margin: const EdgeInsets.only(top: 48),
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            '全部筛选',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          TextButton(
                            onPressed: () {
                              apply(() {
                                _selectedArea = '全部';
                                _selectedClass = '全部';
                                _selectedLang = '全部';
                                _selectedYear = '全部';
                                _selectedSort = 'new';
                              });
                            },
                            child: const Text('重置'),
                          ),
                        ],
                      ),
                      Expanded(
                        child: ListView(
                          children: [
                            filterGroup(
                              setSheetState,
                              '排序',
                              [
                                for (final entry in sorts.entries)
                                  MapEntry(entry.key, entry.value),
                              ],
                              _selectedSort,
                              (value) {
                                apply(() => _selectedSort = value);
                              },
                            ),
                            if ((_extendOptions['class'] ?? []).isNotEmpty)
                              filterGroup(
                                setSheetState,
                                '类型',
                                allOptions(_extendOptions['class']!),
                                _selectedClass,
                                (value) => apply(() => _selectedClass = value),
                              ),
                            if ((_extendOptions['area'] ?? []).isNotEmpty)
                              filterGroup(
                                setSheetState,
                                '地区',
                                allOptions(_extendOptions['area']!),
                                _selectedArea,
                                (value) => apply(() => _selectedArea = value),
                              ),
                            if ((_extendOptions['year'] ?? []).isNotEmpty)
                              filterGroup(
                                setSheetState,
                                '年份',
                                allOptions(_extendOptions['year']!),
                                _selectedYear,
                                (value) => apply(() => _selectedYear = value),
                              ),
                            if ((_extendOptions['lang'] ?? []).isNotEmpty)
                              filterGroup(
                                setSheetState,
                                '语言',
                                allOptions(_extendOptions['lang']!),
                                _selectedLang,
                                (value) => apply(() => _selectedLang = value),
                              ),
                          ],
                        ),
                      ),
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
          );
        },
      );
    }

    final activeLabels = <String>[
      if (_selectedClass != '全部') _selectedClass,
      if (_selectedArea != '全部') _selectedArea,
      if (_selectedYear != '全部') _selectedYear,
      if (_selectedLang != '全部') _selectedLang,
      if (_selectedSort != 'new') sorts[_selectedSort] ?? _selectedSort,
    ];

    final classOptions = _extendOptions['class'] ?? const <String>[];
    Widget qChip(String text, bool selected, VoidCallback onTap) {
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

    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                qChip('全部', activeLabels.isEmpty, () {
                  setState(() {
                    _selectedClass = '全部';
                    _selectedArea = '全部';
                    _selectedYear = '全部';
                    _selectedLang = '全部';
                    _selectedSort = 'new';
                  });
                  _fetchVideos();
                }),
                for (final e in sorts.entries)
                  qChip(e.value, _selectedSort == e.key, () {
                    setState(() => _selectedSort = e.key);
                    _fetchVideos();
                  }),
                for (final c in classOptions.take(10))
                  qChip(c, _selectedClass == c, () {
                    setState(
                      () => _selectedClass = _selectedClass == c ? '全部' : c,
                    );
                    _fetchVideos();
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
                    color: activeLabels.isNotEmpty
                        ? Theme.of(context).colorScheme.primary
                        : Colors.grey,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '筛选',
                    style: TextStyle(
                      fontSize: 12,
                      color: activeLabels.isNotEmpty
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

  Widget _buildContent() {
    if (_isLoading && _videos.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.0,
          color: Color(0xFF00B0F0), // 使用应用主色调
        ),
      );
    }

    if (_errorMessage != null && _videos.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _refresh,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00B0F0), // 使用应用主色调
              ),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    if (_videos.isEmpty) {
      return const Center(child: Text('暂无数据'));
    }

    return FadeInScope(
      itemExtent: 250,
      crossAxisCount: Responsive.gridCount(context),
      initialCount: 9,
      child: RefreshIndicator(
        onRefresh: _refresh,
        color: const Color(0xFF00B0F0), // 使用应用主色调
        child: GridView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: Responsive.gridCount(context),
            childAspectRatio: 0.62,
            crossAxisSpacing: 8.0,
            mainAxisSpacing: 12.0,
          ),
          itemCount: _videos.length + (_hasMore ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == _videos.length) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.all(16.0),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.0,
                    color: Color(0xFF00B0F0), // 使用应用主色调
                  ),
                ),
              );
            }

            final video = _videos[index];
            final String imageUrl = _apiManager.resolveServerUrl(
              Uri.decodeFull(
                video['vod_pic'].toString().replaceAll(r'\/', '/'),
              ),
            );

            return FadeInItem(
              index: index,
              child: GestureDetector(
                onTap: () {
                  // 处理视频点击事件，跳转到视频详情页
                  final int vodId = video['vod_id'] is int
                      ? video['vod_id']
                      : int.tryParse(video['vod_id'].toString()) ?? 0;

                  context.pushSafe(
                    MaterialPageRoute(
                      builder: (context) => VideoDetailPage(vodId: vodId),
                    ),
                  );
                },
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 视频封面
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8.0),
                        child: Stack(
                          children: [
                            // 使用CachedNetworkImage提升性能
                            CachedNetworkImage(
                              imageUrl: imageUrl,
                              memCacheWidth: 600,
                              memCacheHeight: 900,
                              fit: BoxFit.cover,
                              width: double.infinity,
                              height: double.infinity,
                              placeholder: (context, url) =>
                                  const AppImageFallback(loading: true),
                              errorWidget: (context, url, error) =>
                                  const AppImageFallback(),
                            ),

                            // 更新至XX集（左下角）- 与截图一致
                            if (video['vod_remarks'] != null &&
                                video['vod_remarks'].toString().isNotEmpty)
                              Positioned(
                                bottom: 0,
                                left: 0,
                                child: Container(
                                  padding: EdgeInsets.only(left: 2),
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Colors.grey.withValues(alpha: 0.8),
                                      ],
                                    ),
                                  ),
                                  child: Text(
                                    '${video['vod_remarks']}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // 视频标题
                    Padding(
                      padding: const EdgeInsets.only(top: 6.0),
                      child: Text(
                        video['vod_name'] ?? '未知标题',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.0,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),

                    // 视频副标题（演员或标签）
                    if (video['vod_actor'] != null &&
                        video['vod_actor'].toString().isNotEmpty)
                      Text(
                        video['vod_actor'].toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.0,
                          color: Colors.grey[600],
                        ),
                      )
                    else if (video['vod_tag'] != null &&
                        video['vod_tag'].toString().isNotEmpty)
                      Text(
                        video['vod_tag'].toString(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.0,
                          color: Colors.grey[600],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

// 可复用的扩展筛选+视频列表组件
class ClassifyWithFilterModule extends StatefulWidget {
  final int typeId;
  final String title;
  final bool active;
  const ClassifyWithFilterModule({
    super.key,
    required this.typeId,
    required this.title,
    this.active = true,
  });

  @override
  State<ClassifyWithFilterModule> createState() =>
      _ClassifyWithFilterModuleState();
}

class _ClassifyWithFilterModuleState extends State<ClassifyWithFilterModule>
    with AutomaticKeepAliveClientMixin {
  final OvoApiManager _apiManager = OvoApiManager();
  List<dynamic> _videos = [];
  bool _isLoading = true;
  String? _errorMessage;
  bool _hasMore = true;
  int _currentPage = 1;
  final int _pageSize = 20;
  final ScrollController _scrollController = ScrollController();
  bool _isLoadingMore = false;
  Map<String, List<String>> _extendOptions = {};
  String _selectedArea = '全部';
  String _selectedLang = '全部';
  String _selectedYear = '全部';
  String _selectedClass = '全部';
  String _selectedSort = 'new';
  bool _didLoad = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (widget.active) {
      _didLoad = true;
      _fetchExtends();
      _fetchVideos();
    }
  }

  @override
  void didUpdateWidget(covariant ClassifyWithFilterModule oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active && !_didLoad) {
      _didLoad = true;
      _fetchExtends();
      _fetchVideos();
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchExtends() async {
    try {
      Map<String, dynamic>? res;
      // 先请求服务端，避免旧缓存缺少 class；失败时再回退缓存。
      try {
        final apiRes = await _apiManager.get(
          '/v1/vod_extends',
          queryParameters: {'type_id': widget.typeId},
        );
        if (apiRes is Map) {
          res = Map<String, dynamic>.from(apiRes);
          await UserStore.saveExtends(widget.typeId, res);
        }
      } catch (e) {
        appLog('请求扩展筛选失败，回退缓存: $e');
      }
      res ??= await UserStore.getExtends(widget.typeId);
      if (res != null) {
        res = Map<String, dynamic>.from(res);
        // 处理area排序：中国优先，其次其他，全部始终第一
        List<String> areaList =
            (res['area'] as List?)?.map((e) => e.toString()).toList() ?? [];
        areaList.removeWhere((e) => e == '全部');
        if (areaList.contains('中国')) {
          areaList.remove('中国');
          areaList = ['全部', '中国', ...areaList];
        } else {
          areaList = ['全部', ...areaList];
        }
        // 年份从大到小排序
        List<String> yearList =
            (res['year'] as List?)?.map((e) => e.toString()).toList() ?? [];
        yearList.sort((a, b) {
          int? ay = int.tryParse(a);
          int? by = int.tryParse(b);
          if (ay != null && by != null) return by.compareTo(ay);
          return b.compareTo(a);
        });
        // 语言、扩展分类保持后台配置顺序
        List<String> langList =
            (res['lang'] as List?)?.map((e) => e.toString()).toList() ?? [];
        List<String> classList =
            (res['class'] as List?)?.map((e) => e.toString()).toList() ?? [];
        classList.removeWhere((e) => e == '全部');
        if (mounted) {
          setState(() {
            _extendOptions = {
              'area': areaList,
              'lang': langList,
              'year': yearList,
              'class': classList,
            };
          });
        }
      }
    } catch (e) {
      appLog('获取扩展分类失败: $e');
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients ||
        _isLoading ||
        _isLoadingMore ||
        !_hasMore)
      return;
    final position = _scrollController.position;
    if (position.maxScrollExtent <= 0 ||
        position.pixels >= position.maxScrollExtent * 0.8) {
      _loadMoreVideos();
    }
  }

  Future<void> _fetchVideos() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
        _videos = const [];
        _currentPage = 1;
        _hasMore = false;
        _isLoadingMore = false;
      });
    }

    try {
      Map<String, String> params = {
        'type_id': widget.typeId.toString(),
        'page': '1',
        'limit': _pageSize.toString(),
      };
      if (_selectedArea != '全部') params['area'] = _selectedArea;
      if (_selectedLang != '全部') params['lang'] = _selectedLang;
      if (_selectedYear != '全部') params['year'] = _selectedYear;
      if (_selectedClass != '全部') params['class'] = _selectedClass;
      params['sort'] = _selectedSort;

      final bool useExtendApi =
          _selectedArea != '全部' ||
          _selectedLang != '全部' ||
          _selectedYear != '全部' ||
          _selectedClass != '全部' ||
          _selectedSort != 'new';
      final result = useExtendApi
          ? await _apiManager.get(
              '/v1/vod_extend_list',
              queryParameters: params,
            )
          : await _apiManager.getVideosByType(
              typeId: widget.typeId,
              page: 1,
              limit: _pageSize,
            );

      if (mounted) {
        setState(() {
          if (result is Map &&
              result.containsKey('list') &&
              result['list'] is List) {
            _videos = result['list'];
          } else {
            _videos = [];
          }
          _currentPage = 1;
          _hasMore = (result is Map && result['total'] != null)
              ? result['total'] > _videos.length
              : false;
          _isLoading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onScroll();
        });
      }
    } catch (e) {
      appLog('获取分类视频失败: $e');
      if (mounted) {
        setState(() {
          _errorMessage = '获取分类视频失败: $e';
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _loadMoreVideos() async {
    if (_isLoadingMore || !_hasMore) return;

    if (mounted) {
      setState(() {
        _isLoadingMore = true;
      });
    }

    try {
      Map<String, String> params = {
        'type_id': widget.typeId.toString(),
        'page': (_currentPage + 1).toString(),
        'limit': _pageSize.toString(),
      };
      if (_selectedArea != '全部') params['area'] = _selectedArea;
      if (_selectedLang != '全部') params['lang'] = _selectedLang;
      if (_selectedYear != '全部') params['year'] = _selectedYear;
      if (_selectedClass != '全部') params['class'] = _selectedClass;
      params['sort'] = _selectedSort;
      final bool useExtendApi =
          _selectedArea != '全部' ||
          _selectedLang != '全部' ||
          _selectedYear != '全部' ||
          _selectedClass != '全部' ||
          _selectedSort != 'new';
      final result = useExtendApi
          ? await _apiManager.get(
              '/v1/vod_extend_list',
              queryParameters: params,
            )
          : await _apiManager.getVideosByType(
              typeId: widget.typeId,
              page: _currentPage + 1,
              limit: _pageSize,
            );

      if (mounted) {
        setState(() {
          final newItems = (result is Map && result['list'] is List)
              ? (result['list'] as List)
              : const [];
          if (newItems.isNotEmpty) {
            _videos.addAll(newItems);
            _currentPage++;
          }
          final total = (result is Map && result['total'] != null)
              ? (result['total'] as num).toInt()
              : _videos.length;
          _hasMore = newItems.isNotEmpty && _videos.length < total;
          _isLoadingMore = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onScroll();
        });
      }
    } catch (e) {
      appLog('加载更多分类视频失败: $e');
      if (mounted) {
        setState(() {
          _isLoadingMore = false;
        });
      }
    }
  }

  Future<void> _refresh() async {
    await _fetchExtends();
    await _fetchVideos();
  }

  Widget _buildExtendSelector() {
    const sorts = <String, String>{
      'new': '最新',
      'hot': '最热',
      'score': '高分',
      'comments': '评论最多',
    };

    bool chipActive(String selected, String value) =>
        selected == value && value != '全部';

    Widget filterGroup(
      StateSetter setSheetState,
      String title,
      List<MapEntry<String, String>> options,
      String selected,
      ValueChanged<String> onSelect,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: Text(
              title,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface
                    .withValues(alpha: 0.72),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final option in options)
                GlassPill(
                  label: option.value,
                  selected: chipActive(selected, option.key),
                  compact: true,
                  onTap: () => onSelect(option.key),
                ),
            ],
          ),
        ],
      );
    }

    List<MapEntry<String, String>> allOptions(List<String> options) => [
      const MapEntry('全部', '全部'),
      for (final option in options.where((e) => e != '全部'))
        MapEntry(option, option),
    ];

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
              _fetchVideos();
            }

            return SafeArea(
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(sheetContext).size.height * 0.66,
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
                        const Text(
                          '全部筛选',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            apply(() {
                              _selectedArea = '全部';
                              _selectedClass = '全部';
                              _selectedLang = '全部';
                              _selectedYear = '全部';
                              _selectedSort = 'new';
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
                          filterGroup(
                            setSheetState,
                            '排序',
                            [
                              for (final entry in sorts.entries)
                                MapEntry(entry.key, entry.value),
                            ],
                            _selectedSort,
                            (value) => apply(() => _selectedSort = value),
                          ),
                          if ((_extendOptions['class'] ?? []).isNotEmpty)
                            filterGroup(
                              setSheetState,
                              '类型',
                              allOptions(_extendOptions['class']!),
                              _selectedClass,
                              (value) => apply(() => _selectedClass = value),
                            ),
                          if ((_extendOptions['area'] ?? []).isNotEmpty)
                            filterGroup(
                              setSheetState,
                              '地区',
                              allOptions(_extendOptions['area']!),
                              _selectedArea,
                              (value) => apply(() => _selectedArea = value),
                            ),
                          if ((_extendOptions['year'] ?? []).isNotEmpty)
                            filterGroup(
                              setSheetState,
                              '年份',
                              allOptions(_extendOptions['year']!),
                              _selectedYear,
                              (value) => apply(() => _selectedYear = value),
                            ),
                          if ((_extendOptions['lang'] ?? []).isNotEmpty)
                            filterGroup(
                              setSheetState,
                              '语言',
                              allOptions(_extendOptions['lang']!),
                              _selectedLang,
                              (value) => apply(() => _selectedLang = value),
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

    final activeLabels = <String>[
      if (_selectedClass != '全部') _selectedClass,
      if (_selectedArea != '全部') _selectedArea,
      if (_selectedYear != '全部') _selectedYear,
      if (_selectedLang != '全部') _selectedLang,
      if (_selectedSort != 'new') sorts[_selectedSort] ?? _selectedSort,
    ];

    final classOptions = _extendOptions['class'] ?? const <String>[];
    Widget qChip(String text, bool selected, VoidCallback onTap) {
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

    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Expanded(
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: [
                qChip('全部', activeLabels.isEmpty, () {
                  setState(() {
                    _selectedClass = '全部';
                    _selectedArea = '全部';
                    _selectedYear = '全部';
                    _selectedLang = '全部';
                    _selectedSort = 'new';
                  });
                  _fetchVideos();
                }),
                for (final e in sorts.entries)
                  qChip(e.value, _selectedSort == e.key, () {
                    setState(() => _selectedSort = e.key);
                    _fetchVideos();
                  }),
                for (final c in classOptions.take(10))
                  qChip(c, _selectedClass == c, () {
                    setState(
                      () => _selectedClass = _selectedClass == c ? '全部' : c,
                    );
                    _fetchVideos();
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
                    color: activeLabels.isNotEmpty
                        ? Theme.of(context).colorScheme.primary
                        : Colors.grey,
                  ),
                  const SizedBox(width: 2),
                  Text(
                    '筛选',
                    style: TextStyle(
                      fontSize: 12,
                      color: activeLabels.isNotEmpty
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

  Widget _buildContent() {
    if (_isLoading && _videos.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.0,
          color: Color(0xFF00B0F0),
        ),
      );
    }

    if (_errorMessage != null && _videos.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_errorMessage!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _refresh,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00B0F0),
              ),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    if (_videos.isEmpty) {
      return FadeInScope(
        itemExtent: 250,
        crossAxisCount: Responsive.gridCount(context),
        initialCount: 9,
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: const Color(0xFF00B0F0),
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: Text('暂无数据')),
              ),
            ],
          ),
        ),
      );
    }

    return FadeInScope(
      itemExtent: 250,
      crossAxisCount: Responsive.gridCount(context),
      initialCount: 9,
      child: RefreshIndicator(
        onRefresh: _refresh,
        color: const Color(0xFF00B0F0),
        child: CustomScrollView(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 120),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: Responsive.gridCount(context),
                  childAspectRatio: 0.62,
                  crossAxisSpacing: 8.0,
                  mainAxisSpacing: 12.0,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  if (index >= _videos.length) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(16.0),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.0,
                          color: Color(0xFF00B0F0),
                        ),
                      ),
                    );
                  }

                  final video = _videos[index];
                  final String imageUrl = _apiManager.resolveServerUrl(
                    Uri.decodeFull(
                      video['vod_pic'].toString().replaceAll(r'\/', '/'),
                    ),
                  );

                  return FadeInItem(
                    index: index,
                    child: GestureDetector(
                      onTap: () {
                        final int vodId = video['vod_id'] is int
                            ? video['vod_id']
                            : int.tryParse(video['vod_id'].toString()) ?? 0;
                        context.pushSafe(
                          MaterialPageRoute(
                            builder: (context) => VideoDetailPage(vodId: vodId),
                          ),
                        );
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(8.0),
                              child: Stack(
                                children: [
                                  CachedNetworkImage(
                                    imageUrl: imageUrl,
                                    memCacheWidth: 600,
                                    memCacheHeight: 900,
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                    height: double.infinity,
                                    placeholder: (context, url) =>
                                        const AppImageFallback(loading: true),
                                    errorWidget: (context, url, error) =>
                                        const AppImageFallback(),
                                  ),
                                  if (video['vod_remarks'] != null &&
                                      video['vod_remarks']
                                          .toString()
                                          .isNotEmpty)
                                    Positioned(
                                      bottom: 0,
                                      left: 0,
                                      child: Container(
                                        padding: EdgeInsets.only(left: 2),
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            begin: Alignment.topCenter,
                                            end: Alignment.bottomCenter,
                                            colors: [
                                              Colors.transparent,
                                              Colors.grey.withValues(
                                                alpha: 0.8,
                                              ),
                                            ],
                                          ),
                                        ),
                                        child: Text(
                                          '${video['vod_remarks']}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 6.0),
                            child: Text(
                              video['vod_name'] ?? '未知标题',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14.0,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          if (video['vod_actor'] != null &&
                              video['vod_actor'].toString().isNotEmpty)
                            Text(
                              video['vod_actor'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.0,
                                color: Colors.grey[600],
                              ),
                            )
                          else if (video['vod_tag'] != null &&
                              video['vod_tag'].toString().isNotEmpty)
                            Text(
                              video['vod_tag'].toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.0,
                                color: Colors.grey[600],
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }, childCount: _videos.length + (_hasMore ? 1 : 0)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildExtendSelector(),
        Expanded(child: _buildContent()),
      ],
    );
  }
}
