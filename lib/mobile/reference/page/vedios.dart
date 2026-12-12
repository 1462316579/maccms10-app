import 'package:idsfun/mobile/core/app_log.dart';
import 'package:idsfun/mobile/reference/utils/navigation_guard.dart';
import 'package:idsfun/mobile/reference/utils/watch_room_events.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../widgets/app_loading_gif.dart';

import '../ads/ads_config.dart';
import '../models/ads_model.dart';
import '../widgets/custom_ad_widget.dart';

import 'package:flutter/services.dart';
import 'package:idsfun/mobile/reference/services/api/ssl_management.dart';
import 'package:idsfun/mobile/reference/services/media_control_service.dart';
import 'package:idsfun/mobile/core/api/mobile_api.dart';
import 'package:idsfun/mobile/core/session.dart';
import 'package:idsfun/mobile/utils/sniff_webview.dart';
import 'package:idsfun/mobile/reference/services/media_share.dart';
import 'package:idsfun/mobile/reference/page/models/mediakit_video_controller.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart';

import 'dart:async';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'dart:convert';

import 'package:idsfun/mobile/reference/page/models/video_streaming.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:http/http.dart' as http;
import 'package:screen_brightness/screen_brightness.dart';
import 'package:volume_controller/volume_controller.dart';

import 'dart:ui';

import 'package:castscreen/castscreen.dart';
import 'package:idsfun/mobile/reference/models/user_model.dart';
import 'package:idsfun/mobile/reference/page/models/color_models.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:idsfun/mobile/reference/page/download_page.dart';

import '../services/download_manager.dart';

import 'package:idsfun/mobile/pages/login_page.dart';
import 'package:idsfun/mobile/core/navigation.dart';
import 'package:idsfun/mobile/reference/page/watch_together_page.dart';
import 'package:idsfun/mobile/reference/utils/responsive.dart';
import 'package:idsfun/mobile/reference/utils/platform_support.dart';
import 'package:idsfun/mobile/reference/utils/app_icons.dart';
import 'package:idsfun/mobile/reference/page/watch_room_page.dart';
import 'package:idsfun/mobile/reference/widgets/glass_style.dart';

part 'vedios_widgets.dart';
part 'vedios_sections.dart';
part 'vedios_player.dart';
part 'vedios_content.dart';

enum AspectRatioMode { auto, stretch, cover, ratio16_9, ratio9_16, ratio4_3 }

/// 市面常见视频/流媒体扩展名。无扩展名的 CDN 签名链接仍交给 HTTP 探测。
const List<String> _mediaFileExtensions = [
  '.mp4',
  '.m4v',
  '.mov',
  '.mkv',
  '.webm',
  '.flv',
  '.f4v',
  '.avi',
  '.wmv',
  '.mpg',
  '.mpeg',
  '.mpeg4',
  '.m2ts',
  '.mts',
  '.ts',
  '.3gp',
  '.3g2',
  '.ogv',
  '.ogg',
  '.m3u8',
  '.mpd',
  '.m4a',
  '.mp3',
  '.aac',
];

class VideoDetailPage extends StatefulWidget {
  final int vodId;
  final int? initialEpisodeIndex;
  final String? initialPlayFrom;
  final int? initialPositionSeconds;
  final int mid;

  const VideoDetailPage({
    super.key,
    required this.vodId,
    this.initialEpisodeIndex,
    this.initialPlayFrom,
    this.initialPositionSeconds,
    this.mid = 1,
  });

  @override
  State<VideoDetailPage> createState() => _VideoDetailPageState();
}

class _VideoDetailPageState extends State<VideoDetailPage>
    with TickerProviderStateMixin {
  final OvoApiManager _apiManager = OvoApiManager();
  final ScrollController _episodeScrollController = ScrollController();
  final ScrollController _mainScrollController = ScrollController();

  // 画中画状态：Android 复用原播放器，iOS 临时使用 AVPlayer PiP 并在退出后同步进度。
  final GlobalKey _pipVideoKey = GlobalKey();
  StreamSubscription<bool>? _pipStateSubscription;
  bool _isInPip = false;
  bool _resumeAfterIosPip = false;

  // 视频详情数据1
  Map<String, dynamic>? _videoDetail;
  bool _isLoading = true;
  String? _errorMessage;

  // 视频播放器相关1
  MediaKitVideoController? _videoPlayerController;
  BoxFit _videoFit = BoxFit.contain;
  double _videoAspectRatio = 16 / 9;
  bool _isPlayerInitializing = false;
  // 推荐内容延后渲染，减少详情页首屏压力
  bool _showRecommendations = false;
  bool _isPlaying = false;
  // TV 默认以全屏横屏方式进入播放器。
  bool _isFullScreen = false;
  String _currentPlayUrl = '';
  bool _videoStarted = false;

  // 新增：播放器信息map
  final Map<String, dynamic> _playerMap = {};

  // 新增：自动播放下一集标志
  final bool _autoPlayNextEpisode = true;

  // 新增：视频播放完成标志

  // 播放源和选集相关
  List<String> _playFromList = [];
  int _currentPlayFromIndex = 0;

  List<List<Map<String, String>>> _playUrlsList = []; // 所有播放源的播放地址列表
  int _currentEpisodeIndex = 0; // 当前选中的集数索引
  int _maxEpisodes = 0; // 最大集数

  // 选集弹窗控制
  bool _isReverseSort = false;

  // 详情展开控制
  late AnimationController _animationController;

  // 评论相关
  bool _isLoadingComments = false;
  List<dynamic> _commentList = [];
  String? _commentErrorMessage;
  final TextEditingController _commentInputController = TextEditingController();
  int? _replyToCommentId;
  String? _replyToName;
  bool _isSubmittingComment = false;
  int _commentTotal = 0;
  int _commentPage = 1;
  bool _commentHasMore = false;
  bool _loadingMoreComments = false;

  // 当前选中的标签（详情/评论/影评）
  String _currentTab = '详情';
  final Set<int> _builtTabs = <int>{0};

  // 播放器高度
  final double _playerHeight = 220.0;

  // 控制器显示状态
  bool _showControls = true;
  Timer? _controlsTimer;

  // 主题色
  final Color _primaryColor = kPrimaryColor;
  final Color _secondaryTextColor = kSecondaryTextColor;

  // 弹幕相关
  DanmakuController? _danmakuController;
  bool _danmakuEnabled = true;
  bool _isLoadingDanmaku = false;
  String? _danmakuErrorMessage;
  List<Map<String, dynamic>> _danmakuItems = [];
  int _currentVideoPosition = 0;
  Timer? _danmakuTimer;
  final GlobalKey _danmuKey = GlobalKey();
  bool _danmakuRunning = true;
  final TextEditingController _danmakuInputController = TextEditingController();

  // 播放器错误重试计数
  int _playerErrorRetryCount = 0;

  // 异步操作取消标记
  bool _isSwitchingEpisode = false;
  bool _isSwitchingPlayFrom = false;

  // 防止重复初始化
  String? _lastInitializedUrl;

  // 当前播放地址的请求头/原始地址，重试和降级时必须保留，否则防盗链源会失败。
  Map<String, String> _currentHeaders = const <String, String>{};
  String? _currentRawUrl;

  // 全屏状态监听

  // 自定义进度条
  double _videoProgress = 0.0; // 视频进度比例 0.0-1.0
  Timer? _progressUpdateTimer;

  // 自定义控制器拖动进度

  // 视频总时长缓存

  // 新增：资源释放锁，防止多次释放
  bool _isDisposingResources = false;

  // 新增：播放器初始化锁，防止并发初始化
  Completer<bool>? _playerInitializationCompleter;

  // 新增：播放速度
  double _playbackSpeed = 1.0;
  double _longPressSpeed = 2.0;
  final List<double> _speedOptions = [
    0.25,
    0.5,
    0.75,
    1.0,
    1.25,
    1.5,
    1.75,
    2.0,
    2.25,
    2.5,
    3.0,
    4.0,
    5.0,
  ];

  // 片头片尾（按剧集/影片ID记忆）
  bool _skipIntroOutroEnabled = false;
  int _introSeconds = 0;
  int _outroSeconds = 0;
  bool _skipAppliedForCurrentEpisode = false;
  bool _outroSkipTriggered = false;

  // 定时关闭
  String _sleepTimerMode = 'off'; // off, 30, 60, end, custom
  DateTime? _sleepTimerAt;
  Timer? _sleepTimer;

  // 手势相关变量
  int _seekStartPosition = 0;

  // 在 _VideoDetailPageState 类中添加：
  int _switchEpisodeToken = 0;

  // 新增：画面设置模式枚举
  AspectRatioMode _aspectRatioMode = AspectRatioMode.auto;

  // 控件锁定状态
  bool _isLocked = false;

  // 在_VideoDetailPageState中添加变量
  double _brightnessValue = 0.5;
  double _volumeValue = 0.5;
  bool _brightnessIndicator = false;
  bool _volumeIndicator = false;
  Timer? _brightnessTimer;
  Timer? _volumeTimer;
  String? _gestureType;
  Offset _initialFocalPoint = Offset.zero;
  late final VolumeController _volumeController;
  StreamSubscription<double>? _volumeSubscription;

  // 横向拖动快进/快退相关变量
  double? _horizontalDragStartDx;
  int _seekOffsetSeconds = 0;
  bool _showSeekIndicator = false;

  // 新增：提前解析下集url
  String? _preResolvedNextUrl;
  String? _preResolvedNextRawUrl;
  Map<String, String> _preResolvedNextHeaders = const <String, String>{};
  int? _preResolvedNextIndex;

  // 长按2倍速相关
  bool _showSpeedTip = false;
  double _lastPlaybackSpeed = 1.0;
  AnimationController? _speedTipAnimController;
  Animation<double>? _speedTipAnim;

  // 自动切集标志,暂时没用1

  bool _danmakuMassiveMode = true;
  double _danmakuOpacity = 1.0;
  double _danmakuFontSize = 19;
  final int _danmakuFontWeight = 7;
  final bool _danmakuHideScroll = false;
  final bool _danmakuHideTop = false;
  final bool _danmakuHideBottom = false;
  final bool _danmakuHideSpecial = false;
  final bool _danmakuSafeArea = false;
  double _danmakuStrokeWidth = 0.8;
  double _danmakuDuration = 10.0;
  final double _danmakuStaticDuration = 5.0;
  double _danmakuLineHeight = 1.5;
  // Timer? _danmakuTimer;

  // 投屏相关变量
  List<Device> _castDevices = [];
  bool _isLoadingDevices = false;
  String? _castError;
  Device? _activeCastDevice;
  String _lastCastUrl = '';

  late final PageController _pageController;
  double _tabIndicatorPosition = 0.0; // 0为详情，1为评论，2为影评

  double? _averageScore;
  bool _isLoadingScore = false;

  // 影评（对接视频详情打分机制）
  int _scoreNum = 0;
  double _myScore = 0.0;
  final TextEditingController _reviewController = TextEditingController();
  final FocusNode _reviewFocusNode = FocusNode();

  bool _isSubmittingScore = false;
  bool _hasRated = false;
  bool _isFetchingScoreDetails = false;
  Map<int, int> _scoreDistribution = {5: 0, 4: 0, 3: 0, 2: 0, 1: 0};
  List<dynamic> _reviewList = [];
  bool _isLoadingReviews = false;
  final Set<int> _likedReviewIds = <int>{};
  final Set<int> _reportedReviewIds = <int>{};
  int _reviewTotal = 0;
  int _reviewPage = 1;
  bool _reviewHasMore = false;
  bool _loadingMoreReviews = false;

  int? _initEpisodeIndex;
  String? _initPlayFrom;
  int? _initPositionSeconds;

  // 新增：首次播放标志
  bool _isFirstPlay = true;

  final Battery _battery = Battery();
  int _batteryLevel = 100;
  BatteryState _batteryState = BatteryState.full;
  String _currentTime = '';
  Timer? _batteryTimer;

  int? _watchingCount;
  Timer? _watchingTimer;

  /// 防止快速连点“建房间”重复创建多个房间。
  bool _isCreatingWatchRoom = false;

  double _danmakuDurationOrigin = 10.0; // 记录原始弹幕速度

  bool _isDraggingProgress = false;
  double _dragProgress = 0.0;

  bool _isFavorited = false;
  bool _isLiked = false;

  OverlayEntry? _downloadOverlayEntry;
  Timer? _downloadOverlayTimer;

  // 1. state加字段
  Map<String, String> _downloadedEpisodes = {};

  // 更新弹幕参数
  void _updateDanmakuOption({
    double? opacity,
    double? fontSize,
    double? duration,
    bool? massiveMode,
    bool? safeArea,
    double? strokeWidth,
    double? staticDuration,
    double? lineHeight,
  }) {
    _danmakuController?.updateOption(
      _danmakuController!.option.copyWith(
        fontSize: fontSize ?? _danmakuFontSize,
        duration: duration ?? _danmakuDuration,
        staticDuration: staticDuration ?? _danmakuStaticDuration,
        strokeWidth: strokeWidth ?? _danmakuStrokeWidth,
        massiveMode: massiveMode ?? _danmakuMassiveMode,
        hideScroll: _danmakuHideScroll,
        hideTop: _danmakuHideTop,
        hideBottom: _danmakuHideBottom,
        safeArea: safeArea ?? _danmakuSafeArea,
        lineHeight: lineHeight ?? _danmakuLineHeight,
      ),
    );
    if (opacity != null) {
      setState(() {
        _danmakuOpacity = opacity;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    // 历史记录检测：如果未传递初始参数，则自动检测历史记录
    if (widget.initialEpisodeIndex == null &&
        widget.initialPlayFrom == null &&
        widget.initialPositionSeconds == null) {
      final list = UserStore().watchHistory
          .where((item) => item.videoId == widget.vodId.toString())
          .toList();
      final history = list.isNotEmpty ? list.first : null;
      if (history != null) {
        _initEpisodeIndex = history.episodeIndex;
        _initPlayFrom = history.playFrom;
        _initPositionSeconds = history.positionSeconds;
      } else {
        _initEpisodeIndex = null;
        _initPlayFrom = null;
        _initPositionSeconds = null;
      }
    } else {
      _initEpisodeIndex = widget.initialEpisodeIndex;
      _initPlayFrom = widget.initialPlayFrom;
      _initPositionSeconds = widget.initialPositionSeconds;
    }
    _pageController = PageController(initialPage: _currentTab == '详情' ? 0 : 1);
    _tabIndicatorPosition = _currentTab == '详情' ? 0.0 : 1.0;
    _pageController.addListener(() {
      if (!mounted) return;
      final pos = _pageController.page;
      if (pos == null) return;
      // 只在跨页时刷新一次，避免滑动过程中每帧 setState 重建整页。
      final rounded = pos.roundToDouble();
      if (rounded == _tabIndicatorPosition) return;
      setState(() {
        _tabIndicatorPosition = rounded;
      });
    });
    _listenPipState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadSkipSettings();
      _fetchVideoDetail();
      _checkDownloadedEpisodes();
      Future<void>.delayed(const Duration(milliseconds: 1200), () {
        if (mounted) _fetchAverageScore();
      });
      Future<void>.delayed(const Duration(seconds: 2), () {
        if (!mounted) return;
        AdsManager.instance.maybeShowDetailAd();
      });
    });

    // 初始化动画控制器
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    // 设置状态栏为透明
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
      ),
    );

    _speedTipAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _speedTipAnim = CurvedAnimation(
      parent: _speedTipAnimController!,
      curve: Curves.easeInOut,
    );

    // 非关键初始化延后，避免进页卡顿/平台通道阻塞
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 1500), () async {
        if (!mounted) return;
        try {
          await _initBrightness();
        } catch (_) {}
        if (!mounted) return;
        try {
          _initVolumeController();
        } catch (_) {}
        if (!mounted) return;
        try {
          _initBatteryAndTime();
        } catch (_) {}
      });
    });
    // 观看人数延后获取（详情加载后也会触发一次）；避免进页并发
    _watchingTimer = Timer.periodic(const Duration(minutes: 4), (_) {
      if (mounted) _fetchWatchingCount();
    });
  }

  void _checkDownloadedEpisodes() {
    final vodIdStr = widget.vodId.toString();
    final list = DownloadHelper.getDownloadedEpisodesByVodId(vodIdStr);
    _downloadedEpisodes = {for (var e in list) e['episode']!: e['localPath']!};
    appLog('本地已下载集数: $_downloadedEpisodes');
  }

  Future<void> _fetchFavoriteStatus() async {
    final vodId = int.tryParse(_videoDetail?['vod_id']?.toString() ?? '') ?? 0;
    if (vodId > 0) {
      final favorited = await _apiManager.isVideoFavorited(vodId);
      if (!mounted) return;
      setState(() {
        _isFavorited = favorited;
      });
    }
  }

  Future<void> _fetchLikeStatus() async {
    final vodId = int.tryParse(_videoDetail?['vod_id']?.toString() ?? '') ?? 0;
    if (vodId <= 0) return;
    try {
      final liked = await MobileApi.instance.isLiked(vodId, mid: widget.mid);
      if (!mounted) return;
      setState(() => _isLiked = liked);
    } catch (_) {}
  }

  Future<void> _toggleFavorite() async {
    final vodId = int.tryParse(_videoDetail?['vod_id']?.toString() ?? '') ?? 0;
    if (vodId == 0) return;
    bool success = false;
    if (_isFavorited) {
      success = await _apiManager.removeVideoFavorite(vodId);
    } else {
      success = await _apiManager.addVideoFavorite(vodId);
    }
    if (success) {
      setState(() {
        _isFavorited = !_isFavorited;
      });
    }
  }

  Future<void> _toggleLike() async {
    final vodId = int.tryParse(_videoDetail?['vod_id']?.toString() ?? '') ?? 0;
    if (vodId <= 0) return;
    final next = !_isLiked;
    setState(() => _isLiked = next);
    try {
      await MobileApi.instance.toggleLike(
        vodId: vodId,
        like: next,
        mid: widget.mid,
      );
    } catch (_) {
      if (mounted) setState(() => _isLiked = !next);
    }
  }

  void _initBatteryAndTime() {
    _updateBatteryAndTime();
    _batteryTimer = Timer.periodic(
      Duration(seconds: 20),
      (_) => _updateBatteryAndTime(),
    );
  }

  Future<void> _updateBatteryAndTime() async {
    final now = DateTime.now();
    if (isDesktopPlatform) {
      if (mounted) setState(() => _currentTime = _formatTime(now));
      return;
    }
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      if (!mounted) return;
      setState(() {
        _batteryLevel = level;
        _batteryState = state;
        _currentTime = _formatTime(now);
      });
    } catch (e) {
      if (mounted) setState(() => _currentTime = _formatTime(now));
    }
  }

  String _formatTime(DateTime dt) {
    String hour = dt.hour.toString().padLeft(2, '0');
    String minute = dt.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  void _initVolumeController() {
    _volumeController = VolumeController.instance;
    _volumeSubscription = _volumeController.addListener((volume) {
      setState(() {
        _volumeValue = volume;
      });
    }, fetchInitialVolume: true);
  }

  Future<void> _initBrightness() async {
    try {
      _brightnessValue = await ScreenBrightness().current;
    } catch (e) {
      appLog('获取亮度失败: $e');
    }
  }

  Future<void> _setBrightness(double value) async {
    value = value.clamp(0.0, 1.0);
    try {
      await ScreenBrightness().setScreenBrightness(value);
      setState(() {
        _brightnessValue = value;
        _brightnessIndicator = true;
      });
      _brightnessTimer?.cancel();
      _brightnessTimer = Timer(const Duration(milliseconds: 800), () {
        if (mounted) {
          setState(() {
            _brightnessIndicator = false;
          });
        }
      });
    } catch (e) {
      appLog('设置亮度失败: $e');
    }
  }

  Future<void> _setVolume(double value) async {
    value = value.clamp(0.0, 1.0);
    try {
      await _volumeController.setVolume(value);
      setState(() {
        _volumeValue = value;
        _volumeIndicator = true;
      });
      _volumeTimer?.cancel();
      _volumeTimer = Timer(const Duration(milliseconds: 800), () {
        if (mounted) {
          setState(() {
            _volumeIndicator = false;
          });
        }
      });
    } catch (e) {
      appLog('设置音量失败: $e');
    }
  }

  /// 启动进度条更新定时器
  void _startProgressUpdateTimer() {
    appLog('进入_startProgressUpdateTimer');
    _progressUpdateTimer?.cancel();
    _progressUpdateTimer = Timer.periodic(Duration(milliseconds: 200), (timer) {
      if (!mounted ||
          _videoPlayerController == null ||
          !_videoPlayerController!.value.isInitialized) {
        return;
      }

      if (_isDraggingProgress) return;

      _updateVideoProgress();
    });
  }

  void _updateVideoProgress() {
    if (_videoPlayerController == null ||
        !_videoPlayerController!.value.isInitialized) {
      return;
    }

    final position = _videoPlayerController!.value.position;
    final Duration duration = _videoPlayerController!.value.duration;

    // 检查视频是否真正加载完成（通过检查总时长是否大于0）
    bool isVideoLoaded = duration.inMilliseconds > 0;

    // 检查视频是否真正开始播放（确保视频已加载且开始播放）
    if (!_videoStarted &&
        isVideoLoaded &&
        position.inMilliseconds > 0 &&
        _videoPlayerController!.value.isPlaying) {
      appLog('视频开始播放，设置 _videoStarted = true');
      _videoStarted = true;

      // 清空之前可能已经发送的弹幕状态
      for (var item in _danmakuItems) {
        item['sent'] = false;
      }

      // 清空弹幕屏幕
      if (_danmakuController != null) {
        appLog('清空弹幕屏幕');
        _danmakuController!.clear();
      }

      // 确保弹幕控制器处于运行状态
      if (_danmakuController != null) {
        appLog('恢复弹幕控制器运行');
        _danmakuController!.resume();
        _danmakuRunning = true;
      }
    }

    if (isVideoLoaded) {
      final double progress = position.inMilliseconds / duration.inMilliseconds;
      if (mounted && progress != _videoProgress) {
        setState(() {
          _videoProgress = progress.clamp(0.0, 1.0);
          _currentVideoPosition = position.inMilliseconds;
        });
      }

      // ====== 新增：5/8时提前解析下一集 ======
      if (_playUrlsList.isNotEmpty &&
          _currentPlayFromIndex < _playUrlsList.length) {
        final nextIndex = _currentEpisodeIndex + 1;
        if (nextIndex < _playUrlsList[_currentPlayFromIndex].length) {
          final nextRawUrl =
              _playUrlsList[_currentPlayFromIndex][nextIndex]['url'] ?? '';
          // 只在5/8时且未提前解析过才触发
          if (_preResolvedNextIndex != nextIndex &&
              progress >= 5 / 8 &&
              nextRawUrl.isNotEmpty) {
            _preResolvedNextIndex = nextIndex;
            _preResolvedNextUrl = null;
            _preResolvedNextRawUrl = nextRawUrl;
            _preResolvedNextHeaders = const <String, String>{};
            _resolvePlayUrl(nextRawUrl, _playFromList[_currentPlayFromIndex])
                .then((result) {
                  if (mounted && _preResolvedNextIndex == nextIndex) {
                    _preResolvedNextUrl = result['url'] as String?;
                    _preResolvedNextRawUrl =
                        (result['rawUrl'] ?? nextRawUrl) as String?;
                    final parsedHeaders = result['headers'];
                    if (parsedHeaders is Map<String, String>) {
                      _preResolvedNextHeaders = parsedHeaders;
                    }
                  }
                })
                .catchError((e) {
                  // 解析失败不影响主流程
                  appLog('提前解析下一集失败: $e');
                });
          }
        }
      }
      // ====== END ======

      // 同步弹幕控制器状态
      _syncDanmakuControllerState();

      // 处理弹幕显示
      _handleDanmakuDisplay(position);
    }
  }

  /// 彻底释放所有播放器资源
  Future<void> _disposeAllPlayers() async {
    // 防止重复释放
    if (_isDisposingResources) return;
    _isDisposingResources = true;

    appLog('释放所有播放器资源');

    try {
      // 停止所有定时器
      _progressUpdateTimer?.cancel();
      _danmakuTimer?.cancel();
      _controlsTimer?.cancel();

      // 移除监听器 - 必须在dispose之前
      _videoPlayerController?.removeListener(_onVideoPositionChanged);

      // 暂停播放
      if (_videoPlayerController != null &&
          _videoPlayerController!.value.isInitialized) {
        try {
          // pause() 可能永远 ack；给它加超时，避免 _disposeAllPlayers
          // 挂住整个播放器初始化流程。
          await _videoPlayerController!.pause().timeout(
            const Duration(seconds: 2),
          );
        } catch (e) {
          appLog('暂停播放失败: $e');
        }
      }

      // 释放 media_kit 播放器。打开失败时先 stop 再延迟销毁，避免旧版
      // media_kit 在 Android 主线程同步等待内核退出导致 ANR。
      if (_videoPlayerController != null) {
        final controller = _videoPlayerController!;
        try {
          await controller.disposeSafely();
        } catch (e) {
          appLog('释放 MediaKit 播放器失败: $e');
        } finally {
          _videoPlayerController = null;
        }
      }

      // 强制垃圾回收
      await Future.delayed(Duration(milliseconds: 300));
    } catch (e) {
      appLog('释放播放器资源时发生异常: $e');
    } finally {
      _isDisposingResources = false;
    }
  }

  @override
  void dispose() {
    appLog("VideoDetailPage dispose called");
    _pipStateSubscription?.cancel();
    if (_isInPip) unawaited(MediaControlService.exitPictureInPicture());
    // 取消所有定时器
    _controlsTimer?.cancel();
    _danmakuTimer?.cancel();
    _progressUpdateTimer?.cancel();

    // 新增：保存观看历史
    _saveWatchHistory();

    // 释放播放器资源
    _disposeAllPlayers();

    // 释放其他资源
    _animationController.dispose();
    _episodeScrollController.dispose();
    _mainScrollController.dispose();

    // 禁用屏幕常亮（桌面端无此能力）
    if (!isDesktopPlatform) WakelockPlus.disable();

    // 恢复系统UI设置
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);

    // TV 始终保持横屏；移动端退出全屏后恢复竖屏。
    if (_isFullScreen) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
      ]);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }

    // 移除错误的 disable 调用
    // _floating.disable().catchError((e) => appLog('退出PiP失败: $e'));

    _volumeSubscription?.cancel();
    _speedTipAnimController?.dispose();
    _pageController.dispose();
    _commentInputController.dispose();
    _danmakuInputController.dispose();
    _reviewController.dispose();
    _reviewFocusNode.dispose();
    _batteryTimer?.cancel();
    _watchingTimer?.cancel();
    super.dispose();
  }

  // 新增：保存观看历史方法
  void _saveWatchHistory() {
    try {
      if (_videoDetail != null &&
          _videoPlayerController != null &&
          _videoPlayerController!.value.isInitialized) {
        final String videoId = (_videoDetail?['vod_id'] ?? '').toString();
        final int episodeIndex = _currentEpisodeIndex;
        final int positionSeconds =
            _videoPlayerController!.value.position.inSeconds;
        final String playFrom =
            (_playFromList.isNotEmpty &&
                _currentPlayFromIndex < _playFromList.length)
            ? _playFromList[_currentPlayFromIndex]
            : '';
        final String videoTitle = (_videoDetail?['vod_name'] ?? '').toString();
        final String videoCover = (_videoDetail?['vod_pic'] ?? '').toString();
        final item = WatchHistoryItem(
          mid: widget.mid,
          videoId: videoId,
          episodeIndex: episodeIndex,
          positionSeconds: positionSeconds,
          durationSeconds: _videoPlayerController!.value.duration.inSeconds,
          playFrom: playFrom,
          timestamp: DateTime.now(),
          videoTitle: videoTitle,
          videoCover: videoCover,
        );
        unawaited(UserStore().addWatchHistory(item));
      }
    } catch (e) {
      appLog('保存观看历史失败: $e');
    }
  }

  /// 获取视频详情
  Future<void> _fetchVideoDetail() async {
    if (!mounted) return;

    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });

      // 获取视频详情数据（加总超时，避免请求悬挂导致页面一直 loading）
      final dynamic result = await MobileApi.instance
          .fetchDetail(widget.vodId)
          .then((detail) => detail.raw)
          .timeout(const Duration(seconds: 20));

      if (!mounted) return;

      if (result is Map<String, dynamic>) {
        setState(() {
          _videoDetail = result;
          _isLoading = false;
        });
        // 延后非关键请求/解析，让详情首帧先渲染
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Future<void>.delayed(const Duration(milliseconds: 120), () {
            if (!mounted) return;
            _parsePlaySources();
            _parsePlayerList();

            // 支持初始集数/播放源/进度跳转
            int playFromIndex = 0;
            int episodeIndex = 0;
            if (_initPlayFrom != null && _playFromList.isNotEmpty) {
              final idx = _playFromList.indexOf(_initPlayFrom!);
              if (idx != -1) playFromIndex = idx;
            }
            if (_initEpisodeIndex != null) {
              episodeIndex = _initEpisodeIndex!;
            }
            if (playFromIndex < 0 || playFromIndex >= _playUrlsList.length) {
              playFromIndex = 0;
            }
            final episodesForSource = _playUrlsList.isNotEmpty
                ? _playUrlsList[playFromIndex]
                : <Map<String, String>>[];
            if (episodeIndex < 0 || episodeIndex >= episodesForSource.length) {
              episodeIndex = 0;
            }
            if (_playFromList.isNotEmpty && episodesForSource.isNotEmpty) {
              setState(() {
                _currentPlayFromIndex = playFromIndex;
                _currentEpisodeIndex = episodeIndex;
              });
            }
            // 不自动播放：等待用户点击播放，避免进页卡死
          });
          Future<void>.delayed(const Duration(milliseconds: 800), () {
            if (!mounted) return;
            _fetchFavoriteStatus();
            _fetchLikeStatus();
          });
          Future<void>.delayed(const Duration(milliseconds: 1000), () {
            if (!mounted) return;
            _fetchWatchingCount();
          });
          Future<void>.delayed(const Duration(milliseconds: 1200), () {
            if (!mounted) return;
            _fetchCommentAndReviewCounts();
          });
        });
      } else {
        if (mounted) {
          setState(() {
            _errorMessage = '获取视频详情失败: 数据格式错误';
            _isLoading = false;
          });
        }
      }
    } catch (e) {
      appLog('获取视频详情失败: $e');
      if (mounted) {
        setState(() {
          _errorMessage = '获取视频详情失败: ${e.toString()}';
          _isLoading = false;
        });
      }
    }
  }

  /// 解析播放源和播放地址
  void _parsePlaySources() {
    if (_videoDetail == null || !mounted) return;

    // 解析播放源
    final String playFrom = (_videoDetail!['vod_play_from'] ?? '').toString();
    if (playFrom.isNotEmpty) {
      _playFromList = playFrom.split('\$\$\$');
    }

    // 解析播放地址
    final String playUrl = (_videoDetail!['vod_play_url'] ?? '').toString();
    if (playUrl.isNotEmpty) {
      // 分割不同播放源的地址
      final List<String> playUrlsBySource = playUrl.split('\$\$\$');

      _playUrlsList = [];
      _maxEpisodes = 0; // Reset max episodes

      // 处理每个播放源的地址
      for (var i = 0; i < playUrlsBySource.length; i++) {
        final String sourceUrl = playUrlsBySource[i];
        final List<Map<String, String>> episodes = [];

        // 分割每一集
        final List<String> episodeItems = sourceUrl.split('#');

        for (var episodeItem in episodeItems) {
          // 分割集数名称和URL
          final List<String> parts = episodeItem.split('\$');
          if (parts.length == 2) {
            episodes.add({
              'name': parts[0],
              'url': parts[1].replaceAll(r'\/', '/'),
            });
          }
        }
        _playUrlsList.add(episodes);
        // Update max episodes count
        if (episodes.length > _maxEpisodes) {
          _maxEpisodes = episodes.length;
        }
      }
    }

    appLog('播放源数量: ${_playFromList.length}, 最大集数: $_maxEpisodes');
  }

  /// 解析player_list
  void _parsePlayerList() {
    final playerList = _videoDetail?['player_list'];
    if (playerList is List) {
      for (var item in playerList) {
        if (item is Map<String, dynamic> && item['player'] != null) {
          _playerMap[item['player']] = item;
        }
      }
    }
  }

  /// 只接受 http/https；其它协议由播放器自行处理。
  bool _isHttpUrl(String url) {
    final uri = Uri.tryParse(url.trim().replaceAll(r'\/', '/'));
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// 按扩展名判断媒体直链，覆盖主流视频/流媒体格式。
  bool _isDirectMediaUrl(String url) {
    if (!_isHttpUrl(url)) return false;
    final path = url.split('?').first.split('#').first.toLowerCase();
    return _mediaFileExtensions.any(path.endsWith);
  }

  bool _isPlayableHttpResponse(http.Response response) {
    final status = response.statusCode;
    if (status < 200 || status >= 400) return false;
    final contentType = (response.headers['content-type'] ?? '').toLowerCase();
    if (contentType.startsWith('video/') || contentType.startsWith('audio/')) {
      return true;
    }
    if (contentType.contains('mpegurl') ||
        contentType.contains('dash+xml') ||
        contentType.contains('octet-stream') ||
        contentType.contains('binary') ||
        contentType.contains('mp4') ||
        contentType.contains('x-mpeg')) {
      return true;
    }
    // 部分 CDN 把 m3u8 当 text/plain 返回。
    if (contentType.startsWith('text/plain') &&
        response.body.trimLeft().startsWith('#EXTM3U')) {
      return true;
    }
    return false;
  }

  /// 从分享页 HTML 中提取真实媒体地址，不调用任何解析接口。
  List<String> _extractEmbeddedMediaUrls(String html, String baseUrl) {
    final text = html
        .replaceAll(r'\/', '/')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'");
    final found = <String>[];
    void addCandidate(String raw) {
      final value = raw.trim();
      if (value.isEmpty) return;
      Uri resolved;
      try {
        final base = Uri.parse(baseUrl);
        resolved = value.startsWith('http')
            ? Uri.parse(value)
            : base.resolve(value);
      } catch (_) {
        return;
      }
      final url = resolved.toString();
      if (_isHttpUrl(url) && !found.contains(url)) found.add(url);
    }

    // 常见 CMS/网盘分享页变量：var main = "/xxx/index.m3u8?sign=..."
    final named = RegExp(
      r'''(?:var\s+)?(?:main|m3u8|video(?:_url|_src)?|playurl|play_url|url)\s*[:=]\s*["']([^"']+)["']''',
      caseSensitive: false,
    );
    for (final m in named.allMatches(text)) {
      addCandidate(m.group(1) ?? '');
    }
    // 引号内带常见媒体扩展名的地址。
    final quoted = RegExp(
      r'''["']([^"']*\.(?:m3u8|mp4|m4v|mov|mkv|webm|flv|f4v|avi|wmv|mpg|mpeg|ts|m2ts|3gp|ogv|mpd)(?:\?[^"']*)?)["']''',
      caseSensitive: false,
    );
    for (final m in quoted.allMatches(text)) {
      addCandidate(m.group(1) ?? '');
    }
    // 裸链接兜底。
    final bare = RegExp(
      r'''https?://[^\s<>"']+\.(?:m3u8|mp4|m4v|mov|mkv|webm|flv|f4v|avi|wmv|mpg|mpeg|ts|m2ts|3gp|ogv|mpd)(?:\?[^\s<>"']*)?''',
      caseSensitive: false,
    );
    for (final m in bare.allMatches(text)) {
      addCandidate(m.group(0) ?? '');
    }
    return found;
  }

  /// 根据player_list自动处理url。
  ///
  /// 播放地址必须先确认是媒体再交给 media_kit，否则 libmpv 会把 HTML/JSON
  /// 当成媒体打开并抛出 "Failed to recognize file format."。
  Future<Map<String, dynamic>> _resolvePlayUrl(
    String rawUrl,
    String playFrom,
  ) async {
    const defaultUa =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:138.0) Gecko/20100101 Firefox/138.0';
    final normalized = rawUrl.trim().replaceAll(r'\/', '/');
    final playerInfo = _playerMap[playFrom];
    final referer = (playerInfo?['referer'] ?? '').toString();
    final headers = <String, String>{
      if (referer.isNotEmpty) 'Referer': referer,
    };
    final parseApi = (playerInfo?['url'] ?? '').toString();
    // 后端只有在播放器配置了 parse 且 ps=1 时才下发 type=json / url。
    // 没有这两个字段的播放源一律视为直连，绝不请求任何解析接口。
    final needsParse =
        playerInfo != null &&
        playerInfo['type']?.toString() == 'json' &&
        parseApi.isNotEmpty;

    Future<http.Response?> probe(String candidate) async {
      if (candidate.isEmpty) return null;
      final value = candidate.trim().replaceAll(' ', '%20');
      final lower = value.toLowerCase();
      if (lower.contains('player-code-') || lower.startsWith('section:')) {
        return null;
      }
      final uri = Uri.tryParse(value);
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        return null;
      }
      try {
        return await http
            .get(
              uri,
              headers: <String, String>{
                ...headers,
                'User-Agent': defaultUa,
                'Range': 'bytes=0-0',
              },
            )
            .timeout(const Duration(seconds: 8));
      } catch (e) {
        appLog('校验播放地址可用性失败: $e');
        return null;
      }
    }

    /// Range 探测可能只返回 1 字节，提取页面内媒体地址时必须重新取完整正文。
    Future<String> fetchFullBody(String candidate) async {
      final uri = Uri.tryParse(candidate.trim().replaceAll(' ', '%20'));
      if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
        return '';
      }
      try {
        final response = await http
            .get(
              uri,
              headers: <String, String>{...headers, 'User-Agent': defaultUa},
            )
            .timeout(const Duration(seconds: 8));
        return response.body;
      } catch (e) {
        appLog('读取分享页正文失败: $e');
        return '';
      }
    }

    /// 返回真正可播的地址；分享页会从 HTML 中提取真实媒体地址。
    Future<String?> tryCandidate(
      String candidate, {
      String? htmlBaseUrl,
    }) async {
      if (_isDirectMediaUrl(candidate)) return candidate;
      final response = await probe(candidate);
      if (response == null) return null;
      if (_isPlayableHttpResponse(response)) return candidate;
      final contentType = (response.headers['content-type'] ?? '')
          .toLowerCase();
      if (!contentType.contains('html') && !contentType.contains('json')) {
        return null;
      }
      final body = contentType.contains('html') || contentType.contains('json')
          ? await fetchFullBody(candidate)
          : response.body;
      for (final embedded in _extractEmbeddedMediaUrls(
        body,
        htmlBaseUrl ?? candidate,
      )) {
        final embeddedResponse = await probe(embedded);
        if (embeddedResponse != null &&
            _isPlayableHttpResponse(embeddedResponse)) {
          appLog('从页面中提取真实媒体地址: $embedded');
          return embedded;
        }
      }
      return null;
    }

    if (_isDirectMediaUrl(normalized)) {
      return {'url': normalized, 'headers': headers, 'rawUrl': normalized};
    }

    // 未配置解析接口的播放源一律直连。很多 CDN 直链不带扩展名，不能因为
    // 扩展名判断失败就去请求解析接口；分享页则尝试提取页面内真实媒体地址。
    if (!needsParse) {
      final playable = await tryCandidate(normalized);
      if (playable != null) {
        appLog('直连播放（播放器未配置解析接口）: $playable');
        return {'url': playable, 'headers': headers, 'rawUrl': normalized};
      }
      throw Exception('解析失败');
    }

    // 解析：由后端决定是否嗅探；仅当后端返回嗅探模式时才走 WebView 嗅探
    try {
      final sniffed = await resolveWithSniff(
        context,
        api: MobileApi.instance,
        rawUrl: normalized,
        customParseUrl: parseApi.isNotEmpty ? parseApi : null,
        needsParse: true,
        from: playFrom,
        mid: widget.mid,
      );
      if (sniffed != null && sniffed.isNotEmpty) {
        final playable = await tryCandidate(sniffed) ?? sniffed;
        return {'url': playable, 'headers': headers, 'rawUrl': normalized};
      }
    } catch (_) {
      // fallback to legacy logic below
    }

    // 只有播放器明确配置了 JSON 解析接口时，才请求该接口。
    final apiUrl = parseApi + Uri.encodeComponent(normalized);
    appLog('解析URL: $apiUrl');
    try {
      final resp = await http
          .get(Uri.parse(apiUrl), headers: {'User-Agent': defaultUa})
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode == 200) {
        final data = json.decode(resp.body);
        final resolved = (data is Map ? data['url'] : null)?.toString() ?? '';
        final playable = resolved.isEmpty ? null : await tryCandidate(resolved);
        if (playable != null) {
          appLog('解析成功，真实URL: $playable');
          return {'url': playable, 'headers': headers, 'rawUrl': normalized};
        }
        appLog('JSON解析结果不是可播放媒体: $resolved');
      } else {
        appLog('HTTP请求失败: ${resp.statusCode}');
      }
    } catch (e) {
      appLog('JSON解析异常: $e');
    }

    // 解析接口失败时仍走后端 /v1/parse，但仅限“需要解析”的播放源。
    try {
      final parsed = await _apiManager.get(
        '/v1/parse',
        queryParameters: {'url': normalized},
      );
      final resolved = (parsed is Map ? parsed['url'] : null)?.toString() ?? '';
      final playable = resolved.isEmpty ? null : await tryCandidate(resolved);
      if (playable != null) {
        return {'url': playable, 'headers': headers, 'rawUrl': normalized};
      }
    } catch (e) {
      appLog('后端解析播放地址失败: $e');
    }

    throw Exception('解析失败');
  }

  /// 只拦截明显的 HTML 播放页；真正的媒体校验在 [_resolvePlayUrl] 完成。
  bool _isHtmlPage(String url) {
    if (_isDirectMediaUrl(url)) return false;
    final lower = url.toLowerCase().split('?').first;
    return lower.endsWith('.html') || lower.contains('/play/');
  }

  /// 普通探测失败时，按扩展名给出 libavformat demuxer 名称作为兜底。
  /// 无扩展名的 CDN 直链返回 null，依靠 libmpv 降低探测分数处理。
  String? _guessLavfFormat(String url) {
    final path = url.toLowerCase().split('?').first.split('#').first;
    if (path.endsWith('.m3u8')) return 'hls';
    if (path.endsWith('.mpd')) return 'dash';
    if (path.endsWith('.ts') ||
        path.endsWith('.m2ts') ||
        path.endsWith('.mts')) {
      return 'mpegts';
    }
    if (path.endsWith('.flv') || path.endsWith('.f4v')) return 'flv';
    if (path.endsWith('.mp4') ||
        path.endsWith('.m4v') ||
        path.endsWith('.mov') ||
        path.endsWith('.3gp')) {
      return 'mp4';
    }
    if (path.endsWith('.mkv')) return 'matroska';
    if (path.endsWith('.webm')) return 'webm';
    if (path.endsWith('.avi')) return 'avi';
    if (path.endsWith('.wmv') || path.endsWith('.asf')) return 'asf';
    if (path.endsWith('.mpg') || path.endsWith('.mpeg')) return 'mpeg';
    if (path.endsWith('.ogv') || path.endsWith('.ogg')) return 'ogg';
    return null;
  }

  /// 构造播放器初始化候选地址。
  ///
  /// 源站拒绝 Referer/Cookie 或 URL 含未编码字符时，从“完整请求头”逐步
  /// 降级到“仅 UA”和“无请求头”，并在最后尝试后端返回的原始地址。
  List<Map<String, dynamic>> _buildPlayerCandidates(
    String url,
    Map<String, String>? headers, {
    String? rawUrl,
  }) {
    const defaultUa =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:138.0) Gecko/20100101 Firefox/138.0';
    final originalHeaders = <String, String>{...?headers};
    if (!originalHeaders.containsKey('User-Agent')) {
      originalHeaders['User-Agent'] = defaultUa;
    }

    final sanitized = url.trim().replaceAll(' ', '%20');
    final uaOnly = <String, String>{'User-Agent': defaultUa};

    final candidates = <Map<String, dynamic>>[
      {'url': url, 'headers': originalHeaders},
      {'url': sanitized, 'headers': originalHeaders},
      {'url': sanitized, 'headers': uaOnly},
      {'url': sanitized, 'headers': <String, String>{}},
    ];

    if (rawUrl != null &&
        rawUrl.isNotEmpty &&
        rawUrl != url &&
        rawUrl != sanitized) {
      candidates
        ..add({'url': rawUrl, 'headers': originalHeaders})
        ..add({'url': rawUrl, 'headers': <String, String>{}});
    }

    // 去重，避免重复初始化同一个地址
    final seen = <String>{};
    return candidates.where((c) {
      final headerMap = c['headers'] as Map<String, String>;
      final headerKey =
          headerMap.entries.map((e) => '${e.key}=${e.value}').toList()..sort();
      final key = '${c['url']}|${headerKey.join(';')}';
      if (seen.contains(key)) return false;
      seen.add(key);
      return true;
    }).toList();
  }

  /// 播放过程中 media_kit 报表层错误时，降级为无请求头重试一次。
  void _handlePlaybackRuntimeError(String description) {
    // PiP 切换期间 surface 变化可能短暂报错，立即重建播放器会造成卡顿/黑屏。
    if (!mounted || _isInPip || _playerErrorRetryCount >= 2) return;
    _playerErrorRetryCount++;
    final url = _currentPlayUrl;
    if (url.isEmpty) return;
    appLog('播放运行时错误，降级重试($_playerErrorRetryCount): $description');
    _lastInitializedUrl = null;
    _initializePlayer(
      url,
      rawUrl: _currentRawUrl,
      headers: _currentHeaders,
      customSeekSeconds: _videoPlayerController?.value.position.inSeconds ?? 0,
    );
  }

  void _showSourceSwitchSheet() {
    if (_playFromList.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('暂无可用线路')));
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        return SafeArea(
          child: Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E212B) : Colors.white,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '切换线路',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF111827),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: List.generate(_playFromList.length, (i) {
                    final selected = i == _currentPlayFromIndex;
                    final name = _playFromList[i].toString();
                    return ChoiceChip(
                      label: Text(name),
                      selected: selected,
                      onSelected: (_) {
                        Navigator.of(ctx).pop();
                        _switchPlaySource(i);
                      },
                    );
                  }),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _switchPlaySource(int index) async {
    if (index < 0 || index >= _playFromList.length) return;
    if (index == _currentPlayFromIndex) return;
    final episodes = (index < _playUrlsList.length)
        ? _playUrlsList[index]
        : const <Map<String, String>>[];
    if (episodes.isEmpty) return;
    final nextEpisode = _currentEpisodeIndex.clamp(0, episodes.length - 1);
    final rawUrl = episodes[nextEpisode]['url'] ?? '';
    if (rawUrl.isEmpty) return;

    setState(() {
      _currentPlayFromIndex = index;
      _currentEpisodeIndex = nextEpisode;
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final result = await _resolvePlayUrl(rawUrl, _playFromList[index]);
      final realUrl = result['url'] as String;
      final headers = (result['headers'] as Map<String, String>?) ?? {};
      await _initializePlayer(
        realUrl,
        rawUrl: result['rawUrl'] ?? rawUrl,
        episodeIndex: nextEpisode,
        playFromIndex: index,
        headers: headers,
      );
      _syncPlayerLoadingFlag();
    } catch (e) {
      appLog('切换线路失败: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = '切换线路失败';
        });
      }
    }
  }

  /// `_initializePlayer` 可能提前 return（URL 未变化、或初始化已在进行），
  /// 调用方已设置 `_isLoading = true` 后不会再被重置；这里兜底清空，
  /// 避免页面永远停留在“正在加载”。
  void _syncPlayerLoadingFlag() {
    if (!mounted || !_isPlayerInitializing && _isLoading) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  /// 用户主动点击播放时调用：解析当前选中集数并初始化播放器。
  Future<void> _startPlayback() async {
    if (_isPlayerInitializing) return;
    if (_videoPlayerController != null &&
        _videoPlayerController!.value.isInitialized) {
      _togglePlay();
      return;
    }
    if (_playFromList.isEmpty || _playUrlsList.isEmpty) {
      _parsePlaySources();
      _parsePlayerList();
    }
    if (_playFromList.isEmpty || _playUrlsList.isEmpty) return;
    final playFromIndex = _currentPlayFromIndex.clamp(
      0,
      _playFromList.length - 1,
    );
    final episodes = _playUrlsList[playFromIndex];
    if (episodes.isEmpty) return;
    final episodeIndex = _currentEpisodeIndex.clamp(0, episodes.length - 1);
    final rawUrl = episodes[episodeIndex]['url'] ?? '';
    if (rawUrl.isEmpty) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final result = await _resolvePlayUrl(
        rawUrl,
        _playFromList[playFromIndex],
      );
      final realUrl = result['url'] as String;
      final headers = (result['headers'] as Map<String, String>?) ?? {};
      await _initializePlayer(
        realUrl,
        rawUrl: result['rawUrl'] ?? rawUrl,
        episodeIndex: episodeIndex,
        playFromIndex: playFromIndex,
        headers: headers,
      );
      _syncPlayerLoadingFlag();
    } catch (e) {
      appLog('启动播放失败: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = '播放地址解析失败';
        });
      }
    }
  }

  /// 初始化播放器
  Future<void> _initializePlayer(
    String url, {
    String? rawUrl,
    int? episodeIndex,
    int? playFromIndex,
    int? customSeekSeconds,
    Map<String, String>? headers,
  }) async {
    // 防止重复初始化同一个URL；出错后的“重试”必须允许再次初始化同一地址
    if (_isPlayerInitializing ||
        (url == _lastInitializedUrl && _errorMessage == null)) {
      appLog('播放器正在初始化或URL未改变，跳过');
      return;
    }

    // 如果当前有正在进行的初始化，等待它完成（带超时，避免永久阻塞）
    if (_playerInitializationCompleter != null &&
        !_playerInitializationCompleter!.isCompleted) {
      appLog('等待上一个播放器初始化完成...');
      await _playerInitializationCompleter!.future.timeout(
        const Duration(seconds: 180),
        onTimeout: () => false,
      );
    }

    // 切换视频/播放源时重置运行时重试计数；同一地址的降级重试不重置。
    if (url != _currentPlayUrl) {
      _playerErrorRetryCount = 0;
    }

    // 创建新的Completer
    _playerInitializationCompleter = Completer<bool>();

    if (!mounted) {
      _playerInitializationCompleter!.complete(false);
      return;
    }

    setState(() {
      _isPlayerInitializing = true;
      _isLoading = true;
      _errorMessage = null;
      _currentPlayUrl = url;
      _lastInitializedUrl = url;
      _currentRawUrl = rawUrl ?? url;
      _currentHeaders = headers ?? const <String, String>{};
    });

    // 已投屏时换集/换线路自动把新地址推送给同一台设备。
    final castDevice = _activeCastDevice;
    if (castDevice != null && url != _lastCastUrl) {
      unawaited(_castToDevice(castDevice, showMessage: false));
    }

    // 释放旧的播放器资源
    await _disposeAllPlayers();

    appLog('开始初始化播放器: $url');

    try {
      // 检查是否为HTML页面
      if (_isHtmlPage(url)) {
        throw Exception('URL是HTML页面，无法直接播放');
      }

      // 播放内核使用 media_kit。源站拒绝 Referer/Cookie 或 URL 含未编码字符
      // 时，依次尝试多种候选组合，任一成功即可播放，避免直接黑屏。
      final candidates = _buildPlayerCandidates(url, headers, rawUrl: rawUrl);
      Object? lastError;
      MediaKitVideoController? selectedController;

      Future<MediaKitVideoController?> tryCandidate(
        String candidateUrl,
        Map<String, String> candidateHeaders, {
        String? forcedFormat,
      }) async {
        if (_isHtmlPage(candidateUrl)) {
          lastError = Exception('URL是HTML页面，无法直接播放');
          return null;
        }
        final formatHint = forcedFormat == null ? '' : '，强制格式 $forcedFormat';
        appLog('初始化播放器url: $candidateUrl$formatHint');
        appLog('初始化播放器headers: $candidateHeaders');
        final controller = MediaKitVideoController(tvMode: false);
        try {
          await controller.open(
            candidateUrl,
            headers: candidateHeaders,
            forcedFormat: forcedFormat,
          );
          if (!mounted) {
            await controller.disposeSafely();
            _playerInitializationCompleter!.complete(false);
            return null;
          }
          return controller;
        } catch (e) {
          appLog('播放器候选地址初始化失败: $e');
          lastError = e;
          await controller.disposeSafely();
          return null;
        }
      }

      String? selectedUrl;
      Map<String, String>? selectedHeaders;

      // 第一轮：降低 libmpv 探测分数后按请求头组合逐个尝试。
      for (final candidate in candidates) {
        final candidateUrl = candidate['url'] as String;
        final candidateHeaders = Map<String, String>.from(
          candidate['headers'] as Map<String, String>,
        );
        final controller = await tryCandidate(candidateUrl, candidateHeaders);
        if (!mounted) return;
        if (controller != null) {
          selectedController = controller;
          selectedUrl = candidateUrl;
          selectedHeaders = candidateHeaders;
          lastError = null;
          break;
        }
      }

      // 第二轮：仅在明确知道封装格式时强制 demuxer。无扩展名的 CDN 直链
      // 不做猜测，避免把正常 MP4/HLS 强制成错误格式。
      if (selectedController == null) {
        for (final candidate in candidates) {
          final candidateUrl = candidate['url'] as String;
          final forcedFormat = _guessLavfFormat(candidateUrl);
          if (forcedFormat == null) continue;
          final candidateHeaders = Map<String, String>.from(
            candidate['headers'] as Map<String, String>,
          );
          final controller = await tryCandidate(
            candidateUrl,
            candidateHeaders,
            forcedFormat: forcedFormat,
          );
          if (!mounted) return;
          if (controller != null) {
            selectedController = controller;
            selectedUrl = candidateUrl;
            selectedHeaders = candidateHeaders;
            lastError = null;
            break;
          }
        }
      }

      if (selectedController == null) {
        throw lastError ?? Exception('播放器初始化失败');
      }
      // 记录实际播放成功的地址/请求头，供一起看/投屏/重试复用，避免复用失败候选。
      if (selectedUrl != null && selectedUrl.isNotEmpty) {
        _currentPlayUrl = selectedUrl;
        _lastInitializedUrl = selectedUrl;
      }
      if (selectedHeaders != null) {
        _currentHeaders = selectedHeaders;
      }
      // 详情页解析成功后将直链临时缓存到 Redis，创建一起看房间时可直接复用。
      if (_currentPlayUrl.trim().isNotEmpty) {
        final cacheRaw = (rawUrl ?? _currentRawUrl ?? '').trim();
        final cacheEp = episodeIndex ?? _currentEpisodeIndex;
        final cacheSrc = playFromIndex ?? _currentPlayFromIndex;
        MobileApi.instance
            .setWatchResolvedPlayCache(
              vodId: widget.vodId,
              sourceIndex: cacheSrc,
              episodeIndex: cacheEp,
              rawUrl: cacheRaw,
              url: _currentPlayUrl,
            )
            .catchError((_) {});
      }
      selectedController.addListener(_onVideoPositionChanged);
      _videoPlayerController = selectedController;
      _videoAspectRatio = selectedController.value.aspectRatio;
      _videoFit = BoxFit.contain;
      appLog('播放器初始化成功');
      _startProgressUpdateTimer();

      if (!mounted) {
        _playerInitializationCompleter!.complete(false);
        return;
      }

      setState(() {
        _isPlayerInitializing = false;
        _isLoading = false;
        _isPlaying = true;
        _videoProgress = 0.0;
        _videoStarted = false;
        _danmakuRunning = false;
      });
      if (!isDesktopPlatform) {
        try {
          WakelockPlus.enable();
        } catch (_) {}
      }

      // 重置弹幕状态
      if (_danmakuController != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _danmakuController != null) {
            _danmakuController!.pause();
            _danmakuController!.clear();
          }
        });
      }
      _danmakuItems = [];

      // 获取弹幕数据（按视频 + 剧集从后台弹幕管理加载）
      _fetchDanmaku(
        widget.vodId,
        episodeIndex: episodeIndex ?? _currentEpisodeIndex,
      );

      // ========== 优化历史记录跳转体验 ==========
      int? targetSeconds;
      // 只在首次播放时用入口参数或历史
      if (_isFirstPlay) {
        if (_initPositionSeconds != null) {
          targetSeconds = _initPositionSeconds;
        } else {
          // 查本地历史（当前视频、当前集）
          final list = UserStore().watchHistory
              .where(
                (item) =>
                    item.videoId == (widget.vodId.toString()) &&
                    (episodeIndex != null
                        ? item.episodeIndex == episodeIndex
                        : true),
              )
              .toList();
          if (list.isNotEmpty) {
            targetSeconds = list.first.positionSeconds;
          } else {
            targetSeconds = 0;
          }
        }
        _isFirstPlay = false;
      } else if (customSeekSeconds != null) {
        targetSeconds = customSeekSeconds;
      } else if (episodeIndex != null) {
        // 切集时查找该集的历史
        final list = UserStore().watchHistory
            .where(
              (item) =>
                  item.videoId == (widget.vodId.toString()) &&
                  item.episodeIndex == episodeIndex,
            )
            .toList();
        if (list.isNotEmpty) {
          targetSeconds = list.first.positionSeconds;
        } else {
          targetSeconds = 0;
        }
      } else {
        targetSeconds = 0;
      }
      if (targetSeconds != null &&
          _videoPlayerController != null &&
          _videoPlayerController!.value.isInitialized) {
        await _videoPlayerController!.seekTo(Duration(seconds: targetSeconds));
      }
      await _videoPlayerController?.play();
      if (mounted) setState(() => _isPlaying = true);
      // ========== END ==========

      // 标记初始化成功
      _playerInitializationCompleter!.complete(true);
    } catch (e) {
      appLog('播放器初始化失败: $e');
      if (mounted) {
        setState(() {
          _errorMessage = '播放器初始化失败: ${e.toString()}';
          _isPlayerInitializing = false;
          _isLoading = false;
        });
      }
      // 标记初始化失败
      _playerInitializationCompleter!.complete(false);
    } finally {
      // 兜底：任何提前 return/异常路径都必须完成 completer，
      // 否则后续 _initializePlayer 会永久阻塞在等待上一个初始化。
      if (!_playerInitializationCompleter!.isCompleted) {
        _playerInitializationCompleter!.complete(false);
      }
    }
  }

  /// 视频位置变化监听
  void _onVideoPositionChanged() {
    if (!mounted ||
        _videoPlayerController == null ||
        !_videoPlayerController!.value.isInitialized) {
      return;
    }

    // ExoPlayer 的 Source error 可能在 initialize() 成功之后才异步回调，
    // 这里捕获并降级重试，避免停留在黑屏。
    if (_videoPlayerController!.value.hasError) {
      _handlePlaybackRuntimeError(
        _videoPlayerController!.value.errorDescription ?? '未知播放错误',
      );
      return;
    }

    // 片头/片尾跳过（按当前影片ID生效）
    _applyIntroSkipIfNeeded();
    _applyOutroSkipIfNeeded();

    // 定时关闭（播完当前视频）
    if (_sleepTimerMode == 'end') {
      final dur = _videoPlayerController!.value.duration;
      final pos = _videoPlayerController!.value.position;
      if (dur.inSeconds > 0 &&
          pos.inSeconds > 0 &&
          (dur - pos).inSeconds <= 1) {
        _videoPlayerController?.pause();
        if (mounted) {
          setState(() {
            _isPlaying = false;
            _cancelSleepTimer();
          });
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('定时关闭：视频已结束')));
        }
        return;
      }
    }

    // media_kit 的视频参数可能在 open() 之后才更新，自动模式下同步画面比例。
    if (_aspectRatioMode == AspectRatioMode.auto) {
      final ratio = _videoPlayerController!.value.aspectRatio;
      if (ratio > 0 && (ratio - _videoAspectRatio).abs() > 0.01) {
        _videoAspectRatio = ratio;
      }
    }

    final bool isPlaying = _videoPlayerController!.value.isPlaying;
    final bool isVideoLoaded =
        _videoPlayerController!.value.duration.inMilliseconds > 0;

    // 检测播放状态变化
    if (isPlaying != _isPlaying) {
      appLog('视频播放状态变化: [32m${isPlaying ? "播放" : "暂停"}[0m');
      setState(() {
        _isPlaying = isPlaying;
      });

      // 如果暂停播放，重置弹幕发送状态，已完成
      if (!isPlaying) {
        appLog('视频暂停，暂停弹幕发送');
        _danmakuController?.pause();
        _danmakuRunning = false;
      } else if (isVideoLoaded) {
        appLog('视频播放，恢复弹幕发送');
        _danmakuController?.resume();
        _danmakuRunning = true;
      }
    }

    // ===== 自动切换下一集（无感切换） =====
    final position = _videoPlayerController!.value.position;
    final duration = _videoPlayerController!.value.duration;
    if (_autoPlayNextEpisode &&
        !_isSwitchingEpisode &&
        duration.inMilliseconds > 0 &&
        (position.inMilliseconds >= duration.inMilliseconds - 500) && // 容差0.5秒
        _currentPlayFromIndex < _playUrlsList.length &&
        _currentEpisodeIndex + 1 <
            _playUrlsList[_currentPlayFromIndex].length) {
      _switchEpisode(_currentEpisodeIndex + 1);
    }
    // ===== END =====
  }

  /// 切换播放源
  Future<void> _switchPlayFrom(int index) async {
    if (_isSwitchingPlayFrom ||
        index == _currentPlayFromIndex ||
        index >= _playFromList.length) {
      return;
    }

    setState(() {
      _isSwitchingPlayFrom = true;
      _currentPlayFromIndex = index;
      _currentEpisodeIndex = 0; // 切换播放源后默认从第一集开始
      _isLoading = true;
      _errorMessage = null;
    });

    // 清空弹幕
    _danmakuController?.clear();
    _danmakuItems = [];

    try {
      if (_playUrlsList.length > index && _playUrlsList[index].isNotEmpty) {
        final String url = _playUrlsList[index][0]['url'] ?? '';
        if (url.isNotEmpty) {
          try {
            // 尝试解析URL
            final result = await _resolvePlayUrl(url, _playFromList[index]);
            final realUrl = result['url'] as String;
            final headers = (result['headers'] as Map<String, String>?) ?? {};
            await _initializePlayer(
              realUrl,
              rawUrl: result['rawUrl'] ?? url,
              headers: headers,
              playFromIndex: index,
              episodeIndex: 0,
            );
          } catch (e) {
            appLog('初始化播放器失败: $e');
            if (mounted) {
              setState(() {
                _errorMessage = '播放地址解析失败';
                _isLoading = false;
              });
            }
          }
        }
      }
    } catch (e) {
      appLog('切换播放源失败: $e');
      if (mounted) {
        setState(() {
          _errorMessage = '切换播放源失败: ${e.toString()}';
          _isLoading = false;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSwitchingPlayFrom = false;
        });
      }
      _syncPlayerLoadingFlag();
    }
  }

  /// 切换集数
  Future<void> _switchEpisode(int index) async {
    if (_isSwitchingEpisode ||
        _currentPlayFromIndex >= _playUrlsList.length ||
        index >= _playUrlsList[_currentPlayFromIndex].length ||
        index == _currentEpisodeIndex) {
      return;
    }
    final int token = ++_switchEpisodeToken;
    _isSwitchingEpisode = true;
    _danmakuController?.clear();
    _danmakuItems = [];
    try {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
      final String rawUrl =
          _playUrlsList[_currentPlayFromIndex][index]['url'] ?? '';
      final String episodeName =
          _playUrlsList[_currentPlayFromIndex][index]['name'] ?? '';
      // 优先本地
      String? localPath = _downloadedEpisodes[episodeName];
      if (localPath != null && localPath.isNotEmpty) {
        appLog('使用本地已下载: $localPath');
        await _initializePlayer(
          localPath,
          rawUrl: localPath,
          episodeIndex: index,
          playFromIndex: _currentPlayFromIndex,
        );
        setState(() {
          _currentEpisodeIndex = index;
          _isLoading = false;
        });
        return;
      }
      // ...原有网络逻辑...
      if (_preResolvedNextIndex == index &&
          _preResolvedNextUrl != null &&
          _preResolvedNextUrl!.isNotEmpty) {
        int? seekSeconds;
        final list = UserStore().watchHistory
            .where(
              (item) =>
                  item.videoId == (widget.vodId.toString()) &&
                  item.episodeIndex == index,
            )
            .toList();
        if (list.isNotEmpty) {
          seekSeconds = list.first.positionSeconds;
        }
        await _initializePlayer(
          _preResolvedNextUrl!,
          rawUrl: _preResolvedNextRawUrl ?? rawUrl,
          headers: _preResolvedNextHeaders,
          episodeIndex: index,
          playFromIndex: _currentPlayFromIndex,
          customSeekSeconds: seekSeconds,
        );
      } else if (rawUrl.isNotEmpty) {
        try {
          if (token != _switchEpisodeToken || !mounted) return;
          final result = await _resolvePlayUrl(
            rawUrl,
            _playFromList[_currentPlayFromIndex],
          );
          final realUrl = result['url'] as String;
          final headers = (result['headers'] as Map<String, String>?) ?? {};
          if (token != _switchEpisodeToken || !mounted) return;
          int? seekSeconds;
          final list = UserStore().watchHistory
              .where(
                (item) =>
                    item.videoId == (widget.vodId.toString()) &&
                    item.episodeIndex == index,
              )
              .toList();
          if (list.isNotEmpty) {
            seekSeconds = list.first.positionSeconds;
          }
          await _initializePlayer(
            realUrl,
            rawUrl: result['rawUrl'] ?? rawUrl,
            episodeIndex: index,
            playFromIndex: _currentPlayFromIndex,
            customSeekSeconds: seekSeconds,
            headers: headers,
          );
        } catch (e) {
          appLog('初始化播放器失败: $e');
          if (token != _switchEpisodeToken || !mounted) return;
          setState(() {
            _errorMessage = '播放地址解析失败';
          });
        }
      }
      if (_preResolvedNextIndex == index) {
        _preResolvedNextUrl = null;
        _preResolvedNextRawUrl = null;
        _preResolvedNextHeaders = const <String, String>{};
        _preResolvedNextIndex = null;
      }
      if (mounted && token == _switchEpisodeToken) {
        setState(() {
          _currentEpisodeIndex = index;
          _isLoading = false;
        });
        _saveWatchHistory();
      }
    } catch (e) {
      appLog('切换集数失败: $e');
      if (mounted && token == _switchEpisodeToken) {
        setState(() {
          _isLoading = false;
          _errorMessage = '切换集数失败: ${e.toString()}';
        });
      }
    } finally {
      if (token == _switchEpisodeToken) {
        _isSwitchingEpisode = false;
      }
    }
  }

  /// 获取评论（分页，默认不在进详情页自动加载）
  Future<void> _fetchComments({bool loadMore = false}) async {
    if (!mounted) return;
    if (loadMore) {
      if (_loadingMoreComments || !_commentHasMore) return;
      setState(() => _loadingMoreComments = true);
    } else {
      setState(() {
        _isLoadingComments = true;
        _commentErrorMessage = null;
        _commentPage = 1;
        _commentHasMore = false;
      });
    }
    try {
      final pageNum = loadMore ? _commentPage + 1 : 1;
      final page = await MobileApi.instance.fetchComments(
        widget.vodId,
        page: pageNum,
        limit: 20,
      );
      if (!mounted) return;
      final items = page.items
          .map(
            (item) => <String, dynamic>{
              'comment_id': item.id,
              'comment_name': item.name,
              'comment_content': item.content,
              'comment_time': item.time,
              'comment_up': item.likes,
              'comment_score': item.score,
              'user_portrait': item.avatar,
              'user_id': item.userId,
            },
          )
          .toList();
      setState(() {
        _commentList = loadMore ? [..._commentList, ...items] : items;
        _commentTotal = page.total;
        _commentPage = page.page;
        _commentHasMore = page.hasMore;
        _isLoadingComments = false;
        _loadingMoreComments = false;
      });
    } catch (e) {
      appLog('获取评论列表异常: $e');
      if (!mounted) return;
      setState(() {
        if (!loadMore) _commentErrorMessage = '获取评论失败: ${e.toString()}';
        _isLoadingComments = false;
        _loadingMoreComments = false;
      });
    }
  }

  /// 获取弹幕数据（对接后台「基础-弹幕管理」）
  Future<void> _fetchDanmaku(int vodId, {int episodeIndex = 0}) async {
    if (!_danmakuEnabled || !mounted) return;
    setState(() {
      _isLoadingDanmaku = true;
      _danmakuErrorMessage = null;
    });

    try {
      final result = await _apiManager.getDanmaku(
        vodId,
        episodeIndex: episodeIndex,
      );
      final rawList = result is Map
          ? (result['list'] ?? result['data'])
          : result;
      if (rawList is! List) throw Exception('弹幕数据格式错误');

      final parsedItems = <Map<String, dynamic>>[];
      for (final item in rawList) {
        if (item is! Map) continue;
        final content = (item['content'] ?? item['text'] ?? '').toString();
        if (content.isEmpty) continue;

        final double time = item['time'] is num
            ? (item['time'] as num).toDouble()
            : double.tryParse(item['time']?.toString() ?? '') ?? 0.0;
        final String position = (item['position'] ?? item['type'] ?? 'scroll')
            .toString();
        final DanmakuItemType type = position == 'bottom'
            ? DanmakuItemType.bottom
            : position == 'top'
            ? DanmakuItemType.top
            : DanmakuItemType.scroll;
        final colorStr = (item['color'] ?? '#FFFFFF').toString();

        parsedItems.add({
          'time': time,
          'type': type,
          'color': colorStr,
          'parsedColor': _convertDanmakuColor(colorStr),
          'text': content,
          'sent': false,
        });
      }

      if (!mounted) return;
      setState(() {
        _isLoadingDanmaku = false;
        _danmakuItems = parsedItems;
      });
    } catch (e) {
      appLog('获取弹幕失败: $e');
      if (mounted) {
        setState(() {
          _danmakuErrorMessage = '获取弹幕失败: ${e.toString()}';
          _isLoadingDanmaku = false;
        });
      }
    }
  }

  // 添加弹幕到控制器
  void _addDanmaku(
    String text,
    Color color, {
    DanmakuItemType type = DanmakuItemType.scroll,
  }) {
    if (_danmakuController == null || !mounted) return;

    try {
      _danmakuController!.addDanmaku(
        DanmakuContentItem(text, color: color, type: type),
      );
    } catch (e) {
      appLog('添加弹幕失败: $e');
    }
  }

  // 在视频播放位置变化时处理弹幕显示1
  void _handleDanmakuDisplay(Duration position) {
    if (!_danmakuEnabled ||
        _danmakuItems.isEmpty ||
        _danmakuController == null ||
        !_videoPlayerController!.value.isPlaying) {
      return;
    }

    final double currentTime = position.inMilliseconds / 1000.0;

    for (var item in _danmakuItems) {
      if (!(item['sent'] ?? false)) {
        final double itemTime = item['time'] as double;
        // 使用较小的容差范围，确保弹幕显示更精确
        final double tolerance = 0.3;

        if (itemTime <= currentTime + tolerance &&
            itemTime >= currentTime - tolerance) {
          _addDanmaku(
            item['text'],
            item['parsedColor'] ?? Colors.white,
            type: item['type'] ?? DanmakuItemType.scroll,
          );
          item['sent'] = true;
        }
      }
    }
  }

  // 解析弹幕颜色
  Color _convertDanmakuColor(String colorStr) {
    try {
      if (colorStr.startsWith('#')) {
        String hexColor = colorStr.substring(1);
        if (hexColor.length == 6) {
          return Color(int.parse('0xFF$hexColor'));
        }
      }
    } catch (e) {
      appLog('解析颜色失败: $colorStr, $e');
    }
    return Colors.white; // 默认白色
  }

  // 在视频播放状态变化时同步弹幕控制器状态
  void _syncDanmakuControllerState() {
    if (_danmakuController == null) {
      appLog('弹幕控制器未初始化');
      return;
    }

    if (_videoPlayerController != null &&
        _videoPlayerController!.value.isPlaying) {
      if (!_danmakuRunning) {
        appLog('视频播放中，恢复弹幕控制器');
        _danmakuController!.resume();
        _danmakuRunning = true;
      }
    } else {
      if (_danmakuRunning) {
        appLog('视频已暂停，暂停弹幕控制器');
        _danmakuController!.pause();
        _danmakuRunning = false;
      }
    }
  }

  /// 显示控制层（临时）
  void _showControlsTemporarily() {
    if (!mounted) return;

    _controlsTimer?.cancel();
    _controlsTimer = Timer(Duration(seconds: 3), () {
      if (mounted && _showControls) {
        setState(() {
          _showControls = false;
        });
      }
    });
  }

  /// 横屏专用：右侧弹出选集弹窗
  void _showLandscapeEpisodePopup() {
    showGeneralDialog(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      barrierLabel: "关闭",
      transitionDuration: Duration(milliseconds: 250),
      transitionBuilder: (context, anim1, anim2, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: Offset(1, 0),
            end: Offset(0, 0),
          ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOut)),
          child: child,
        );
      },
      pageBuilder: (context, anim1, anim2) {
        final double popupWidth = MediaQuery.of(context).size.width * 0.45;
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(24),
                bottomLeft: Radius.circular(24),
              ),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  width: popupWidth,
                  height: double.infinity,
                  color: Colors.black.withValues(alpha: 0.7),
                  child: Column(
                    children: [
                      // 标题（无关闭按钮）
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 20,
                          right: 8,
                          top: 18,
                          bottom: 8,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '视频选集',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      // 全屏选集只展示剧集，不展示播放源。
                      const SizedBox(height: 8),
                      // 选集列表
                      Expanded(
                        child: Container(
                          padding: EdgeInsets.all(16),
                          child: _currentPlayFromIndex < _playUrlsList.length
                              ? GridView.builder(
                                  gridDelegate:
                                      SliverGridDelegateWithFixedCrossAxisCount(
                                        crossAxisCount: Responsive.gridCount(
                                          context,
                                        ),
                                        childAspectRatio: 2.5,
                                        crossAxisSpacing: 12,
                                        mainAxisSpacing: 12,
                                      ),
                                  itemCount:
                                      _playUrlsList[_currentPlayFromIndex]
                                          .length,
                                  itemBuilder: (context, index) {
                                    final episode =
                                        _playUrlsList[_currentPlayFromIndex][index];
                                    final isSelected =
                                        _currentEpisodeIndex == index;
                                    return OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: isSelected
                                            ? _primaryColor
                                            : Colors.white10,
                                        side: BorderSide(
                                          color: isSelected
                                              ? _primaryColor
                                              : Colors.white24,
                                          width: 2,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        minimumSize: Size(0, 40),
                                        padding: EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 0,
                                        ),
                                      ),
                                      onPressed: () {
                                        Navigator.of(context).pop();
                                        if (_currentEpisodeIndex != index) {
                                          _switchEpisode(index);
                                        }
                                      },
                                      child: Text(
                                        episode['name'] ?? '第${index + 1}集',
                                        style: TextStyle(
                                          color: isSelected
                                              ? Colors.white
                                              : Colors.white70,
                                          fontWeight: isSelected
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          fontSize: 16,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    );
                                  },
                                )
                              : Center(
                                  child: Text(
                                    '无可用剧集',
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 修改选集弹窗调用逻辑：横屏用右侧弹窗，竖屏用原有弹窗
  void _showPlaySourcePopup() {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    if (isLandscape) {
      _showLandscapeEpisodePopup();
    } else {
      // 原有竖屏弹窗逻辑
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (context) {
          return StatefulBuilder(
            builder: (context, setState) {
              return Container(
                height: MediaQuery.of(context).size.height * 0.7,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(16),
                    topRight: Radius.circular(16),
                  ),
                ),
                child: Column(
                  children: [
                    // 标题栏
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '选择播放源和剧集',
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              AppIcons.close,
                              color: Colors.white,
                              size: 20,
                            ),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                    Divider(color: Colors.grey.withValues(alpha: 0.3)),

                    // 播放源选择1
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        children: [
                          Text(
                            '播放源:',
                            style: TextStyle(color: Colors.black, fontSize: 16),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: List.generate(
                                  _playFromList.length,
                                  (index) => Padding(
                                    padding: const EdgeInsets.only(right: 10),
                                    child: GestureDetector(
                                      onTap: () {
                                        setState(() {
                                          _currentPlayFromIndex = index;
                                        });
                                      },
                                      child: Container(
                                        width: 70,
                                        alignment: Alignment.center,
                                        padding: EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _currentPlayFromIndex == index
                                              ? _primaryColor
                                              : Colors.grey[200],
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Text(
                                          _playFromList[index],
                                          style: TextStyle(
                                            color:
                                                _currentPlayFromIndex == index
                                                ? Colors.white
                                                : Colors.black87,
                                            fontWeight: FontWeight.w500,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 16),

                    // 排序控制
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '剧集列表:',
                            style: TextStyle(color: Colors.black, fontSize: 16),
                          ),
                          Row(
                            children: [
                              Text(
                                '排序:',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontSize: 14,
                                ),
                              ),
                              SizedBox(width: 8),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.grey.withValues(
                                    alpha: 0.3,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                ),
                                onPressed: () {
                                  setState(() {
                                    _isReverseSort = !_isReverseSort;
                                  });
                                },
                                child: Row(
                                  children: [
                                    Text(
                                      _isReverseSort ? '倒序' : '正序',
                                      style: TextStyle(
                                        color: Colors.black,
                                        fontSize: 14,
                                      ),
                                    ),
                                    Icon(
                                      _isReverseSort
                                          ? AppIcons.arrowDown
                                          : AppIcons.arrowUp,
                                      color: Colors.black,
                                      size: 14,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    SizedBox(height: 8),

                    // 剧集列表
                    Expanded(
                      child: _currentPlayFromIndex < _playUrlsList.length
                          ? GridView.builder(
                              padding: EdgeInsets.all(16),
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: Responsive.gridCount(
                                      context,
                                      compact: 5,
                                      itemWidth: 150,
                                    ),
                                    childAspectRatio: 1.5,
                                    crossAxisSpacing: 8,
                                    mainAxisSpacing: 8,
                                  ),
                              itemCount:
                                  _playUrlsList[_currentPlayFromIndex].length,
                              itemBuilder: (context, index) {
                                final actualIndex = _isReverseSort
                                    ? _playUrlsList[_currentPlayFromIndex]
                                              .length -
                                          1 -
                                          index
                                    : index;
                                final episode =
                                    _playUrlsList[_currentPlayFromIndex][actualIndex];
                                final isSelected =
                                    _currentEpisodeIndex == actualIndex;

                                return ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: isSelected
                                        ? _primaryColor
                                        : Colors.grey.withValues(alpha: 0.3),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(context);
                                    if (_currentEpisodeIndex != actualIndex) {
                                      this.setState(() {
                                        _currentEpisodeIndex = actualIndex;
                                      });
                                      _switchEpisode(actualIndex);
                                    }
                                  },
                                  child: Text(
                                    episode['name'] ?? '第${actualIndex + 1}集',
                                    style: TextStyle(
                                      color: isSelected
                                          ? Colors.white
                                          : Colors.black87,
                                      fontSize: 13,
                                      fontWeight: isSelected
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                );
                              },
                            )
                          : Center(
                              child: Text(
                                '无可用剧集',
                                style: TextStyle(color: Colors.black),
                              ),
                            ),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    }
  }

  /// 横屏专用：右侧弹出倍速选择弹窗
  void _showLandscapeSpeedPopup() {
    showGeneralDialog(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      barrierLabel: "关闭",
      transitionDuration: Duration(milliseconds: 250),
      transitionBuilder: (context, anim1, anim2, child) {
        return SlideTransition(
          position: Tween<Offset>(
            begin: Offset(1, 0),
            end: Offset(0, 0),
          ).animate(CurvedAnimation(parent: anim1, curve: Curves.easeOut)),
          child: child,
        );
      },
      pageBuilder: (context, anim1, anim2) {
        final double popupWidth = MediaQuery.of(context).size.width * 3 / 16;
        final double popupHeight = MediaQuery.of(context).size.height;
        return Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(24),
                bottomLeft: Radius.circular(24),
              ),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  width: popupWidth,
                  height: popupHeight,
                  color: Colors.black.withValues(alpha: 0.7),
                  child: Column(
                    children: [
                      // 标题（无关闭按钮）
                      Padding(
                        padding: const EdgeInsets.only(
                          left: 20,
                          right: 8,
                          top: 18,
                          bottom: 8,
                        ),
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '视频倍速',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      // 倍速选项
                      Expanded(
                        child: ListView.builder(
                          padding: EdgeInsets.symmetric(
                            vertical: 16,
                            horizontal: 16,
                          ),
                          itemCount: _speedOptions.length,
                          itemBuilder: (context, index) {
                            final speed = _speedOptions[index];
                            final isSelected = _playbackSpeed == speed;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 16.0),
                              child: OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: isSelected
                                      ? _primaryColor
                                      : Colors.white10,
                                  side: BorderSide(
                                    color: isSelected
                                        ? _primaryColor
                                        : Colors.white24,
                                    width: 2,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  minimumSize: Size(0, 40),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 0,
                                  ),
                                ),
                                onPressed: () {
                                  Navigator.of(context).pop();
                                  if (_videoPlayerController != null &&
                                      _videoPlayerController!
                                          .value
                                          .isInitialized) {
                                    _videoPlayerController!.setPlaybackSpeed(
                                      speed,
                                    );
                                    setState(() {
                                      _playbackSpeed = speed;
                                      // 同步弹幕速度
                                      _danmakuDuration =
                                          _danmakuDurationOrigin / speed;
                                      _updateDanmakuOption(
                                        duration: _danmakuDuration,
                                      );
                                    });
                                  }
                                },
                                child: Text(
                                  '${speed}x',
                                  style: TextStyle(
                                    color: isSelected
                                        ? Colors.white
                                        : Colors.white70,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// 显示播放速度选择弹窗
  void _showPlaybackSpeedPopup() {
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    if (isLandscape) {
      _showLandscapeSpeedPopup();
    } else {
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (context) {
          return Container(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.9),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(16),
                topRight: Radius.circular(16),
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    '播放速度',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Divider(color: Colors.grey.withValues(alpha: 0.3)),
                Wrap(
                  spacing: 8.0,
                  runSpacing: 8.0,
                  alignment: WrapAlignment.center,
                  children: _speedOptions.map((speed) {
                    final isSelected = _playbackSpeed == speed;
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4.0),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isSelected
                              ? _primaryColor
                              : Colors.grey.withValues(alpha: 0.3),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(context);
                          if (_videoPlayerController != null &&
                              _videoPlayerController!.value.isInitialized) {
                            _videoPlayerController!.setPlaybackSpeed(speed);
                            setState(() {
                              _playbackSpeed = speed;
                              // 同步弹幕速度
                              _danmakuDuration = _danmakuDurationOrigin / speed;
                              _updateDanmakuOption(duration: _danmakuDuration);
                            });
                          }
                        },
                        child: Text(
                          '${speed}x',
                          style: TextStyle(color: Colors.white),
                        ),
                      ),
                    );
                  }).toList(),
                ),
                SizedBox(height: 16),
              ],
            ),
          );
        },
      );
    }
  }

  /// 切换弹幕开关（同时控制弹幕控制器和发送入口）
  void _toggleDanmaku() {
    final enabled = !_danmakuEnabled;
    setState(() => _danmakuEnabled = enabled);
    if (enabled) {
      _danmakuController?.resume();
      _danmakuRunning = true;
    } else {
      _danmakuController?.pause();
      _danmakuController?.clear();
      _danmakuRunning = false;
      _danmakuInputController.clear();
      FocusScope.of(context).unfocus();
    }
  }

  /// 发送弹幕（入库到后台弹幕管理，同时本地即时上屏）
  Future<void> _sendDanmaku(String text) async {
    final content = text.trim();
    if (content.isEmpty) return;
    if (!_danmakuEnabled) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先打开弹幕开关')));
      return;
    }
    if (_danmakuController == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('弹幕尚未加载，请稍后再试')));
      return;
    }
    try {
      await _apiManager.addDanmaku(
        vodId: widget.vodId,
        episodeIndex: _currentEpisodeIndex,
        content: content,
        time: _currentVideoPosition / 1000.0,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('弹幕发送失败: $e')));
      return;
    }
    if (!mounted) return;
    _addDanmaku(content, Colors.white);
    _danmakuInputController.clear();
    FocusScope.of(context).unfocus();
  }

  /// 竖屏点击“发送弹幕”弹出输入框
  Future<void> _showDanmakuInputDialog() async {
    if (!_danmakuEnabled) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先打开弹幕开关')));
      return;
    }
    _danmakuInputController.clear();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('发送弹幕'),
        content: TextField(
          controller: _danmakuInputController,
          autofocus: true,
          maxLines: 1,
          decoration: const InputDecoration(
            hintText: '输入弹幕内容',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) {
            _sendDanmaku(value);
            Navigator.of(ctx).pop();
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () {
              _sendDanmaku(_danmakuInputController.text);
              Navigator.of(ctx).pop();
            },
            child: const Text('发送'),
          ),
        ],
      ),
    );
  }

  void _shareVideo() {
    final raw = _apiManager.baseUrl.trim();
    final domain = Uri.tryParse(raw)?.origin ?? raw;
    Clipboard.setData(ClipboardData(text: domain));
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('链接已复制')));
    _reportTaskProgress('share_vod');
  }

  /// 弹出创建房间输入框。房间名可修改，密码允许为空。
  Future<void> _showCreateWatchRoomDialog() async {
    final user = UserStore().user;
    if (user == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先登录后再使用一起看')));
      return;
    }
    if (_isCreatingWatchRoom) return;

    final displayName = user.nickname.isNotEmpty
        ? user.nickname
        : user.username;
    final nameController = TextEditingController(text: '$displayName的一起看');
    final passwordController = TextEditingController();

    final result = await context.showSafeDialog<Map<String, String>>(
      builder: (ctx) => AlertDialog(
        title: const Text('创建一起看房间'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(
                labelText: '房间名称',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: passwordController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: '房间密码（可不填）',
                helperText: '留空则创建公开房间',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () {
              final name = nameController.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(ctx)
                    .showSnackBar(const SnackBar(content: Text('请输入房间名称')));
                return;
              }
              Navigator.of(ctx).pop(<String, String>{
                'roomName': name,
                'password': passwordController.text,
              });
            },
            child: const Text('创建'),
          ),
        ],
      ),
    );

    nameController.dispose();
    passwordController.dispose();
    if (!mounted || result == null) return;

    await _startWatchTogether(
      roomName: result['roomName'] ?? '$displayName的一起看',
      password: result['password'] ?? '',
    );
  }

  /// 从当前影片开启一起看：创建房间并复用已解析的播放地址。
  Future<void> _startWatchTogether({
    required String roomName,
    String password = '',
  }) async {
    if (_isCreatingWatchRoom) return;
    final legacyUser = UserStore().user;
    final sessionUser = Session.instance.user;
    if (legacyUser == null && sessionUser == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先登录后再使用一起看')));
      return;
    }

    final vodName =
        _videoDetail?['vod_name']?.toString() ?? '影片 ${widget.vodId}';
    final displayName =
        (legacyUser?.nickname.isNotEmpty == true
                ? legacyUser!.nickname
                : legacyUser?.username.isNotEmpty == true
                ? legacyUser!.username
                : sessionUser?.nickname.isNotEmpty == true
                ? sessionUser!.nickname
                : sessionUser?.username ?? '')
            .trim();
    final resolvedUserId =
        int.tryParse(legacyUser?.userId ?? '') ?? sessionUser?.id ?? 0;

    setState(() => _isCreatingWatchRoom = true);
    try {
      String? safePlayUrl = _currentPlayUrl.trim();
      if (safePlayUrl.isEmpty) {
        safePlayUrl = null;
      } else {
        // 仅过滤明显非法的 HTML/空串，保留 http/https/本地代理地址，避免创建房间时丢失可播放地址
        final looksInvalid =
            safePlayUrl.contains('<') ||
            safePlayUrl.contains('>') ||
            safePlayUrl.toLowerCase() == 'null';
        if (looksInvalid) safePlayUrl = null;
      }
      String currentRawUrl = (_currentRawUrl ?? '').trim();
      if (currentRawUrl.isEmpty &&
          _playUrlsList.isNotEmpty &&
          _currentPlayFromIndex < _playUrlsList.length) {
        final eps = _playUrlsList[_currentPlayFromIndex];
        if (_currentEpisodeIndex >= 0 && _currentEpisodeIndex < eps.length) {
          currentRawUrl = (eps[_currentEpisodeIndex]['url'] ?? '').trim();
        }
      }
      // 播放后创建房间：优先复用内存直链；缺失时从 Redis 缓存取回（详情页播放成功已写入）。
      if (safePlayUrl == null) {
        final cached = await MobileApi.instance.getWatchResolvedPlayCache(
          vodId: widget.vodId,
          sourceIndex: _currentPlayFromIndex,
          episodeIndex: _currentEpisodeIndex,
          rawUrl: currentRawUrl,
        );
        if (cached != null && cached.trim().isNotEmpty) {
          safePlayUrl = cached.trim();
        }
      }

      final info = await _apiManager.createAndJoinWatchRoom(
        roomName: roomName,
        vodId: widget.vodId,
        vodName: vodName,
        userName: displayName.isNotEmpty ? displayName : '用户$resolvedUserId',
        password: password,
        userId: resolvedUserId,
        // 复用详情页已解析的直链，其他人进房无需再次解析
        playUrl: safePlayUrl,
        episodeIndex: _currentEpisodeIndex,
        sourceIndex: _currentPlayFromIndex,
        rawUrl: currentRawUrl,
      );
      if (!mounted) return;

      // 把当前实际播放成功的请求头带给房间播放器（优先），避免复用失败候选导致播放失败。
      final headers = <String, String>{..._currentHeaders};
      if (_playFromList.isNotEmpty &&
          _currentPlayFromIndex < _playFromList.length) {
        final referer =
            _playerMap[_playFromList[_currentPlayFromIndex]]?['referer']
                ?.toString() ??
            '';
        // 仅在没有更具体的 Referer 时补充来源配置
        if (referer.isNotEmpty && !headers.containsKey('Referer')) {
          headers['Referer'] = referer;
        }
      }
      // 房间页有自己的播放器，先暂停详情页播放器避免双音轨。
      final wasPlaying = _videoPlayerController?.value.isPlaying ?? false;
      if (wasPlaying) {
        _videoPlayerController?.pause();
        if (mounted) setState(() => _isPlaying = false);
      }
      final route = MaterialPageRoute<void>(
        builder: (_) => WatchRoomPage(
          roomId: int.tryParse(info['room_id']?.toString() ?? '') ?? 0,
          roomName: info['room_name']?.toString() ?? roomName,
          wsUrl: info['ws_url']?.toString(),
          tcpPort: int.tryParse(info['tcp_port']?.toString() ?? '') ?? 0,
          password: password,
          vodId: widget.vodId,
          vodName: vodName,
          // 播放中创建房间时直接复用已解析地址，不重复解析
          playUrl: safePlayUrl,
          headers: headers.isNotEmpty ? headers : null,
          initialSourceIndex: _currentPlayFromIndex,
          initialEpisodeIndex: _currentEpisodeIndex,
        ),
      );
      if (mounted) {
        // 直接 push：避免导航防抖误拦截导致“创建成功但不进房间”
        await Navigator.of(context).push(route);
      }
      // 从房间返回后通知列表页刷新，保证刚创建的房间可见。
      notifyWatchRoomChanged();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('开启一起看失败: $e')));
    } finally {
      if (mounted) {
        setState(() => _isCreatingWatchRoom = false);
      }
    }
  }

  /// 浏览当前影片的公开一起看房间。
  void _browseWatchRooms() {
    final vodName = _videoDetail?['vod_name']?.toString() ?? '';
    context.pushSafe(
      MaterialPageRoute(
        builder: (_) =>
            WatchTogetherPage(vodId: widget.vodId, vodName: vodName),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showInitialLoading = false; // 进入详情页不阻塞加载
    return PopScope(
      canPop: !_isFullScreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _isFullScreen) _toggleFullScreen();
      },
      child: _isFullScreen
          ? Scaffold(
              backgroundColor: Colors.black,
              resizeToAvoidBottomInset: false,
              body: SafeArea(child: _buildStackedVideoPlayer()),
            )
          : Scaffold(
              backgroundColor: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF1A1C24)
                  : const Color(0xFFF8F9FC),
              resizeToAvoidBottomInset: false,
              body: SafeArea(
                bottom: false,
                child: showInitialLoading
                    ? Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(AppIcons.back),
                                  onPressed: () =>
                                      Navigator.of(context).maybePop(),
                                ),
                                const SizedBox(width: 4),
                                const Expanded(
                                  child: Text(
                                    '视频详情',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Expanded(
                            child: Center(child: AppLoadingGif(size: 56)),
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          SizedBox(
                            key: _pipVideoKey,
                            height: _playerHeight,
                            width: double.infinity,
                            child: _buildStackedVideoPlayer(),
                          ),
                          Expanded(child: _buildContent()),
                        ],
                      ),
              ),
            ),
    );
  }

  // 新增：重构后的视频播放器区域（Stack+Positioned）
}
