# EmbyView 开发约定

EmbyView 是基于 Moonfin 3.1.1（GPL-3.0）的 Mac 优先 Emby 客户端。上游代码保留，EmbyView 的界面和服务写在独立目录，便于每 2–3 个月合并上游。构建、签名与双机安装见 [docs/embyview-macos-install.md](docs/embyview-macos-install.md)。

## 架构约束

- 新界面全部在 `lib/embyview/ui/`，新服务在 `lib/embyview/{data,playback,subtitles,prefs,contracts}/`。Moonfin 原界面不改；上游只在路由入口（`app_router.dart`、`lib/embyview/entry.dart`）、Mac 播放宿主和少数接入点有改动。
- 界面只经「界面数据门面」`lib/embyview/data/` 取数据，不直接调 Moonfin 仓库或 Emby 接口。封面取图规则、自定义分区查询只在门面里实现一次。
- 页面逻辑层：Mac、手机、TV 每端只写外观；「取哪些数据、按钮做什么、播完怎么刷新」每页写一份页面逻辑，放在 `lib/embyview/logic/`，三端共用。`lib/embyview/ui/` 下的页面（含 `phone/`）不直接调用数据门面（`EmbyViewData`、`WallListing`、`EmbyViewAccounts` 和 `lib/embyview/data/` 的实现），只读页面逻辑的状态、发操作。数字和文字怎么写（剩余时间、片长、章节名）、列表按什么顺序排，也属于页面逻辑，各端只取结果；分区和首页顺序跟服务器走，不在代码里写死。`logic/`、`data/`、`contracts/` 不引用 `ui/`。`test/embyview/architecture/` 在 CI 里检查这几条；还没迁移的文件列在它的允许清单里，迁一页删一页，不往清单里加新文件。
- 门面、本机索引和预解析缓存按「服务器 + 用户」隔离；切换用户先结束播放会话再重建门面。服务器保存有序地址列表，连接失败按顺序换下一条，会话身份按 serverId / userId / token 校验，请求动态读当前地址，不因换地址重建界面。
- 播放用 fork 的 AetherEngine（跟上游正式版，加证书补丁和 Anime4K 对比）。一次播放一个播放会话对象，界面只发操作、订阅状态。切字幕轨不重开媒体；确需重开时先重新取 115 直连地址再回原位置。
- 字幕由客户端直接读写 NAS 上片子的同目录，Emby 识别只尽力。AI 字幕：本机 whisper.cpp 听写（模型首次使用时下载到 Application Support，不打进安装包），翻译走单一 OpenAI 兼容接口（地址、模型、密钥在设置里填）。
- 安卓电视端（共用界面大屏档 `EvSizeClass.big`）：
  - **大屏画布、四档字号与双主题**：以 `1920×1080` 为逻辑画布，经 `EvScale` 使用 aux 28、body 32、label 36、title 48 四档，可见有效字号不低于 28du；卡片跟着字一起放大，1920 宽下竖海报一排 5 张、横卡与剧集卡一排 3 张、海报墙 5 列，数值只写在 `EvScale` 的 `big*Rem`；共用大屏字号由 `test/embyview/ui/wall_page_test.dart`、`player_bar_a43_test.dart` 等测试覆盖。纸面主题落焦用深墨底 `#141413` 浅字 `#FAF9F5`。
  - **四边全屏直通播放器**：共用 `EvPlayerPage` 以 `transparentVideoSurface` 透出全屏视频；播放器零 `BackdropFilter` / `ImageFiltered`，片尾不缩窗，浮层用高不透明实底，字幕通过 `setSubtitleSafeInsets` 为侧栏和弹层让位。
  - **Sony Bravia 字体与双架构包**：Bravia 系统 `NotoSansCJK` 行高约 `1.28×`，横向卡片轨道固定高度须比模拟器多留约 `24du`；裸文本禁止 `◀` / `▶`，改用 `◄` / `►` 或矢量图标。模拟器为 `arm64-v8a`，Sony X90L 等电视为 32 位 `armeabi-v7a` 用户态，联调验收包统一加 `--target-platform android-arm,android-arm64`。
- 版本号是 EmbyView 自己的（从 1.0.0 起），构建号只增不减，保证升级安装不倒退；「基于 Moonfin 3.1.1」写在关于页。
- 仓库公开：个人服务器地址、网关地址、密钥都不进仓库，密钥存钥匙串，开发验证经运行时注入。

## 待办

- Emby 4.10.2 实测本地文件与 strm 的同目录字幕均无法通过条目通知、元数据刷新建立索引；继续由客户端直接读取 NAS，网页及电视端仍需单独解决。
