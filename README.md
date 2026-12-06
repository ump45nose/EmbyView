<p align="center">
  <img src="assets/icons/app_icon.png" width="96" alt="EmbyView">
</p>

<h1 align="center">EmbyView</h1>

<p align="center">
  <b>Emby 要的，都在这里。</b><br>
  片库、速览、原生播放、画质增强、字幕生成与学外语，放进同一个跨端客户端。<br>
  <sub>Everything Emby, in one client — library, Quick Look, native playback, Anime4K, local AI subtitles &amp; language learning across screens.</sub>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS_15%2B_(Apple_Silicon)-%E5%8F%AF%E7%94%A8-2ea043?style=flat-square" alt="macOS 可用">
  <img src="https://img.shields.io/badge/Android_TV-%E9%A2%84%E8%A7%88-d9a441?style=flat-square" alt="Android TV 预览">
  <img src="https://img.shields.io/badge/Windows_%E5%AE%A2%E5%8E%85-%E5%BC%80%E5%8F%91%E4%B8%AD-d97757?style=flat-square" alt="Windows 客厅 开发中">
  <img src="https://img.shields.io/badge/Android_%E6%89%8B%E6%9C%BA-%E5%BC%80%E5%8F%91%E4%B8%AD-d97757?style=flat-square" alt="Android 手机 开发中">
</p>

<p align="center">
  <a href="#构建与安装">从源码构建（macOS）</a> ·
  <a href="docs/promo/embyview-promo.mp4">观看 60 秒完整宣传片</a> ·
  <a href="docs/embyview-macos-install.md">构建与安装指南</a> ·
  <a href="README.en.md">English</a><br>
  <sub>当前尚无公开 Release，macOS 15.0+（Apple Silicon）可从 <code>main</code> 从源码构建；基于 <a href="https://github.com/Moonfin-Client/Moonfin-Core">Moonfin 3.1.1</a>（GPL-3.0）</sub>
</p>

[![EmbyView 60 秒宣传片精华（点击观看完整带声视频）](docs/promo/embyview-highlight.gif)](docs/promo/embyview-promo.mp4)

## 四个瞬间

### 你的片库，像流媒体一样好逛

打开就是焦点画报与自定义分区，海报墙支持多维筛选、排序和 A–Z 索引，合集页与演职员作品页按真实观影动线串联。

在海报墙选中影片，按一下空格弹出 Quick Look 速览简介和画质信息，按回车直接开播；`⌘K` 全局命令面板随时跳片、切主题或切账号，影院深色与纸面浅色双主题随心切换。

![海报墙空格速览与回车开播](docs/promo/sec-library-quicklook.gif)

### 原生解码，动画还能实时拉到 4K

macOS 端由原生 AetherEngine 驱动，全程硬件解码，切换字幕轨不重开视频流，支持片头片尾跳过、章节缩略图拖动预览、断点续播与 115 直连预解析。

番剧库可自动开启 Anime4K 实时画质增强（支持前后对比），在 M1 Pro 上实测轻量档单帧耗时约 9 ms，可将 1080p 番剧实时放大到 4K 输出。

![macOS 原生播放器与 Anime4K 实时画质增强](docs/promo/sec-playback-anime4k.png)

### 没有字幕？本机现做一份，顺手把外语学了

客户端直接读写 NAS 或本地媒体同目录字幕，并内置迅雷、射手（ASSRT）、OpenSubtitles 与动画字幕组多源搜索下载。

遇到生肉，内置 `whisper.cpp` 在本机离线听写（模型首次使用时按需下载至 Application Support，不打进安装包），自动对齐时间轴并通过 OpenAI 兼容接口翻译成双语存回同目录。看片时开启双语跟学，在字幕里点词即可查义、朗读并收入生词本，支持导出 Anki 与 Markdown。

![字幕点词查义、双语跟学与生词本](docs/promo/sec-subtitles-learning.gif)

### 沙发、书桌、手上，都是同一个 EmbyView

macOS 桌面版已可用，Android TV 版也已合入 `main` 作为预览；客厅电脑和手机客户端正在各特性分支持续开发中，与桌面端共用 `lib/embyview/logic/` 下的页面与播放逻辑，确保不同屏幕上的浏览、续播与字幕体验保持一致：

| 端 | 状态 | 代码位置 | 定位与特点 |
| --- | --- | --- | --- |
| **macOS** | **可用**（从源码构建） | `main` | 桌面主力端：AetherEngine 原生播放、Quick Look、Anime4K、本机 `whisper.cpp` 听写、双语跟学与生词本导出 |
| **Android TV** | 预览（可从源码构建） | `main` | 遥控器四边播放器、大屏字号与双主题焦点、NAS 字幕与在线搜索、AI 字幕翻译、外语查词与生词本 |
| **Windows 客厅** | 开发中 / 预览 | `feat/windows-sofalud` | 共用 TV 大屏界面与手柄操作，支持作为 SOFALUD 影视宿主一键拉起与退出返回 |
| **Android 手机** | 开发中 / 预览 | `feat/android-phone` | 竖屏浏览与横屏播放，复用共享页面逻辑，规划离线原画下载、画中画与生词推至 AnkiDroid |

![EmbyView 四端真实界面一览](docs/promo/sec-cross-platform.png)

## 还有这些

| 能力 | 一句话 |
| --- | --- |
| 多服务器与多地址故障切换 | 单个服务器可配置多个有序地址（如内网 + Tailscale），连不上自动顺次切换 |
| 多用户与凭据隔离 | 数据门面、本机索引与预解析缓存按「服务器 + 用户」隔离，登录凭据保存在系统钥匙串 |
| 整季 AI 字幕队列与预算上限 | 剧集详情页可估算用量并排队生成整季字幕，支持设置每月翻译预算上限 |
| 自定义快捷键 | 播放、跳句、查词、遮罩、面板与全局命令快捷键均可在设置里自定义 |
| 沉浸氛围与剧照屏保 | 浏览页可选柔和背景音乐与剧照轮播屏保，影院 / 纸面 / 昼夜自动三档外观 |
| 清晰的上游隔离架构 | EmbyView 全部代码独立在 `lib/embyview/`，上游 Moonfin 保持原样以便持续同步更新 |

## 构建与安装

当前尚未发布公开预编译 Release，macOS 用户请从 `main` 分支从源码构建。

**系统要求**
- 运行环境：macOS 15.0+（Apple Silicon / ARM64）
- 源码构建：Flutter 3.47+（Dart 3.13+）、Xcode 与 CocoaPods

<details>
<summary>从源码构建与安装（macOS ARM64）</summary>

```bash
git clone https://github.com/ump45nose/EmbyView.git
cd EmbyView
flutter pub get
scripts/embyview/build-macos.sh --source local
```

构建脚本会在 `build/embyview-release/` 下生成 `EmbyView.app` 与归档包。完整的目标机持久代码签名、本机 / 远程双机安装、钥匙串授权连续性与一键回退流程，请参阅 [docs/embyview-macos-install.md](docs/embyview-macos-install.md)。

</details>

<details>
<summary>架构说明与上游关系</summary>

EmbyView 的全部新界面、共享逻辑与服务均独立位于 `lib/embyview/`：
- `ui/`（桌面端与 TV 界面）、`logic/`（跨端共享页面与播放逻辑）
- `data/`（Emby 数据门面与本机索引）、`playback/`（AetherEngine / 原生播放与 115 预解析）
- `subtitles/`（NAS 同目录读写、多源搜索、`whisper.cpp` 听写与 AI 翻译）
- `learning/`（ECDICT 词典、双语跟学、朗读与生词本）
- `prefs/`、`contracts/`（偏好设置、快捷键与模块契约）

上游 [Moonfin 3.1.1](https://github.com/Moonfin-Client/Moonfin-Core) 源码保持原样，仅在路由入口与 macOS 播放宿主处接入，以便定期同步上游更新。

</details>

## 隐私与安全

- 服务器密码、Token 与 API 密钥保存在系统钥匙串中，不写入明文配置。
- `whisper.cpp` 语音听写与 ECDICT 词典查询完全在本机离线完成；仅在主动触发在线字幕搜索或 AI 翻译时，向你配置的字幕源或 OpenAI 兼容接口发送片名或待译字幕文本。
- 完整隐私说明见 [PRIVACY_POLICY.md](PRIVACY_POLICY.md)。

## 参与贡献与开源许可

- 欢迎提交 Issue 与 PR，贡献规范见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 本项目基于 [Moonfin 3.1.1](https://github.com/Moonfin-Client/Moonfin-Core) 构建，遵循 [GPL-3.0](LICENSE) 许可证发布。
