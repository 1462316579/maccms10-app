import 'package:idsfun/mobile/core/app_log.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api/mobile_api.dart';
import '../core/session.dart';
import '../reference/models/user_model.dart';
import '../reference/page/models/color_models.dart';
import '../reference/page/watch_together_page.dart';
import '../reference/utils/app_icons.dart';
import '../reference/utils/custom_icons.dart';
import '../reference/utils/history_navigation.dart';
import '../reference/utils/navigation_guard.dart';
import '../reference/utils/platform_support.dart';
import '../reference/utils/watch_room_events.dart';
import '../reference/widgets/desktop_shell.dart';
import '../reference/widgets/glass_style.dart';
import 'comic_page.dart';
import 'drama_page.dart';
import 'favorites_page.dart';
import 'history_page.dart';
import 'home_page.dart';
import 'login_page.dart';
import 'novel_page.dart';
import 'profile_page.dart';
import 'profile_settings_page.dart';

class MobileShell extends StatefulWidget {
  const MobileShell({super.key, this.initialModules});

  final Map<String, bool>? initialModules;

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _NavEntry {
  final String label;
  final Widget page;
  final IconData icon;
  final IconData activeIcon;
  const _NavEntry({
    required this.label,
    required this.page,
    required this.icon,
    required this.activeIcon,
  });
}

class _MobileShellState extends State<MobileShell> with WidgetsBindingObserver {
  String _selectedTab = '剧集';
  final Set<String> _activatedTabs = {'剧集'};
  Map<String, bool> _modules = const {};
  bool _modulesLoaded = false;
  bool _showContinueWatch = true;
  Timer? _continueWatchTimer;
  bool _continueWatchSlideOut = false;
  bool _continueWatchTimerHasFired = false;
  late final Widget _novelPage;
  late final Widget _comicPage;
  late final Widget _profilePage;
  bool _isDramaFeedMode = false;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialModules;
    _modules = initial ?? const {};
    _modulesLoaded = initial != null;
    _novelPage = const NovelPage(asTab: true);
    _comicPage = const ComicPage(asTab: true);
    _profilePage = const ProfilePage();
    WidgetsBinding.instance.addObserver(this);
    if (initial == null) _loadModules();
    UserStore().revision.addListener(_onHistoryChanged);
    _startContinueWatchTimerIfNeeded();
  }

  Future<void> _loadModules() async {
    try {
      // 确保 token 已恢复，避免模块配置请求缺少认证导致底部导航缺失
      await Session.initReady.timeout(const Duration(seconds: 6));
    } catch (_) {}
    try {
      final modules = await MobileApi.instance.fetchModuleConfig();
      if (!mounted) return;
      setState(() {
        _modules = modules;
        _modulesLoaded = true;
      });
    } catch (error) {
      appLog('加载模块配置失败: $error');
    }
  }

  void _onHistoryChanged() {
    if (!mounted) return;
    if (_selectedTab == '剧集' &&
        _continueWatchTimer == null &&
        !_continueWatchTimerHasFired &&
        UserStore().watchHistory.isNotEmpty) {
      _showContinueWatch = true;
      _startContinueWatchTimerIfNeeded();
    }
    if (mounted) setState(() {});
  }

  void _startContinueWatchTimerIfNeeded() {
    if (_showContinueWatch && UserStore().watchHistory.isNotEmpty) {
      _continueWatchTimer?.cancel();
      setState(() {
        _continueWatchSlideOut = false;
      });
      _continueWatchTimer = Timer(Duration(seconds: 5), () {
        _continueWatchTimer = null;
        _continueWatchTimerHasFired = true;
        if (mounted) {
          setState(() {
            _continueWatchSlideOut = true;
          });
        }
        Future.delayed(Duration(milliseconds: 400), () {
          if (mounted) setState(() => _showContinueWatch = false);
        });
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    UserStore().revision.removeListener(_onHistoryChanged);
    _continueWatchTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadModules();
    }
  }

  List<_NavEntry> _buildNavEntries() {
    if (!_modulesLoaded) {
      return [
        _NavEntry(
          label: '剧集',
          page: HomePage(
            onNavigateToProfile: _navigateToProfile,
            showLive: _modules['live'] == true,
            active: _selectedTab == '剧集',
          ),
          icon: AppIcons.series,
          activeIcon: AppIcons.seriesSelected,
        ),
        _NavEntry(
          label: '我的',
          page: _profilePage,
          icon: AppIcons.profile,
          activeIcon: AppIcons.profileSelected,
        ),
      ];
    }
    if (_modules.isEmpty) {
      return [
        _NavEntry(
          label: '剧集',
          page: HomePage(
            onNavigateToProfile: _navigateToProfile,
            showLive: _modules['live'] == true,
            active: _selectedTab == '剧集',
          ),
          icon: AppIcons.series,
          activeIcon: AppIcons.seriesSelected,
        ),
        _NavEntry(
          label: '我的',
          page: _profilePage,
          icon: AppIcons.profile,
          activeIcon: AppIcons.profileSelected,
        ),
      ];
    }
    final entries = <_NavEntry>[];
    if (_modules['vod'] != false) {
      entries.add(
        _NavEntry(
          label: '剧集',
          page: HomePage(
            onNavigateToProfile: _navigateToProfile,
            showLive: _modules['live'] == true,
            active: _selectedTab == '剧集',
          ),
          icon: AppIcons.series,
          activeIcon: AppIcons.seriesSelected,
        ),
      );
    }
    if (_modules['drama'] == true) {
      entries.add(
        _NavEntry(
          label: '短剧',
          page: DramaPage(
            asTab: true,
            tabActive: _selectedTab == '短剧',
            onFeedModeChanged: (isFeed) {
              if (_isDramaFeedMode != isFeed && mounted) {
                setState(() => _isDramaFeedMode = isFeed);
              }
            },
          ),
          icon: AppIcons.drama,
          activeIcon: AppIcons.dramaSelected,
        ),
      );
    }
    if (_modules['novel'] == true) {
      entries.add(
        _NavEntry(
          label: '小说',
          page: _novelPage,
          icon: AppIcons.novel,
          activeIcon: AppIcons.novelSelected,
        ),
      );
    }
    if (_modules['manga'] == true) {
      entries.add(
        _NavEntry(
          label: '漫画',
          page: _comicPage,
          icon: AppIcons.comic,
          activeIcon: AppIcons.comicSelected,
        ),
      );
    }

    entries.add(
      _NavEntry(
        label: '我的',
        page: _profilePage,
        icon: AppIcons.profile,
        activeIcon: AppIcons.profileSelected,
      ),
    );
    return entries;
  }

  Widget _navIcon(_NavEntry e, {required bool selected}) {
    String? key;
    switch (e.label) {
      case '剧集':
        key = selected ? 'ui_nav_1' : 'ui_nav_0';
        break;
      case '小说':
      case '漫画':
      case '短剧':
        key = selected ? 'ui_nav_3' : 'ui_nav_2';
        break;
      case '一起看':
      case '我的':
      case '直播':
        key = selected ? 'ui_nav_5' : 'ui_nav_4';
        break;
    }
    return CustomIcons.icon(
      key ?? '',
      selected ? e.activeIcon : e.icon,
      size: 24,
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = _buildNavEntries();
    var selectedIndex = entries.indexWhere((e) => e.label == _selectedTab);
    if (selectedIndex < 0) selectedIndex = entries.isEmpty ? 0 : 0;
    final selectedLabel = entries.isEmpty ? '' : entries[selectedIndex].label;
    if (selectedLabel.isNotEmpty) _activatedTabs.add(selectedLabel);
    final pages = entries
        .map(
          (entry) => KeyedSubtree(
            key: ValueKey(entry.label),
            child: _activatedTabs.contains(entry.label)
                ? entry.page
                : const SizedBox.shrink(),
          ),
        )
        .toList();
    final showWatchTogetherFab =
        _selectedTab == '剧集' &&
        (!_modulesLoaded || _modules['watch_together'] != false);
    final content = Stack(
      children: [
        IndexedStack(index: selectedIndex, children: pages),
        if (selectedIndex == 0 &&
            _showContinueWatch &&
            UserStore().watchHistory.isNotEmpty)
          Positioned(
            left: 0,
            bottom: isDesktopPlatform ? 24 : 72,
            child: AnimatedSlide(
              offset: _continueWatchSlideOut
                  ? const Offset(-1.1, 0)
                  : Offset.zero,
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeIn,
              child: _buildContinueWatchBar(context),
            ),
          ),
        if (showWatchTogetherFab)
          Positioned(
            right: 16,
            bottom: isDesktopPlatform ? 24 : 88,
            child: SafeArea(
              child: GestureDetector(
                onTap: () => context.pushSafe(
                  MaterialPageRoute(builder: (_) => const WatchTogetherPage()),
                ),
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFFFF6FAE), Color(0xFFFF9A7A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFFF6FAE).withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.people_alt_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      SizedBox(height: 2),
                      Text(
                        '一起看',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                          height: 1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (isDesktopPlatform) {
      return DesktopShell(
        items: entries
            .map(
              (e) => DesktopNavItem(
                label: e.label,
                icon: e.icon,
                activeIcon: e.activeIcon,
              ),
            )
            .toList(),
        selectedIndex: selectedIndex,
        onSelected: _onItemTapped,
        content: content,
        onHistory: _goHistory,
        onFavorites: _goFavorites,
        onSettings: _goSettings,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isDramaFeed = _selectedTab == '短剧' && _isDramaFeedMode;
    final navBg = isDramaFeed ? Colors.black : Colors.transparent;
    const navSelected = kPrimaryColor;
    final navUnselected = isDramaFeed
        ? const Color(0xFFB8C2D1)
        : (isDark ? const Color(0xFFB8C2D1) : const Color(0xFF8A9099));
    final navIconBrightness = (isDark || isDramaFeed)
        ? Brightness.light
        : Brightness.dark;

    final body = content;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: isDramaFeed
            ? Colors.black
            : Colors.transparent,
        systemNavigationBarIconBrightness: navIconBrightness,
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: navIconBrightness,
      ),
      child: Scaffold(
        backgroundColor: isDramaFeed ? Colors.black : Colors.transparent,
        body: body,
        bottomNavigationBar: GlassContainer(
          color: navBg,
          borderRadius: isDramaFeed ? 0 : 20,
          blur: false,
          includeFocusBorder: false,
          boxShadow: const [],
          padding: const EdgeInsets.only(bottom: 4),
          child: BottomNavigationBar(
            elevation: 0,
            backgroundColor: navBg,
            items: entries
                .map(
                  (e) => BottomNavigationBarItem(
                    icon: _navIcon(e, selected: false),
                    activeIcon: _navIcon(e, selected: true),
                    label: e.label,
                  ),
                )
                .toList(),
            currentIndex: selectedIndex,
            selectedItemColor: navSelected,
            unselectedItemColor: navUnselected,
            onTap: _onItemTapped,
            type: BottomNavigationBarType.fixed,
          ),
        ),
      ),
    );
  }

  void _onItemTapped(int index) {
    final entries = _buildNavEntries();
    if (index < 0 || index >= entries.length) return;
    setState(() => _selectedTab = entries[index].label);
    if (index == 0) {
      _continueWatchTimerHasFired = false;
      _showContinueWatch = true;
      _startContinueWatchTimerIfNeeded();
    }
    if (_selectedTab == '一起看') {
      notifyWatchRoomChanged();
    }
  }

  /// 模块开关会改变底部导航条目数量，头像跳转必须按当前条目计算索引。
  void _navigateToProfile() {
    final entries = _buildNavEntries();
    final index = entries.indexWhere((entry) => entry.label == '我的');
    if (index >= 0) _onItemTapped(index);
  }

  void _goHistory() {
    context.pushSafe(MaterialPageRoute(builder: (_) => const HistoryPage()));
  }

  Future<void> _goFavorites() async {
    if (UserStore().user == null) {
      final loggedIn = await context.pushSafe<bool>(
        MaterialPageRoute(builder: (_) => const LoginPage()),
      );
      if (loggedIn != true || !mounted) return;
    }
    if (!mounted) return;
    context.pushSafe(MaterialPageRoute(builder: (_) => const FavoritesPage()));
  }

  void _goSettings() {
    context.pushSafe(
      MaterialPageRoute(builder: (_) => const ProfileSettingsPage()),
    );
  }

  Widget _buildContinueWatchBar(BuildContext context) {
    final history = UserStore().watchHistory.first;
    return Material(
      color: Colors.transparent,
      child: GlassContainer(
        borderRadius: 22,
        blur: true,
        blurSigma: 14,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                setState(() {
                  _continueWatchSlideOut = true;
                });
                Future.delayed(Duration(milliseconds: 400), () {
                  if (mounted) setState(() => _showContinueWatch = false);
                });
              },
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.close,
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.6),
                  size: 18,
                ),
              ),
            ),
            SizedBox(width: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => openWatchHistoryDetail(context, history),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width - 60,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  child: Text(
                    '继续看《${history.videoTitle.isNotEmpty ? history.videoTitle : '未知'}》',
                    style: TextStyle(
                      fontSize: 15,
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
