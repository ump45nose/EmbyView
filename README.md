<p align="center">
  <img src="assets/icons/app_icon.png" width="96" alt="EmbyView">
</p>

<h1 align="center">EmbyView</h1>

EmbyView 把 Emby 片库、影片速览、原生播放和字幕查词放进同一个客户端。在海报墙选中《爱在午夜降临前》，空格速览，进入正片。在字幕里点到 before，读完词义，下一句对白接着来。

EmbyView brings your Emby library, Quick Look, native playback and subtitle lookup into one client. Pick Before Midnight from the wall, preview it and start the film. Select “before” in a subtitle, read the definition and carry on with the next line.


<p align="center">面向 macOS 的 Emby 客户端，基于 <a href="https://github.com/Moonfin-Client/Moonfin-Core">Moonfin 3.1.1</a>（GPL-3.0）构建。</p>

## 主要特性

- **桌面端重构界面**：首页焦点画报、自定义分区与媒体墙、合集与演职员页、Quick Look 快速预览、全局命令面板与自定义快捷键。
- **多地址与多用户隔离**：数据门面、本机索引与预解析缓存按「服务器 + 用户」隔离；单个服务器支持配置多个有序地址，连接失败自动顺次切换；凭据保存在系统钥匙串。
- **macOS 原生播放（AetherEngine）**：基于 fork 的 AetherEngine，支持硬件解码、无重开无缝切换字幕轨、Anime4K 实时画质增强与对比、片头片尾跳过，以及 115 直连地址预解析与续播。
- **NAS 同目录字幕与多源搜索**：客户端直接读写 NAS / 本地媒体同目录字幕，支持 ASSRT、OpenSubtitles、迅雷等字幕源检索与下载。
- **本机 AI 字幕与跟学**：内置 `whisper.cpp` 本机离线听写（模型首次使用时按需下载至 Application Support，不打进安装包），接入 OpenAI 兼容接口进行翻译与双语对齐；播放器支持双语跟学、查词、朗读与生词本。

## 架构说明

EmbyView 的新界面与服务全部独立位于 `lib/embyview/`（`ui/`、`data/`、`playback/`、`subtitles/`、`learning/`、`prefs/`、`contracts/`），Moonfin 上游源码保持原样，仅在路由入口与 macOS 播放宿主处接入，以便定期同步上游更新。

## 系统要求

- macOS 15.0+（Apple Silicon / ARM64）
- 从源码构建需 Flutter 3.47+（Dart 3.13+）、Xcode 与 CocoaPods

## 构建与安装

```bash
flutter pub get
scripts/embyview/build-macos.sh --source local
```

完整的 Release 候选包构建、目标机持久签名、双机安装、更新与回退流程见 [docs/embyview-macos-install.md](docs/embyview-macos-install.md)。

## 开源许可

本项目基于 [Moonfin 3.1.1](https://github.com/Moonfin-Client/Moonfin-Core)，遵循 [GPL-3.0](LICENSE) 许可证发布。
