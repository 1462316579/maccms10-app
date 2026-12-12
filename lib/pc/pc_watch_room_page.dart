import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../mobile/core/api/api_client.dart';
import '../mobile/core/api/mobile_api.dart';
import '../mobile/core/models/json_utils.dart';
import '../mobile/core/session.dart';
import '../mobile/reference/page/models/mediakit_video_controller.dart';
import 'pc_play_resolver.dart';
import 'pc_theme.dart';
import 'pc_window_controls.dart';

class PcWatchRoomPage extends StatefulWidget {
  const PcWatchRoomPage({
    super.key,
    required this.roomId,
    required this.roomName,
    this.wsUrl,
    this.password = '',
    this.vodId,
    this.vodName = '',
    this.playUrl,
    this.headers,
  });

  final int roomId;
  final String roomName;
  final String? wsUrl;
  final String password;
  final int? vodId;
  final String vodName;
  final String? playUrl;
  final Map<String, String>? headers;

  @override
  State<PcWatchRoomPage> createState() => _PcWatchRoomPageState();
}

class _PcWatchRoomPageState extends State<PcWatchRoomPage> {
  final MobileApi _api = MobileApi.instance;
  late final PcPlayResolver _resolver = PcPlayResolver(_api);

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  Timer? _pingTimer;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  bool _disposed = false;
  bool _welcomeReceived = false;

  final TextEditingController _messageController = TextEditingController();
  final ScrollController _chatScroll = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  int _onlineCount = 0;
  String _status = '连接中...';
  int _lastSyncSeq = 0;

  MediaKitVideoController? _playerController;
  String? _playerError;
  Duration _lastPlayerPosition = Duration.zero;
  bool _lastPlaying = false;
  bool _applyingRemoteSync = false;
  DateTime? _remoteSyncUntil;

  @override
  void initState() {
    super.initState();
    _connect();
    _preparePlayer();
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _pingTimer?.cancel();
    _reconnectTimer?.cancel();
    _closeChannel();
    _playerController?.removeListener(_onPlayerUpdate);
    _playerController?.disposeSafely();
    _messageController.dispose();
    _chatScroll.dispose();
    super.dispose();
  }

  void _closeChannel() {
    final channel = _channel;
    _channel = null;
    if (channel == null) return;
    try {
      channel.sink.close();
    } catch (_) {}
  }

  String _buildWsUrl() {
    final user = Session.instance.user;
    final token = Session.instance.token ?? '';
    final userName = user?.nickname.trim().isNotEmpty == true
        ? user!.nickname.trim()
        : (user?.username ?? '');
    final wsUrl = widget.wsUrl;
    if (wsUrl != null && wsUrl.isNotEmpty) {
      final uri = Uri.parse(wsUrl);
      final params = <String, String>{...uri.queryParameters};
      params['room_id'] = widget.roomId.toString();
      params['token'] = token;
      if (userName.isNotEmpty) params['user_name'] = userName;
      if (widget.password.isNotEmpty) params['password'] = widget.password;
      return uri.replace(queryParameters: params).toString();
    }

    final base = Uri.parse(ApiClient.instance.baseUrl);
    final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
    var basePath = base.path.replaceFirst(RegExp(r'/api\.php/?$'), '');
    basePath = basePath.replaceAll(RegExp(r'/+$'), '');
    return Uri(
      scheme: wsScheme,
      host: base.host,
      port: base.hasPort ? base.port : null,
      path: '$basePath/v1/watch/ws',
      queryParameters: <String, String>{
        'room_id': widget.roomId.toString(),
        'token': token,
        if (userName.isNotEmpty) 'user_name': userName,
        if (widget.password.isNotEmpty) 'password': widget.password,
      },
    ).toString();
  }

  void _connect() {
    if (_disposed) return;
    _subscription?.cancel();
    _closeChannel();
    _pingTimer?.cancel();

    final token = Session.instance.token ?? '';
    if (token.isEmpty) {
      if (mounted) setState(() => _status = '请先登录');
      return;
    }

    if (mounted) {
      setState(() => _status = _reconnectAttempts > 0 ? '重连中...' : '连接中...');
    }

    try {
      final channel = WebSocketChannel.connect(Uri.parse(_buildWsUrl()));
      _channel = channel;
      _subscription = channel.stream.listen(
        _onMessage,
        onError: (error) {
          if (_disposed) return;
          if (mounted) setState(() => _status = '连接失败: $error');
          _scheduleReconnect();
        },
        onDone: () {
          if (_disposed) return;
          _scheduleReconnect();
        },
      );
    } catch (e) {
      if (mounted) setState(() => _status = '连接失败: $e');
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectTimer != null) return;
    _reconnectAttempts++;
    if (_reconnectAttempts > 8) {
      if (mounted) setState(() => _status = '连接已断开，请重新进入房间');
      return;
    }
    final seconds = (_reconnectAttempts > 5 ? 10 : 2 * _reconnectAttempts)
        .clamp(2, 10);
    if (mounted) setState(() => _status = '连接已断开，$seconds秒后重连');
    _reconnectTimer = Timer(Duration(seconds: seconds), () {
      _reconnectTimer = null;
      _connect();
    });
  }

  void _startPing() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      _send('ping', const <String, dynamic>{});
    });
  }

  void _onMessage(dynamic raw) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(raw.toString()) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final type = data['type']?.toString() ?? '';
    switch (type) {
      case 'welcome':
        _reconnectAttempts = 0;
        _welcomeReceived = true;
        _startPing();
        setState(() => _status = '已连接');
        _appendSystem('已进入房间 ${widget.roomName}');
        break;
      case 'online_count':
        final count = asInt(data['online_count']);
        setState(() => _onlineCount = count);
        if (count <= 0) _appendSystem('房间人数为 0');
        break;
      case 'chat':
        setState(() {
          _messages.add({
            'user': asString(data['user_name'], '匿名'),
            'text': asString(data['message']),
            'mine':
                asString(data['user_id']) ==
                (Session.instance.user?.id.toString() ?? ''),
          });
        });
        _scrollChatToBottom();
        break;
      case 'sync':
        final seq = asInt(data['seq']);
        if (seq > 0 && seq <= _lastSyncSeq) break;
        if (seq > 0) _lastSyncSeq = seq;
        final action = asString(data['action']);
        final seconds = double.tryParse(asString(data['time'])) ?? 0.0;
        _appendSystem('${asString(data['user_name'], '成员')} 同步了播放 ($action)');
        _applyRemoteSync(action, seconds);
        break;
      case 'snapshot':
        final seq = asInt(data['seq']);
        if (seq > 0 && seq <= _lastSyncSeq) break;
        if (seq > 0) _lastSyncSeq = seq;
        final action = asString(data['action']);
        final seconds = double.tryParse(asString(data['time'])) ?? 0.0;
        if (action.isNotEmpty) {
          _appendSystem('已同步房间播放进度');
          _applyRemoteSync(action, seconds);
        }
        break;
      case 'user_join':
        _appendSystem('${asString(data['user_name'], '成员')} 加入了房间');
        break;
      case 'user_leave':
        _appendSystem('${asString(data['user_name'], '成员')} 离开了房间');
        break;
      case 'pong':
        break;
      default:
        if (!_welcomeReceived) _appendSystem(raw.toString());
    }
  }

  void _appendSystem(String text) {
    if (!mounted) return;
    setState(() {
      _messages.add({
        'user': '系统',
        'text': text,
        'mine': false,
        'system': true,
      });
    });
    _scrollChatToBottom();
  }

  void _scrollChatToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_chatScroll.hasClients) return;
      _chatScroll.animateTo(
        _chatScroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  void _send(String type, Map<String, dynamic> payload) {
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(jsonEncode(<String, dynamic>{'type': type, ...payload}));
    } catch (_) {}
  }

  void _sendChat() {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;
    _send('chat', {'message': text});
    _messageController.clear();
  }

  Future<void> _preparePlayer() async {
    final playUrl = widget.playUrl;
    if (playUrl != null && playUrl.isNotEmpty) {
      await _initPlayer(playUrl, widget.headers);
      return;
    }
    final vodId = widget.vodId ?? 0;
    if (vodId <= 0) {
      if (mounted) setState(() => _playerError = '该房间未绑定影片');
      return;
    }
    try {
      final detail = await _api.fetchDetail(vodId);
      final sources = detail.playSources;
      String? rawUrl;
      String? parseUrl;
      String referer = '';
      bool needsParse = false;
      String playFromCode = '';
      for (final source in sources) {
        if (source.episodes.isNotEmpty) {
          rawUrl = source.episodes.first.url;
          parseUrl = source.parseUrl;
          referer = source.referer;
          needsParse = source.needsParse;
          playFromCode = source.code;
          break;
        }
      }
      if (rawUrl == null || rawUrl.isEmpty) throw Exception('该影片暂无可播放地址');
      // 按后端播放器解析状态对接：开启用解析接口，关闭直连。
      final needParse = needsParse;
      final resolved = await _resolver.resolve(
        rawUrl: rawUrl,
        playFromCode: playFromCode,
        sourceNeedsParse: needParse,
        customParseUrl: parseUrl,
        referer: referer,
      );
      final url = resolved.url.trim();
      if (url.isEmpty) {
        throw Exception('解析失败，没有可用的播放地址');
      }
      final headers = <String, String>{...resolved.headers};
      if (widget.headers != null) headers.addAll(widget.headers!);
      if (referer.isNotEmpty) headers.putIfAbsent('Referer', () => referer);
      await _initPlayer(url, headers);
    } catch (e) {
      if (mounted) setState(() => _playerError = '加载播放地址失败: $e');
    }
  }

  Future<void> _initPlayer(String url, Map<String, String>? headers) async {
    final requestHeaders = <String, String>{};
    if (headers != null) requestHeaders.addAll(headers);
    // PC 端使用默认配置（Linux/桌面不应强制 Android mediacodec 参数）。
    final controller = MediaKitVideoController();
    try {
      await controller.open(url, headers: requestHeaders);
    } catch (e) {
      await controller.disposeSafely();
      if (mounted) setState(() => _playerError = '播放器初始化失败: $e');
      return;
    }
    if (_disposed || !mounted) {
      await controller.disposeSafely();
      return;
    }
    controller.addListener(_onPlayerUpdate);
    setState(() {
      _playerController = controller;
      _playerError = null;
      _lastPlayerPosition = controller.value.position;
      _lastPlaying = controller.value.isPlaying;
    });
  }

  void _onPlayerUpdate() {
    final controller = _playerController;
    if (controller == null || !controller.value.isInitialized) return;
    final remoteUntil = _remoteSyncUntil;
    if (_applyingRemoteSync ||
        (remoteUntil != null && DateTime.now().isBefore(remoteUntil))) {
      return;
    }
    final value = controller.value;
    if (value.isPlaying != _lastPlaying) {
      _lastPlaying = value.isPlaying;
      _lastPlayerPosition = value.position;
      _send('sync', {
        'action': value.isPlaying ? 'play' : 'pause',
        'time': value.position.inSeconds.toDouble(),
      });
      return;
    }
    final delta =
        value.position.inMilliseconds - _lastPlayerPosition.inMilliseconds;
    if (delta.abs() >= 2500) {
      _lastPlayerPosition = value.position;
      _send('sync', {
        'action': 'seek',
        'time': value.position.inSeconds.toDouble(),
      });
    } else if (delta >= 0) {
      _lastPlayerPosition = value.position;
    }
  }

  Future<void> _applyRemoteSync(String action, double seconds) async {
    final controller = _playerController;
    if (controller == null || !controller.value.isInitialized) return;
    _applyingRemoteSync = true;
    _remoteSyncUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    try {
      if (action == 'seek') {
        await controller.seekTo(
          Duration(milliseconds: (seconds * 1000).round()),
        );
      } else if (action == 'play') {
        await controller.play();
      } else if (action == 'pause') {
        await controller.pause();
      }
      _lastPlayerPosition = controller.value.position;
      _lastPlaying = controller.value.isPlaying;
    } catch (_) {
    } finally {
      _applyingRemoteSync = false;
    }
  }

  void _sync(String action) {
    final controller = _playerController;
    final seconds = controller != null && controller.value.isInitialized
        ? controller.value.position.inSeconds.toDouble()
        : 0.0;
    _send('sync', {'action': action, 'time': seconds});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PcColors.bg,
      body: Column(
        children: [
          _RoomTopBar(
            roomName: widget.roomName,
            vodName: widget.vodName,
            status: _status,
            onlineCount: _onlineCount,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 3, child: _buildPlayerArea()),
                Container(width: 1, color: PcColors.line),
                SizedBox(width: 340, child: _buildChatArea()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayerArea() {
    final controller = _playerController;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (controller != null && _playerError == null)
            controller.buildView(fit: BoxFit.contain)
          else
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _playerError ?? '正在加载播放器...',
                  style: const TextStyle(color: Colors.white70),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 16,
            child: _WatchControls(controller: controller, onSync: _sync),
          ),
        ],
      ),
    );
  }

  Widget _buildChatArea() {
    return ColoredBox(
      color: PcColors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Text(
              '房间聊天',
              style: const TextStyle(
                color: PcColors.text,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              controller: _chatScroll,
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final system = msg['system'] == true;
                final mine = msg['mine'] == true;
                final user = msg['user']?.toString() ?? '';
                final text = msg['text']?.toString() ?? '';
                if (system) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: PcColors.textFaint,
                        fontSize: 12,
                      ),
                    ),
                  );
                }
                return Align(
                  alignment: mine
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    constraints: const BoxConstraints(maxWidth: 260),
                    decoration: BoxDecoration(
                      color: mine
                          ? PcColors.accent.withValues(alpha: 0.2)
                          : PcColors.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: PcColors.line),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          user,
                          style: const TextStyle(
                            color: PcColors.textFaint,
                            fontSize: 11,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          text,
                          style: const TextStyle(
                            color: PcColors.text,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _messageController,
                    style: const TextStyle(fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: '发条消息...',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _sendChat(),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(onPressed: _sendChat, child: const Text('发送')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoomTopBar extends StatelessWidget {
  const _RoomTopBar({
    required this.roomName,
    required this.vodName,
    required this.status,
    required this.onlineCount,
    required this.onBack,
  });

  final String roomName;
  final String vodName;
  final String status;
  final int onlineCount;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: PcColors.sidebar,
        border: Border(bottom: BorderSide(color: PcColors.line)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded, color: PcColors.text),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PcColors.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  [
                    if (vodName.isNotEmpty) vodName,
                    status,
                    '$onlineCount 人在线',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: PcColors.textFaint,
                    fontSize: 11.5,
                  ),
                ),
              ],
            ),
          ),
          const PcWindowControls(),
        ],
      ),
    );
  }
}

class _WatchControls extends StatelessWidget {
  const _WatchControls({required this.controller, required this.onSync});

  final MediaKitVideoController? controller;
  final void Function(String action) onSync;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return ValueListenableBuilder<PlayerValue>(
      valueListenable: c ?? ValueNotifier(const PlayerValue()),
      builder: (context, value, _) {
        final pos = value.position;
        final dur = value.duration;
        final maxMs = dur.inMilliseconds.toDouble();
        final posMs = pos.inMilliseconds
            .clamp(0, maxMs <= 0 ? 0 : maxMs)
            .toDouble();
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: c == null
                    ? null
                    : () {
                        if (value.isPlaying) {
                          c.pause();
                          onSync('pause');
                        } else {
                          c.play();
                          onSync('play');
                        }
                      },
                icon: Icon(
                  value.isPlaying
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                  color: Colors.white,
                ),
              ),
              Expanded(
                child: Slider(
                  value: maxMs > 0 ? posMs : 0,
                  max: maxMs > 0 ? maxMs : 1,
                  onChanged: c == null || maxMs <= 0
                      ? null
                      : (v) {
                          c.seekTo(Duration(milliseconds: v.round()));
                        },
                  onChangeEnd: c == null ? null : (v) => onSync('seek'),
                ),
              ),
              Text(
                '${_fmt(pos)} / ${_fmt(dur)}',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: '同步播放',
                onPressed: () => onSync(value.isPlaying ? 'play' : 'pause'),
                icon: const Icon(Icons.sync_rounded, color: Colors.white70),
              ),
            ],
          ),
        );
      },
    );
  }

  static String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (h > 0) return '$h:$m:$s';
    return '$m:$s';
  }
}
