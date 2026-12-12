import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';

/// 与页面自定义控件兼容的播放器状态（对齐原 video_player 字段）。
class PlayerValue {
  final bool isInitialized;
  final Duration position;
  final Duration duration;
  final bool isPlaying;
  final bool hasError;
  final String? errorDescription;
  final double aspectRatio;
  final double playbackSpeed;
  final double volume;
  final bool isBuffering;

  const PlayerValue({
    this.isInitialized = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.isPlaying = false,
    this.hasError = false,
    this.errorDescription,
    this.aspectRatio = 16 / 9,
    this.playbackSpeed = 1.0,
    this.volume = 100.0,
    this.isBuffering = false,
  });

  PlayerValue copyWith({
    bool? isInitialized,
    Duration? position,
    Duration? duration,
    bool? isPlaying,
    bool? hasError,
    String? errorDescription,
    bool clearErrorDescription = false,
    double? aspectRatio,
    double? playbackSpeed,
    double? volume,
    bool? isBuffering,
  }) {
    return PlayerValue(
      isInitialized: isInitialized ?? this.isInitialized,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      isPlaying: isPlaying ?? this.isPlaying,
      hasError: hasError ?? this.hasError,
      errorDescription: clearErrorDescription
          ? null
          : (errorDescription ?? this.errorDescription),
      aspectRatio: aspectRatio ?? this.aspectRatio,
      playbackSpeed: playbackSpeed ?? this.playbackSpeed,
      volume: volume ?? this.volume,
      isBuffering: isBuffering ?? this.isBuffering,
    );
  }
}

/// 使用 flutter_vlc_player 作为播放内核的控制器。
/// 对外保持与原 MediaKitVideoController 相同的公开方法，减少页面改动。
class MediaKitVideoController extends ValueNotifier<PlayerValue> {
  MediaKitVideoController({bool tvMode = false, dynamic configuration})
    : super(const PlayerValue());

  VlcPlayerController? _vlc;
  String _currentUrl = '';
  bool _disposed = false;
  Future<void>? _disposeFuture;
  final StreamController<bool> _completedController =
      StreamController<bool>.broadcast();

  Stream<bool> get completedStream => _completedController.stream;
  String get currentUrl => _currentUrl;

  // 兼容旧代码访问（media_kit 特有对象不再暴露）
  dynamic get player => _vlc;
  dynamic get videoController => _vlc;

  Future<void> open(
    String url, {
    Map<String, String>? headers,
    String? forcedFormat,
    bool play = false,
  }) async {
    if (_disposed) return;
    _currentUrl = url;
    value = const PlayerValue(isBuffering: true);

    final old = _vlc;
    _vlc = null;
    if (old != null) {
      try {
        old.removeListener(_onVlcChanged);
        await old.stop();
        await old.dispose();
      } catch (_) {}
    }

    final httpOpts = <String>[];
    final ua = headers?['User-Agent'] ?? headers?['user-agent'];
    final ref = headers?['Referer'] ?? headers?['referer'];
    if (ua != null && ua.isNotEmpty) httpOpts.add(':http-user-agent=$ua');
    if (ref != null && ref.isNotEmpty) httpOpts.add(':http-referrer=$ref');
    final options = VlcPlayerOptions(
      http: httpOpts.isEmpty ? null : VlcHttpOptions(httpOpts),
    );

    final controller = VlcPlayerController.network(
      url,
      hwAcc: HwAcc.auto,
      autoPlay: play,
      options: options,
    );
    _vlc = controller;
    controller.addListener(_onVlcChanged);

    // 等待初始化/首帧信息
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (!_disposed && DateTime.now().isBefore(deadline)) {
      final v = controller.value;
      if (v.hasError) {
        throw Exception(v.errorDescription ?? 'VLC 打开失败 ($_currentUrl)');
      }
      final ready =
          v.isInitialized ||
          (v.duration > Duration.zero) ||
          (v.size.width > 0 && v.size.height > 0);
      if (ready) {
        _syncFromVlc();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (_disposed) return;
    // 超时也同步一次，让上层可决定后续重试
    _syncFromVlc();
    if (!value.isInitialized && !value.hasError) {
      // 仍未拿到轨道信息，标记初始化以便上层可播放尝试；由后续监听更新。
      value = value.copyWith(isInitialized: true);
    }
  }

  void _onVlcChanged() {
    if (_disposed) return;
    _syncFromVlc();
    final v = _vlc?.value;
    if (v != null && v.isEnded && !_completedController.isClosed) {
      _completedController.add(true);
    }
  }

  void _syncFromVlc() {
    final v = _vlc?.value;
    if (v == null) return;
    final size = v.size;
    final ratio = (size.width > 0 && size.height > 0)
        ? size.width / size.height
        : value.aspectRatio;
    value = value.copyWith(
      isInitialized: v.isInitialized || v.duration > Duration.zero,
      position: v.position,
      duration: v.duration,
      isPlaying: v.isPlaying,
      hasError: v.hasError,
      errorDescription: v.errorDescription,
      clearErrorDescription: !v.hasError,
      aspectRatio: ratio,
      playbackSpeed: v.playbackSpeed,
      volume: (v.volume.toDouble()),
      isBuffering: v.isBuffering,
    );
  }

  Future<void> play() async {
    if (_disposed) return;
    await _vlc?.play();
  }

  Future<void> pause() async {
    if (_disposed) return;
    await _vlc?.pause();
  }

  Future<void> playOrPause() async {
    final v = _vlc;
    if (v == null || _disposed) return;
    if (v.value.isPlaying) {
      await v.pause();
    } else {
      await v.play();
    }
  }

  Future<void> seekTo(Duration position) async {
    if (_disposed) return;
    await _vlc?.seekTo(position);
    value = value.copyWith(position: position);
  }

  Future<void> setPlaybackSpeed(double speed) async {
    if (_disposed) return;
    await _vlc?.setPlaybackSpeed(speed);
    value = value.copyWith(playbackSpeed: speed);
  }

  Future<void> setVolume(double volume) async {
    if (_disposed) return;
    final clamped = volume.clamp(0, 100).toInt();
    await _vlc?.setVolume(clamped);
    value = value.copyWith(volume: clamped.toDouble());
  }

  /// 渲染视频画面。加载中/缓冲时显示 loading.gif。
  Widget buildView({BoxFit fit = BoxFit.contain, double? aspectRatio}) {
    var ratio = aspectRatio ?? value.aspectRatio;
    if (!ratio.isFinite || ratio <= 0) ratio = 16 / 9;
    final controller = _vlc;
    final loading = Center(
      child: Image.asset(
        'assets/image/loading.gif',
        width: 72,
        height: 72,
        fit: BoxFit.contain,
      ),
    );
    if (controller == null) {
      return AspectRatio(
        aspectRatio: ratio,
        child: Container(color: Colors.black, child: loading),
      );
    }
    return Stack(
      alignment: Alignment.center,
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: Colors.black,
          child: VlcPlayer(
            controller: controller,
            aspectRatio: ratio,
            placeholder: loading,
          ),
        ),
        if (!value.isInitialized || value.isBuffering)
          IgnorePointer(child: loading),
      ],
    );
  }

  Future<void> disposeSafely() {
    final existing = _disposeFuture;
    if (existing != null) return existing;
    final future = _disposeInternal();
    _disposeFuture = future;
    return future;
  }

  Future<void> _disposeInternal() async {
    if (_disposed) return;
    _disposed = true;
    final c = _vlc;
    _vlc = null;
    try {
      c?.removeListener(_onVlcChanged);
    } catch (_) {}
    try {
      await c?.stop();
    } catch (_) {}
    try {
      await c?.dispose();
    } catch (_) {}
    if (!_completedController.isClosed) {
      await _completedController.close();
    }
  }

  @override
  void dispose() {
    unawaited(disposeSafely());
    super.dispose();
  }
}
