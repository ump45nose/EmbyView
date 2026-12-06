# EmbyView 开发约定

EmbyView 是基于 Moonfin 3.1.1（GPL-3.0）的 Mac 优先 Emby 客户端。上游代码保留，EmbyView 的界面和服务写在独立目录，便于每 2–3 个月合并上游。构建、签名与双机安装见 [docs/embyview-macos-install.md](docs/embyview-macos-install.md)。

## 架构约束

- 新界面全部在 `lib/embyview/ui/`，新服务在 `lib/embyview/{data,playback,subtitles,prefs,contracts}/`。Moonfin 原界面不改；上游只在路由入口（`app_router.dart`、`lib/embyview/entry.dart`）、Mac 播放宿主和少数接入点有改动。
- 界面只经「界面数据门面」`lib/embyview/data/` 取数据，不直接调 Moonfin 仓库或 Emby 接口。封面取图规则、自定义分区查询只在门面里实现一次。
- 页面逻辑层：Mac、手机、TV 每端只写外观；「取哪些数据、按钮做什么、播完怎么刷新」每页写一份页面逻辑，放在 `lib/embyview/logic/`，三端共用。`lib/embyview/ui/` 下的页面（含 `tv/`、`phone/`）不直接调用数据门面（`EmbyViewData`、`WallListing`、`EmbyViewAccounts` 和 `lib/embyview/data/` 的实现），只读页面逻辑的状态、发操作。`test/embyview/architecture/page_logic_boundary_test.dart` 在 CI 里检查这一条；还没迁移的文件列在它的允许清单里，迁一页删一页，不往清单里加新文件。
- 门面、本机索引和预解析缓存按「服务器 + 用户」隔离；切换用户先结束播放会话再重建门面。服务器保存有序地址列表，连接失败按顺序换下一条，会话身份按 serverId / userId / token 校验，请求动态读当前地址，不因换地址重建界面。
- 播放用 fork 的 AetherEngine（跟上游正式版，加证书补丁和 Anime4K 对比）。一次播放一个播放会话对象，界面只发操作、订阅状态。切字幕轨不重开媒体；确需重开时先重新取 115 直连地址再回原位置。
- 字幕由客户端直接读写 NAS 上片子的同目录，Emby 识别只尽力。AI 字幕：本机 whisper.cpp 听写（模型首次使用时下载到 Application Support，不打进安装包），翻译走单一 OpenAI 兼容接口（地址、模型、密钥在设置里填）。
- 安卓电视端（`lib/embyview/ui/tv/`）：
  - **大屏画布、四档字号与双主题令牌**：固定 `1920×1080` 逻辑画布，统一用 `EvTvScale.type.{aux 28, body 32, label 36, title 48}` 与 `display(du)`（可见有效字号 `>= 28du`，由 `tv_font_floor_test.dart` 守护）；双主题经 `EvTvTokens` 取色（纸面主题落焦一律深墨底 `#141413` 浅字 `#FAF9F5`）。
  - **四边全屏直通播放器**：浮层状态唯一收敛于 `EvTvPlayerSurface` 与返回栈，各层经 `EvTvPlayerRegistry` 插槽挂载；视频始终全屏直通（零 `BackdropFilter` / `ImageFiltered`、片尾不缩窗），浮层用高不透明实底，字幕按打开的侧栏/弹层自动向空余侧居中让位。
  - **Sony Bravia 字体与双架构包**：① Bravia 系统 `NotoSansCJK` 行高约 `1.28×`，横向卡片轨道固定高度须比模拟器多留约 `24du` 余量；裸文本禁止 `U+25C0`/`U+25B6`（`◀`/`▶` 会触发 Bravia 彩色 Emoji 方块），纯文本三角箭头统一用 `U+25C4`/`U+25BA`（`◄`/`►`）或矢量图标；② 模拟器为 `arm64-v8a` 而 Sony X90L 等电视跑 32 位 `armeabi-v7a` 用户态，联调验收包统一加 `--target-platform android-arm,android-arm64`。
- 版本号是 EmbyView 自己的（从 1.0.0 起），构建号只增不减，保证升级安装不倒退；「基于 Moonfin 3.1.1」写在关于页。
- 仓库公开：个人服务器地址、网关地址、密钥都不进仓库，密钥存钥匙串，开发验证经运行时注入。

## 待办

- Emby 4.10.2 实测本地文件与 strm 的同目录字幕均无法通过条目通知、元数据刷新建立索引；继续由客户端直接读取 NAS，网页及电视端仍需单独解决。
