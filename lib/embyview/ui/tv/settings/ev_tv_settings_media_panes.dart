import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_widgets.dart';

/// 4. Playback pane (`play`).
class EvTvPlaySettingsPane extends StatelessWidget {
  const EvTvPlaySettingsPane({super.key, required this.services, required this.prefs, required this.onGuard});

  static const _mb64 = 64 * 1024 * 1024;
  static const _mb256 = 256 * 1024 * 1024;
  static const _gb1 = 1024 * 1024 * 1024;

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final EvTvSettingsGuard onGuard;

  void _update(LocalPreferences next) => unawaited(onGuard(() => services.preferences.update(next)));

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    final audio = prefs.audioLanguages;
    final readAhead = evTvSettingsNearest(prefs.readAheadBytes, const [_mb64, _mb256, _gb1]);
    return Column(
      key: const Key('ev_tv_settings_pane_play'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '播放'),
        EvTvSettingsGroup(
          title: '版本',
          children: [
            EvTvSettingsRow(
              title: '默认版本', subtitle: '一部片有多个版本、又没手动选过时用哪个',
              trailing: EvTvSettingsSegmented<DefaultVersionRule>(
                value: prefs.defaultVersionRule, onChanged: (r) => _update(prefs.copyWith(defaultVersionRule: r)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_ver_best'), value: DefaultVersionRule.bestQuality, label: '画质最高'),
                  EvTvSegmentOption(key: Key('ev_tv_ver_similar'), value: DefaultVersionRule.lastSimilar, label: '上次选的同类'),
                  EvTvSegmentOption(key: Key('ev_tv_ver_small'), value: DefaultVersionRule.smallestSize, label: '体积最小'),
                ],
              ),
            ),
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_play_external_warn'), title: '外网时高码率提示', subtitle: '不在家里的网络时，超过 40 Mbps 的版本先提示',
              value: prefs.warnHighBitrateOnExternalNetwork,
              onToggle: () => _update(prefs.copyWith(warnHighBitrateOnExternalNetwork: !prefs.warnHighBitrateOnExternalNetwork)),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '起播',
          children: [
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_play_preresolve_115'), title: '115 起播预解析', subtitle: '进详情页时提前解析 115 直连地址，缩短开播等待', value: prefs.preResolve115,
              onToggle: () => _update(prefs.copyWith(preResolve115: !prefs.preResolve115)),
            ),
            EvTvSettingsRow(
              title: '预读缓存', subtitle: '拖动进度条后更快续上',
              trailing: EvTvSettingsSegmented<int>(
                value: readAhead, onChanged: (v) => _update(prefs.copyWith(readAheadBytes: v)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_cache_64m'), value: _mb64, label: '64 MB'),
                  EvTvSegmentOption(key: Key('ev_tv_cache_256m'), value: _mb256, label: '256 MB'),
                  EvTvSegmentOption(key: Key('ev_tv_cache_1g'), value: _gb1, label: '1 GB'),
                ],
              ),
            ),
            EvTvSettingsRow(
              title: '下载速度', subtitle: '在播放画面显示实时下载速度',
              trailing: EvTvSettingsSegmented<DownloadSpeedDisplayMode>(
                value: prefs.downloadSpeedDisplay, onChanged: (m) => _update(prefs.copyWith(downloadSpeedDisplay: m)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_speed_off'), value: DownloadSpeedDisplayMode.off, label: '关闭'),
                  EvTvSegmentOption(key: Key('ev_tv_speed_buffer'), value: DownloadSpeedDisplayMode.bufferingOnly, label: '仅缓冲时'),
                  EvTvSegmentOption(key: Key('ev_tv_speed_always'), value: DownloadSpeedDisplayMode.always, label: '始终显示'),
                ],
              ),
            ), EvTvSettingsRow(title: '本地片库', subtitle: '直接播放原画，不转码', trailing: evTvSettingsValueText(theme, scale, '直接播放')),
          ],
        ),
        EvTvSettingsGroup(
          title: '显示',
          children: [
            EvTvSettingsRow(
              title: '帧率匹配', subtitle: '按片源帧率切换电视刷新率，退出播放后自动恢复',
              trailing: EvTvSettingsSegmented<FrameRateMode>(
                value: prefs.frameRateMode, onChanged: (m) => _update(prefs.copyWith(frameRateMode: m)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_fps_off'), value: FrameRateMode.off, label: '关闭'),
                  EvTvSegmentOption(key: Key('ev_tv_fps_auto'), value: FrameRateMode.auto, label: '自动'),
                  EvTvSegmentOption(key: Key('ev_tv_fps_only24p'), value: FrameRateMode.only24p, label: '仅 24p'),
                ],
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '默认音轨',
          children: [
            EvTvSettingsRow(
              title: '默认音轨语言',
              subtitle: audio.isNotEmpty ? '优先 ${audio.map(audioLanguageLabel).join(' → ')}，无匹配时跟随影片默认' : '按影片自带默认音轨起播；点选下方语言可设优先顺序',
              trailing: audio.isNotEmpty
                  ? EvTvButton.secondary(
                      key: const Key('ev_tv_audio_lang_clear'), label: '跟随默认', onActivity: act,
                      onPressed: () => _update(prefs.copyWith(audioLanguages: const [])),
                    )
                  : evTvSettingsValueText(theme, scale, '跟随影片默认'),
              bottom: EvTvSettingsLanguageEditor(
                keyPrefix: 'ev_tv_audio_lang', languages: audio, options: defaultAudioLanguageOptions, labelFor: audioLanguageLabel,
                allowEmpty: true, onChanged: (next) => _update(prefs.copyWith(audioLanguages: next)),
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '进度',
          children: [
            EvTvSettingsRow(title: '回传 Emby', subtitle: '播放进度与已看状态自动同步到所有设备', trailing: evTvSettingsValueText(theme, scale, '自动同步')),
            EvTvSettingsRow(title: '看完判定', subtitle: '播放到片尾字幕前标为已看', trailing: evTvSettingsValueText(theme, scale, '90%')),
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_play_autoplay_next'), title: '片尾自动下一集', subtitle: '片尾倒计时结束后自动播放下一集', value: prefs.autoPlayNext,
              onToggle: () => _update(prefs.copyWith(autoPlayNext: !prefs.autoPlayNext)),
            ),
          ],
        ),
      ],
    );
  }
}

/// 5. Immersion pane (`immersion`).
class EvTvImmersionSettingsPane extends StatelessWidget {
  const EvTvImmersionSettingsPane({super.key, required this.services, required this.prefs, required this.onGuard});

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final EvTvSettingsGuard onGuard;

  void _update(LocalPreferences next) => unawaited(onGuard(() => services.preferences.update(next)));

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    final bgDelayMs = evTvSettingsNearest(prefs.backgroundVideoDelay.inMilliseconds, const [1000, 1700, 2000]);
    final trailerSec = prefs.detailTrailerDelay == null ? 0 : evTvSettingsNearest(prefs.detailTrailerDelay!.inSeconds, const [8, 12, 20]);
    final volPreset = evTvSettingsNearest(prefs.themeVolume, const [0.18, 0.35, 0.60]);
    final bgmOn = prefs.browseBgmMode != BrowseBgmMode.off;

    return Column(
      key: const Key('ev_tv_settings_pane_immersion'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '沉浸'),
        EvTvSettingsGroup(
          title: '浏览',
          children: [
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_imm_bg_video'), title: '停留后播放背景视频', subtitle: '卡片选中停留后，背景淡入静音视频；没有视频时剧照慢速推拉', value: prefs.backgroundVideo,
              onToggle: () => _update(prefs.copyWith(backgroundVideo: !prefs.backgroundVideo)),
            ),
            EvTvSettingsRow(
              title: '停留时长',
              trailing: EvTvSettingsSegmented<int>(
                value: bgDelayMs, onChanged: (ms) => _update(prefs.copyWith(backgroundVideoDelay: Duration(milliseconds: ms))),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_imm_bg_1s'), value: 1000, label: '1 秒'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_bg_17s'), value: 1700, label: '1.7 秒'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_bg_2s'), value: 2000, label: '2 秒'),
                ],
              ),
            ),
            EvTvSettingsRow(
              title: '背景音乐', subtitle: '首页与分区页浏览时播放；无电影主题曲时自动回退预设音乐',
              trailing: EvTvSettingsSegmented<BrowseBgmMode>(
                value: prefs.browseBgmMode, onChanged: (m) => _update(prefs.copyWith(browseBgmMode: m)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_imm_bgm_off'), value: BrowseBgmMode.off, label: '关闭'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_bgm_movie'), value: BrowseBgmMode.movieTheme, label: '电影主题曲'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_bgm_preset'), value: BrowseBgmMode.preset, label: '预设 BGM'),
                ],
              ),
            ),
            if (bgmOn)
              EvTvSettingsRow(
                title: '预设 BGM', subtitle: '内置 2 首氛围轻音乐',
                trailing: EvTvSettingsSegmented<BrowseBgmPreset>(
                  value: prefs.browseBgmPreset, onChanged: (p) => _update(prefs.copyWith(browseBgmPreset: p)),
                  options: [
                    const EvTvSegmentOption(key: Key('ev_tv_imm_preset_night'), value: BrowseBgmPreset.cinemaNight, label: '夜幕影院'),
                    const EvTvSegmentOption(key: Key('ev_tv_imm_preset_warm'), value: BrowseBgmPreset.warmPaper, label: '午后暖光'),
                    if (prefs.browseBgmCustomPath?.isNotEmpty == true)
                      EvTvSegmentOption(
                        key: const Key('ev_tv_imm_preset_custom'), value: BrowseBgmPreset.custom,
                        label: browseBgmPresetLabel(BrowseBgmPreset.custom, customName: prefs.browseBgmCustomName),
                      ),
                  ],
                ),
              ),
          ],
        ),
        EvTvSettingsGroup(
          title: '详情页',
          children: [
            EvTvSettingsRow(
              title: '停留后转入预告', subtitle: '详情页停留这么久，剧照换成静音预告片',
              trailing: EvTvSettingsSegmented<int>(
                value: trailerSec, onChanged: (s) => _update(prefs.copyWith(detailTrailerDelay: s == 0 ? null : Duration(seconds: s))),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_imm_trailer_0'), value: 0, label: '关闭'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_trailer_8'), value: 8, label: '8 秒'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_trailer_12'), value: 12, label: '12 秒'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_trailer_20'), value: 20, label: '20 秒'),
                ],
              ),
            ),
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_imm_theme_music'), title: '主题曲', subtitle: '进入详情页淡入主题曲，离开淡出', value: prefs.themeMusic,
              onToggle: () => _update(prefs.copyWith(themeMusic: !prefs.themeMusic)),
            ),
            EvTvSettingsRow(
              title: '背景音乐与主题曲音量',
              trailing: EvTvSettingsSegmented<double>(
                value: volPreset, onChanged: (v) => _update(prefs.copyWith(themeVolume: v)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_imm_vol_low'), value: 0.18, label: '低'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_vol_mid'), value: 0.35, label: '中'),
                  EvTvSegmentOption(key: Key('ev_tv_imm_vol_high'), value: 0.60, label: '高'),
                ],
              ),
            ),
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_imm_hide_unwatched'), title: '未看剧集隐藏简介', subtitle: '防剧透：停留在集卡上才展开', value: prefs.hideUnwatchedOverview,
              onToggle: () => _update(prefs.copyWith(hideUnwatchedOverview: !prefs.hideUnwatchedOverview)),
            ),
          ],
        ),
      ],
    );
  }
}
