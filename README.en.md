<p align="center">
  <img src="assets/icons/app_icon.png" width="96" alt="EmbyView">
</p>

<h1 align="center">EmbyView</h1>

<p align="center">
  <b>Everything Emby, in one client.</b><br>
  Your library, Quick Look, native playback, Anime4K upscaling, local AI subtitles and language learning — unified across every screen.<br>
  <sub>Emby 要的，都在这里。</sub>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS_15%2B_(Apple_Silicon)-Available-2ea043?style=flat-square" alt="macOS Available">
  <img src="https://img.shields.io/badge/Android_TV-Preview-d9a441?style=flat-square" alt="Android TV Preview">
  <img src="https://img.shields.io/badge/Windows_Living_Room-In_Development-d97757?style=flat-square" alt="Windows Living Room In Development">
  <img src="https://img.shields.io/badge/Android_Phone-In_Development-d97757?style=flat-square" alt="Android Phone In Development">
</p>

<p align="center">
  <a href="#build--install">Build from Source (macOS)</a> ·
  <a href="docs/promo/embyview-promo.mp4">Watch 60s Promo Video</a> ·
  <a href="docs/embyview-macos-install.md">macOS Build &amp; Install Guide</a> ·
  <a href="README.md">简体中文</a><br>
  <sub>No public prebuilt Release yet — build for macOS 15.0+ (Apple Silicon) from <code>main</code>. Built on <a href="https://github.com/Moonfin-Client/Moonfin-Core">Moonfin 3.1.1</a> (GPL-3.0).</sub>
</p>

[![EmbyView 60-second promo highlight (click to watch full video with sound)](docs/promo/embyview-highlight.gif)](docs/promo/embyview-promo.mp4)

## Four Moments

### Your library, as good as streaming

Open straight into an editorial hero spotlight and custom zones. Browse poster walls with multi-dimensional filters, sorting, and A–Z rails, or jump across collections and cast filmographies effortlessly.

Hit `Space` on any poster to open Quick Look with synopsis and media info, then hit `Return` to start watching immediately. Press `⌘K` anywhere for the global command palette, and switch between dark **Cinema** and light **Paper** themes at any time.

![Poster wall Quick Look with Space and instant playback with Return](docs/promo/sec-library-quicklook.gif)

### Native playback, sharper with Anime4K

Powered by the native macOS **AetherEngine** with hardware decoding, seamless subtitle-track switching without reopening the stream, automatic intro/credits skipping, chapter scrub previews, resume sync, and 115 direct-link pre-resolution.

Anime libraries can enable real-time **Anime4K** upscaling with side-by-side comparison — measured at ~9 ms per frame in Light mode on Apple M1 Pro, upscaling 1080p anime cleanly to 4K in real time.

![Native macOS player and real-time Anime4K settings](docs/promo/sec-playback-anime4k.png)

### No subtitles? Make them on your Mac — and learn as you watch

Read and write subtitles directly next to your media files on NAS or local storage, or search and download across Thunder (Xunlei), ASSRT, OpenSubtitles, and anime fansub sources.

When no subtitle exists, built-in `whisper.cpp` transcribes audio offline on your Mac (models download on demand to Application Support rather than bloating the app bundle), aligns timing locally, and translates into bilingual tracks via any OpenAI-compatible endpoint. Tap any word in a subtitle to look up definitions, hear pronunciation, save to your vocabulary book, and export to Anki or Markdown.

![Subtitle word lookup, bilingual learning, and vocabulary book](docs/promo/sec-subtitles-learning.gif)

### Couch, desk or pocket — same EmbyView

macOS is available today on `main` via source build, and Android TV has landed on `main` as a preview. Windows living-room and Android phone clients are actively developed in feature branches, sharing page and playback logic under `lib/embyview/logic/` so your library, progress, and subtitle experience stay consistent across every screen:

| Platform | Status | Branch | Focus & Highlights |
| --- | --- | --- | --- |
| **macOS** | **Available** (build from source) | `main` | Desktop flagship: native AetherEngine, Quick Look, Anime4K, local `whisper.cpp` transcription, bilingual learning &amp; vocabulary export |
| **Android TV** | Preview (build from source) | `main` | 4-edge remote player, living-room typography &amp; dual-theme focus, NAS &amp; online subtitles, AI translation, word lookup &amp; vocab book |
| **Windows Living Room** | In Development / Preview | `feat/windows-sofalud` | Shares the TV big-screen UI with gamepad control; integrates as a media host for SOFALUD with one-button launch and return |
| **Android Phone** | In Development / Preview | `feat/android-phone` | Portrait browsing + landscape playback wired to shared logic; planned original-quality offline downloads, PiP &amp; AnkiDroid vocabulary sync |

![EmbyView across macOS, Android TV, Windows living room, and Android phone](docs/promo/sec-cross-platform.png)

## And Also

| Feature | In a sentence |
| --- | --- |
| Multi-server &amp; address failover | Configure multiple ordered URLs per server (e.g., LAN + Tailscale) with automatic fallback |
| Per-account isolation &amp; Keychain | Data facade, local title index, and stream cache are isolated per server + user; credentials live in macOS Keychain |
| Season AI subtitle queue &amp; budget cap | Estimate usage, queue full seasons for subtitle generation, and enforce a monthly translation budget cap |
| Custom keyboard shortcuts | Remap playback, subtitle stepping, lookup, masking, panels, and palette shortcuts in Settings |
| Browse BGM &amp; still screensaver | Optional ambient browsing music, film-still screensaver, and Cinema / Paper / Auto day-night themes |
| Clean upstream isolation | All EmbyView code lives under `lib/embyview/`, keeping upstream Moonfin intact for clean syncs |

## Build &amp; Install

There is no public prebuilt Release yet. On macOS, build from source on `main`:

**Requirements**
- Runtime: macOS 15.0+ (Apple Silicon / ARM64)
- Building from source: Flutter 3.47+ (Dart 3.13+), Xcode, and CocoaPods

<details>
<summary>Build &amp; install from source (macOS ARM64)</summary>

```bash
git clone https://github.com/ump45nose/EmbyView.git
cd EmbyView
flutter pub get
scripts/embyview/build-macos.sh --source local
```

The script outputs `EmbyView.app` and unsigned release archives in `build/embyview-release/`. For persistent local code signing, local/remote Mac installation, Keychain continuity, and automatic rollback, see [docs/embyview-macos-install.md](docs/embyview-macos-install.md).

</details>

<details>
<summary>Architecture &amp; upstream relationship</summary>

All EmbyView UI, shared logic, and services live independently under `lib/embyview/`:
- `ui/` (desktop &amp; TV views), `logic/` (cross-platform shared page &amp; playback logic)
- `data/` (Emby data facade &amp; local title index), `playback/` (AetherEngine / native playback &amp; 115 pre-resolution)
- `subtitles/` (NAS sidecar read/write, multi-source search, `whisper.cpp` ASR &amp; AI translation)
- `learning/` (ECDICT dictionary, bilingual cue builder, TTS speech &amp; vocabulary store)
- `prefs/`, `contracts/` (preferences, shortcuts &amp; module boundaries)

Upstream [Moonfin 3.1.1](https://github.com/Moonfin-Client/Moonfin-Core) files remain untouched outside routing entry points and the macOS playback host, allowing regular upstream merges.

</details>

## Privacy &amp; Security

- Server passwords, tokens, and API keys are stored in the system Keychain rather than plaintext files.
- `whisper.cpp` transcription and ECDICT dictionary lookups run 100% offline on your Mac. External requests are only sent when you explicitly search online subtitle providers or run AI translation through your configured OpenAI-compatible endpoint.
- See [PRIVACY_POLICY.md](PRIVACY_POLICY.md) for the full privacy policy.

## Contributing &amp; License

- Issues and pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
- Built on [Moonfin 3.1.1](https://github.com/Moonfin-Client/Moonfin-Core) and licensed under [GPL-3.0](LICENSE).
