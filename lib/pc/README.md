# PC 端（Windows / macOS / Linux）

Flutter 桌面端，对接 `maccms-go` APP 接口，复用 `lib/mobile/core` 的 API 客户端、模型、登录态与下载能力，采用暗色流媒体桌面布局。

## 当前状态

已实现 PC 主布局与核心流程：

- 入口 `lib/main.dart` 在 Windows/macOS/Linux 上调用 `lib/pc/pc_main.dart` → `runPcApp()`。
- `PcApp` 使用 `PcTheme.dark`，并保留 mobile 端字体 `AlibabaPuHuiTi`。
- `PcShell` 固定左侧侧边导航 + 顶部搜索/账户/窗口控制，右侧内容区独立 `Navigator`。

## 布局（对齐桌面流媒体参考）

- **左侧固定侧边栏** `pc_sidebar.dart`
  - 顶部 Logo（世界羽联）
  - 导航：首页 / 剧集 / 一起看 / 短剧 / 小说 / 漫画
  - 底部：设置 + 账户卡片（登录 / 已登录）
  - 选中项高亮色块 + 左侧 accent bar
- **顶部控制栏** `pc_shell.dart`
  - 搜索框（放大镜 + 输入 + 清空）
  - 用户头像 / 账户
  - 窗口控制：最小化 / 最大化恢复 / 关闭（`pc_window_controls.dart`）
  - 拖拽移动窗口、双击最大化（`PcDragRegion`）
- **首页** `pc_home_page.dart`
  - 顶部轮播 `Hero Banner`：高清背景、左侧标题/简介、底部渐变遮罩
  - 轮播下方顺序：剧集最新更新 → 短剧最新更新 → 小说最新更新 → 漫画最新更新
  - `/v1/classify` + `/v1/drama/list` + `/v1/novel/list` + `/v1/comic/list`
  - 剧集/短剧/小说/漫画独立页面顶部不显示轮播图
  - 主标题 + 副标题 + 元信息（评分/年份/地区/语言/更新状态）+ 剧情简介
  - 缩略图导航（横向小图，可切换）+ 自动轮播
  - “立即播放” / “查看详情”
  - “最近更新” 4 列 x 2 行卡片网格（响应式 3-6 列），右侧“换一换”
  - 卡片：竖版海报、角标、悬浮放大 + 阴影 + 播放按钮，底部标题/副标题
- **分类页** `pc_browse_page.dart`：剧集/短剧/小说/漫画，类型芯片 + 无限加载网格；剧集支持 `/v1/vod_extend_list` 与 `/v1/vod_extends` 的地区/年份/语言/类型/排序筛选；小说 `/v1/novel/*`、漫画 `/v1/comic/*`、短剧 `/v1/drama/*`
- **搜索页** `pc_search_page.dart`：关键词结果网格 + 分页
- **一起看页** `pc_watch_together_page.dart`：`/v1/watch/list`、`create`、`join`、`close`，房间搜索/创建/加入/关闭
- **视频详情页** `pc_detail_page.dart`：左侧视频播放区 + 右侧信息/选集侧边栏 + 底部控制栏；详情/讨论 Tab、8 列选集网格、播放线路、收藏、弹幕、窗口控制
- **播放页** `pc_player_page.dart`：VLC (`flutter_vlc_player`) 播放内核，自定义控制条、线路/选集、键盘快捷键、全屏

## 视觉样式

- **暗黑模式**：近黑背景 `PcColors.bg` + 深色侧栏 `PcColors.sidebar` + 深色卡片 `PcColors.surface`
- **对比度**：标题白、副标题灰、`PcColors.accent` 青蓝高亮
- **空间感**：卡片等距 `spacing`、圆角、阴影、悬浮效果
- **自定义窗口**：`window_manager` `TitleBarStyle.hidden` + 自绘控制按钮
- **设计 token** `pc_theme.dart`；通用组件 `pc_widgets.dart`

## 后端

- 默认 API：`AppConfig.defaultApiBase`（`http://154.37.212.194:2005/api`）
- 可用 `--dart-define=API_BASE_URL=https://host/api` 覆盖，或在设置页修改接口地址
- 复用 `MobileApi` / `ApiClient`，包括 `/v1/image` 图片代理、`/v1/parse` 播放地址解析
- 登录态 `Session` 持久化到 `SharedPreferences`

## 运行

```bash
flutter pub get
flutter run -d linux        # 或 windows / macos
```

PC 播放页键鼠适配：鼠标左键点击播放器 暂停/开始 · 鼠标滚轮在播放器上 音量加减 · 键盘 ↑/↓ 音量加减 · 键盘 ←/→ 快退/快进；空格 播放/暂停 · N/P 下一集/上一集 · F 全屏 · Esc 退出全屏。
