import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/data/build_info.dart';
import 'package:moonfin/embyview/data/diagnostics_exporter.dart';
import 'package:moonfin/embyview/embyview.dart';
import 'package:moonfin/embyview/subtitles/ai/subtitle_ai.dart' show isSubtitleTranslationMetered;
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_motion.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';
import 'package:moonfin/embyview/ui/tv/kit/tv_kit.dart';
import 'package:moonfin/embyview/ui/tv/settings/ev_tv_settings_widgets.dart';

/// 6. Subtitles & SMB/NAS directory pane (`subs`).
class EvTvSubtitlesSettingsPane extends StatefulWidget {
  const EvTvSubtitlesSettingsPane({
    super.key, required this.services, required this.prefs, required this.mediaStatus, required this.onGuard, required this.onStatusChanged,
  });

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final MediaFolderStatus mediaStatus;
  final EvTvSettingsGuard onGuard;
  final ValueChanged<MediaFolderStatus> onStatusChanged;

  @override
  State<EvTvSubtitlesSettingsPane> createState() => _EvTvSubtitlesSettingsPaneState();
}

class _EvTvSubtitlesSettingsPaneState extends State<EvTvSubtitlesSettingsPane> {
  late final _hostCtrl = TextEditingController(text: _initialHost());
  late final _shareCtrl = TextEditingController(text: widget.mediaStatus.smb?.share ?? '');
  final _userCtrl = TextEditingController(), _passCtrl = TextEditingController();
  late final _embyRootCtrl = TextEditingController(text: widget.mediaStatus.smb?.embyRoot ?? widget.mediaStatus.embyRoot);
  late final _nasDirCtrl = TextEditingController(text: widget.mediaStatus.smb?.directory ?? '');
  final _verifyItemCtrl = TextEditingController();
  bool _busy = false;
  MediaDirectoryVerification? _verify;
  String? _verifiedItemTitle, _verifyNote;

  String _initialHost() {
    final s = widget.mediaStatus.smb;
    return (s == null || s.host.isEmpty) ? '' : (s.port != 445 ? '${s.host}:${s.port}' : s.host);
  }

  @override
  void didUpdateWidget(EvTvSubtitlesSettingsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    final s = widget.mediaStatus.smb;
    if (s != null && oldWidget.mediaStatus.smb == null) {
      if (_hostCtrl.text.isEmpty) _hostCtrl.text = _initialHost();
      if (_shareCtrl.text.isEmpty) _shareCtrl.text = s.share;
      if (_embyRootCtrl.text.isEmpty || _embyRootCtrl.text == '/mnt/media') _embyRootCtrl.text = s.embyRoot;
      if (_nasDirCtrl.text.isEmpty) _nasDirCtrl.text = s.directory;
    }
  }

  (String, int) _parseHostPort(String raw) {
    final t = raw.trim().replaceFirst(RegExp(r'^smb://', caseSensitive: false), ''), parts = t.split(':');
    final p = parts.length == 2 ? int.tryParse(parts[1]) : null;
    return (p != null && p > 0 && p <= 65535) ? (parts[0].trim(), p) : (t, 445);
  }

  void _update(LocalPreferences next) => unawaited(widget.onGuard(() => widget.services.preferences.update(next)));

  Future<void> _saveSmb() async {
    final (host, port) = _parseHostPort(_hostCtrl.text);
    final share = _shareCtrl.text.trim(), embyRoot = _embyRootCtrl.text.trim();
    if (host.isEmpty || share.isEmpty || embyRoot.isEmpty) {
      setState(() => _verifyNote = '请填写 NAS 地址、共享文件夹和 Emby 媒体路径。');
      return;
    }
    setState(() {
      _busy = true;
      _verifyNote = null;
    });
    final cfg = SmbMediaFolderConfig(host: host, port: port, share: share, embyRoot: embyRoot, directory: _nasDirCtrl.text.trim());
    await widget.onGuard(() async {
      final st = await widget.services.preferences.configureSmbMediaFolder(cfg, username: _userCtrl.text.trim(), password: _passCtrl.text);
      widget.onStatusChanged(st);
      if (mounted) {
        setState(() {
          _verify = null;
          _verifiedItemTitle = null;
          _passCtrl.clear();
        });
      }
    }, successNotice: 'NAS 字幕配置已保存');
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _verifySmb() async {
    final subs = widget.services.subtitles, data = widget.services.data;
    if (subs == null) {
      setState(() => _verifyNote = '字幕服务暂不可用，无法验证目录。');
      return;
    }
    setState(() {
      _busy = true;
      _verifyNote = '正在验证 NAS 字幕目录读写…';
    });
    try {
      String? itemId = _verifyItemCtrl.text.trim();
      String? title;
      if (itemId.isEmpty) {
        if (data == null) {
          setState(() {
            _busy = false;
            _verifyNote = '片库服务暂不可用，请手动输入影片 ID。';
          });
          return;
        }
        final home = await data.home(seriesSort: widget.prefs.seriesSort);
        if (home.continueWatching.isNotEmpty) {
          itemId = home.continueWatching.first.target.itemId;
          title = home.continueWatching.first.card.title;
        } else {
          final first = [
            for (final r in home.recommendations) r.card, ...?home.recentMovies?.items, ...?home.series?.items, ...?home.anime?.items,
            ...?home.documentaries?.items,
          ].firstOrNull;
          itemId = first?.id;
          title = first?.title;
        }
      }
      if (!mounted) return;
      if (itemId == null || itemId.isEmpty) {
        setState(() {
          _busy = false;
          _verifyNote = '片库里暂时没有可用于验证的影片。';
        });
        return;
      }
      final res = await subs.verifyMediaDirectory(itemId);
      if (!mounted) return;
      setState(() {
        _verify = res;
        _verifiedItemTitle = title;
        _verifyNote = null;
        _busy = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _verifyNote = e is EmbyViewFailure ? e.reason : '验证 NAS 媒体目录失败。';
        });
      }
    }
  }

  Future<void> _clearSmb() async {
    setState(() => _busy = true);
    final ok = await widget.onGuard(() => widget.services.preferences.clearSmbMediaFolder(), successNotice: '已清除 NAS 字幕配置');
    if (ok && mounted) {
      _hostCtrl.clear();
      _shareCtrl.clear();
      _userCtrl.clear();
      _passCtrl.clear();
      _nasDirCtrl.clear();
      setState(() {
        _verify = null;
        _verifiedItemTitle = null;
        _verifyNote = null;
      });
    }
    if (mounted) setState(() => _busy = false);
  }

  void _toggleExamTag(ExamTag tag) {
    final next = Set<ExamTag>.from(widget.prefs.learningFocusTags);
    next.contains(tag) ? next.remove(tag) : next.add(tag);
    _update(widget.prefs.copyWith(learningFocusTags: next));
  }

  void _toggleSource(SubtitleSource src) {
    final next = Set<SubtitleSource>.from(widget.prefs.subtitleSources);
    next.contains(src) ? next.remove(src) : next.add(src);
    _update(widget.prefs.copyWith(subtitleSources: next));
  }

  @override
  void dispose() {
    _hostCtrl.dispose(); _shareCtrl.dispose(); _userCtrl.dispose(); _passCtrl.dispose(); _embyRootCtrl.dispose(); _nasDirCtrl.dispose();
    _verifyItemCtrl.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    final voice = widget.services.voice, st = widget.mediaStatus, v = _verify;
    final autoDesc = switch (widget.prefs.subtitleAutoMode) {
      SubtitleAutoMode.always => '起播与读取 NAS 字幕时，按下方首选语言自动打开字幕', SubtitleAutoMode.foreignOnly => '仅当播放音轨为外语时自动打开字幕，母语音轨保持关闭',
      SubtitleAutoMode.off => '起播时不自动打开字幕，仍可在播放器内手动选择',
    };
    final (stLabel, stTone) = v != null
        ? (v.readable && v.writable && v.failure == null ? ('验证通过 · 可写', EvTvStatusTone.ok) : ('验证失败', EvTvStatusTone.error))
        : switch (st.state) {
            MediaFolderState.authorized => (
              st.writable == false ? '已连接 · 只读' : '已连接 · 可写', st.writable == false ? EvTvStatusTone.warn : EvTvStatusTone.ok,
            ), MediaFolderState.unconfigured => ('未配置', EvTvStatusTone.warn), MediaFolderState.denied => ('拒绝访问', EvTvStatusTone.error),
            MediaFolderState.unmounted => ('未连接', EvTvStatusTone.warn), MediaFolderState.invalid => ('配置无效', EvTvStatusTone.error),
          };
    final statusLine =
        _verifyNote ??
        (v != null
            ? [
                if (v.mappedDirectory?.isNotEmpty == true) '映射目录 ${v.mappedDirectory}', v.readable ? '可读' : '不可读', v.writable ? '可写' : '不可写',
                if (_verifiedItemTitle?.isNotEmpty == true && v.failure == null) '用《$_verifiedItemTitle》验证通过',
                if (v.failure != null) '失败：${v.failure!.reason}',
              ].join(' · ')
            : (st.reason?.isNotEmpty == true ? st.reason! : '电视直接连 NAS 读写片子同目录字幕（片名.zh.ass）'));

    const sources = [
      (SubtitleSource.xunlei, '迅雷字幕', '无需密钥'), (SubtitleSource.assrt, '射手网 assrt', '需要 ASSRT Token'),
      (SubtitleSource.openSubtitles, 'OpenSubtitles', '需要 API Key'), (SubtitleSource.anime, '动画字幕组', '北宇治、SweetSub、Jimaku、Kitsunekko'),
    ];

    return Column(
      key: const Key('ev_tv_settings_pane_subs'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '字幕'),
        EvTvSettingsGroup(
          title: '偏好',
          children: [
            EvTvSettingsRow(
              title: '自动加载字幕', subtitle: autoDesc,
              trailing: EvTvSettingsSegmented<SubtitleAutoMode>(
                value: widget.prefs.subtitleAutoMode, onChanged: (m) => _update(widget.prefs.copyWith(subtitleAutoMode: m)),
                options: const [
                  EvTvSegmentOption(key: Key('ev_tv_sub_auto_always'), value: SubtitleAutoMode.always, label: '自动匹配'),
                  EvTvSegmentOption(key: Key('ev_tv_sub_auto_foreign'), value: SubtitleAutoMode.foreignOnly, label: '仅外语'),
                  EvTvSegmentOption(key: Key('ev_tv_sub_auto_off'), value: SubtitleAutoMode.off, label: '关闭'),
                ],
              ),
            ),
            EvTvSettingsRow(
              title: '首选语言', subtitle: '按顺序匹配内封、Emby 外挂与 NAS 字幕：${widget.prefs.subtitleLanguages.map(subtitleLanguageLabel).join(' → ')}',
              bottom: EvTvSettingsLanguageEditor(
                keyPrefix: 'ev_tv_sub_lang', languages: widget.prefs.subtitleLanguages, options: defaultSubtitleLanguageOptions,
                labelFor: subtitleLanguageLabel, allowEmpty: false, onChanged: (next) => _update(widget.prefs.copyWith(subtitleLanguages: next)),
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '外语学习',
          children: [
            EvTvSettingsRow(
              title: '重点词表', subtitle: '查词和生词本只显示选中词表的考试标签；柯林斯星级与词频始终显示',
              bottom: Wrap(
                spacing: scale.dp(10), runSpacing: scale.dp(10),
                children: [
                  for (final tag in ExamTag.values)
                    EvTvPill(
                      key: Key('ev_tv_exam_tag_${tag.name}'), label: tag.label, selected: widget.prefs.learningFocusTags.contains(tag),
                      onActivity: act, onPressed: () => _toggleExamTag(tag),
                    ),
                ],
              ),
            ),
            EvTvSettingsToggleRow(
              key: const Key('ev_tv_learning_auto_save'), title: '点词自动加入生词本', subtitle: '点击或确认选词查释义时自动收藏到生词本',
              value: widget.prefs.learningAutoSaveWord,
              onToggle: () => _update(widget.prefs.copyWith(learningAutoSaveWord: !widget.prefs.learningAutoSaveWord)),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '在线检索来源',
          children: [
            for (final (src, label, sub) in sources)
              EvTvSettingsToggleRow(
                key: Key('ev_tv_sub_source_${src.name}'), title: label, subtitle: sub, value: widget.prefs.subtitleSources.contains(src),
                onToggle: () => _toggleSource(src),
              ),
          ],
        ),
        EvTvSettingsGroup(
          title: '保存位置（SMB / NAS）',
          children: [
            EvTvSettingsRow(
              key: const Key('ev_tv_nas_status'), title: '写到 NAS 片子同目录', subtitle: statusLine,
              subtitleColor: stTone == EvTvStatusTone.error ? evTvErrorColor(theme) : null,
              trailing: EvTvSettingsStatusDot(label: stLabel, tone: stTone),
              bottom: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_nas_host'), voice: voice, controller: _hostCtrl, label: 'NAS 地址（SMB）', hintText: '192.0.2.20',
                    onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_nas_share'), voice: voice, controller: _shareCtrl, label: '共享文件夹', hintText: 'Media', onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_nas_username'), voice: voice, controller: _userCtrl, label: '用户名', hintText: 'embyview',
                    onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_nas_password'), voice: voice, controller: _passCtrl, obscureText: true, label: '密码',
                    hintText: st.credentialsConfigured ? '已保存，留空保持不变' : 'SMB 密码', onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_nas_emby_root'), voice: voice, controller: _embyRootCtrl, label: 'Emby 媒体根路径', hintText: '/mnt/media',
                    onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_nas_dir'), voice: voice, controller: _nasDirCtrl, label: '对应 NAS 路径', hintText: 'Media/',
                    onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_nas_verify_item_id'), voice: voice, controller: _verifyItemCtrl, label: '验证影片 ID（可选）',
                    hintText: '留空自动选取片库最近影片验证读写', onActivity: act,
                  ), SizedBox(height: scale.dp(16)),
                  Wrap(
                    spacing: scale.dp(12), runSpacing: scale.dp(10),
                    children: [
                      EvTvButton.primary(
                        key: const Key('ev_tv_nas_save_btn'), icon: EvIcons.check, label: '保存配置', onActivity: act,
                        onPressed: _busy ? null : () => unawaited(_saveSmb()),
                      ),
                      EvTvButton.secondary(
                        key: const Key('ev_tv_nas_test_btn'), icon: EvIcons.repeat, label: '验证读写', onActivity: act,
                        onPressed: _busy ? null : () => unawaited(_verifySmb()),
                      ),
                      EvTvButton.secondary(
                        key: const Key('ev_tv_nas_clear_btn'), icon: EvIcons.x, label: '清除配置', onActivity: act,
                        onPressed: _busy ? null : () => unawaited(_clearSmb()),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 7. AI subtitles pane (`ai`) — TV omits local Whisper ASR (`supportsLocalAsr == false`).
class EvTvAiSettingsPane extends StatefulWidget {
  const EvTvAiSettingsPane({
    super.key, required this.services, required this.prefs, required this.configuredSecrets, required this.loadingSecrets, required this.usage,
    required this.loadingUsage, required this.jobs, required this.onGuard, required this.onSaveSecret, required this.onCancelJob,
    this.onFallbackFocus,
  });

  final EmbyViewServices services;
  final LocalPreferences prefs;
  final Set<SecretKind> configuredSecrets;
  final bool loadingSecrets, loadingUsage;
  final AiUsage? usage;
  final List<SeasonJob> jobs;
  final EvTvSettingsGuard onGuard;
  final Future<bool> Function(SecretKind kind, String? value) onSaveSecret;
  final Future<void> Function(String jobId) onCancelJob;
  final VoidCallback? onFallbackFocus;

  @override
  State<EvTvAiSettingsPane> createState() => _EvTvAiSettingsPaneState();
}

class _EvTvAiSettingsPaneState extends State<EvTvAiSettingsPane> {
  static const _budgetPresets = [10000000, 30000000, 50000000, 100000000];

  late final _urlCtrl = TextEditingController(text: widget.prefs.translationBaseUrl);
  late final _modelCtrl = TextEditingController(text: widget.prefs.translationModel);
  late final _budgetCtrl = TextEditingController(text: _formatBudgetInput(widget.prefs.monthlyBudgetMicros));
  String? _urlError, _budgetError;

  String _formatBudgetInput(int micros) {
    final d = micros / 1000000.0;
    return micros % 1000000 == 0 ? d.toInt().toString() : d.toStringAsFixed(2);
  }

  @override
  void didUpdateWidget(EvTvAiSettingsPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.prefs.monthlyBudgetMicros != widget.prefs.monthlyBudgetMicros) {
      _budgetCtrl.text = _formatBudgetInput(widget.prefs.monthlyBudgetMicros);
    }
  }

  Future<void> _saveEndpoint() async {
    final url = _urlCtrl.text.trim(), model = _modelCtrl.text.trim();
    if (parseTranslationBaseUrl(url) == null) {
      setState(() => _urlError = '请输入有效的 OpenAI 兼容接口地址（http/https）。');
      return;
    }
    setState(() => _urlError = null);
    await widget.onGuard(
      () => widget.services.preferences.update(
        widget.prefs.copyWith(translationBaseUrl: url, translationModel: model.isNotEmpty ? model : defaultTranslationModel),
      ), successNotice: '已保存翻译服务配置',
    );
  }

  Future<void> _applyCustomBudget() async {
    final raw = _budgetCtrl.text.trim().replaceFirst(RegExp(r'^\$'), '');
    final parsed = double.tryParse(raw);
    if (parsed == null || !parsed.isFinite || parsed < 0 || parsed > 1000000) {
      setState(() => _budgetError = '请输入有效的美元金额');
      return;
    }
    setState(() => _budgetError = null);
    await widget.onGuard(
      () => widget.services.preferences.update(widget.prefs.copyWith(monthlyBudgetMicros: (parsed * 1000000).round())), successNotice: '已更新每月预算',
    );
  }

  @override
  void dispose() {
    _urlCtrl.dispose(); _modelCtrl.dispose(); _budgetCtrl.dispose(); super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context), act = EvTvScope.maybeOf(context)?.reportActivity;
    final subsAvailable = widget.services.subtitles != null;
    final u = widget.usage;
    final budget = u?.budgetMicros ?? widget.prefs.monthlyBudgetMicros;
    final used = u?.usedMicros;
    final ratio = (used != null && budget > 0) ? used / budget : 0.0;
    final (uLabel, uTone) = switch (u?.state ?? AiUsageState.unavailable) {
      AiUsageState.available => ('已同步', EvTvStatusTone.ok), AiUsageState.localOnly => ('仅本机记录', EvTvStatusTone.warn),
      AiUsageState.unavailable => ('暂不可用', EvTvStatusTone.warn),
    };
    final uParts = [
      if (u != null && u.month.isNotEmpty) u.month, '本月生成 ${u?.completedEpisodes ?? 0} 集',
      if (u?.averageEpisodeMicros != null) '平均每集 ${evTvSettingsFormatMicros(u!.averageEpisodeMicros!)}',
      if (!isSubtitleTranslationMetered(widget.prefs)) '当前翻译服务未计费',
      if ((u?.unmeteredCalls ?? 0) > 0) '${u!.unmeteredCalls} 次翻译未计费',
      if (u?.reason?.isNotEmpty == true) u!.reason!,
    ];

    return Column(
      key: const Key('ev_tv_settings_pane_ai'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, 'AI 字幕'),
        EvTvSettingsGroup(
          title: '翻译服务',
          children: [
            EvTvSettingsRow(
              title: '接口地址与模型', subtitle: _urlError ?? '兼容 OpenAI 的翻译接口与模型名称（电视端仅用于外语字幕翻译与语境精讲）',
              subtitleColor: _urlError != null ? evTvErrorColor(theme) : null,
              bottom: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_ai_base_url'), voice: widget.services.voice, controller: _urlCtrl, label: '接口地址',
                    hintText: defaultTranslationBaseUrl, onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_ai_model'), voice: widget.services.voice, controller: _modelCtrl, label: '翻译模型',
                    hintText: defaultTranslationModel, onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: EvTvButton.primary(
                      key: const Key('ev_tv_ai_save_btn'), icon: EvIcons.check, label: '保存配置', onActivity: act,
                      onPressed: () => unawaited(_saveEndpoint()),
                    ),
                  ),
                ],
              ),
            ),
            EvTvSettingsSecretRow(
              keyPrefix: 'ev_tv_ai_key', title: '翻译密钥', subtitle: '仅存本机钥匙串，不回显明文', kind: SecretKind.openAi,
              configured: widget.configuredSecrets.contains(SecretKind.openAi), loading: widget.loadingSecrets, voice: widget.services.voice,
              onSave: widget.onSaveSecret,
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '每月预算',
          children: [
            EvTvSettingsRow(
              title: '预算上限', subtitle: '本月累计达到预算后不再开新任务，进行中的集做完为止',
              trailing: EvTvSettingsSegmented<int>(
                value: _budgetPresets.contains(widget.prefs.monthlyBudgetMicros) ? widget.prefs.monthlyBudgetMicros : null,
                onChanged: (v) {
                  setState(() => _budgetError = null);
                  unawaited(widget.onGuard(() => widget.services.preferences.update(widget.prefs.copyWith(monthlyBudgetMicros: v))));
                },
                options: [
                  for (final p in _budgetPresets)
                    EvTvSegmentOption(
                      key: Key('ev_tv_ai_budget_${p ~/ 1000000}'), value: p, label: evTvSettingsFormatMicros(p, trimZeroCents: true),
                    ),
                ],
              ),
            ),
            EvTvSettingsRow(
              title: '自定义金额（美元）', subtitle: _budgetError, subtitleColor: _budgetError != null ? evTvErrorColor(theme) : null,
              bottom: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EvTvVoiceTextField(
                    key: const Key('ev_tv_ai_budget_input'), voice: widget.services.voice, controller: _budgetCtrl, hintText: '30',
                    onActivity: act,
                  ), SizedBox(height: scale.dp(14)),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: EvTvButton.secondary(
                      key: const Key('ev_tv_ai_budget_apply'), label: '应用', onActivity: act, onPressed: () => unawaited(_applyCustomBudget()),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        EvTvSettingsGroup(
          title: '本月用量',
          children: [
            if (!subsAvailable)
              const EvTvSettingsRow(key: Key('ev_tv_ai_usage_disabled'), title: 'AI 字幕服务未启用', subtitle: '当前会话尚未接入字幕服务，登录后可查看本月用量与批量任务')
            else if (widget.loadingUsage && u == null)
              const EvTvSettingsRow(key: Key('ev_tv_ai_usage_loading'), title: '正在读取本月用量…')
            else
              EvTvSettingsRow(
                key: const Key('ev_tv_ai_usage_row'),
                title: '${used != null ? evTvSettingsFormatMicros(used) : '—'} / ${evTvSettingsFormatMicros(budget, trimZeroCents: true)}',
                subtitle: uParts.join(' · '), trailing: EvTvSettingsStatusDot(label: uLabel, tone: uTone),
                bottom: evTvSettingsMeterBar(theme, scale, progress: ratio, exceeded: ratio >= 1.0),
              ),
          ],
        ),
        EvTvSettingsGroup(
          title: '批量队列',
          children: [
            if (!subsAvailable)
              const EvTvSettingsRow(title: '未启用批量队列', subtitle: '接入字幕服务后，整季生成任务会显示在这里')
            else if (widget.jobs.isEmpty)
              const EvTvSettingsRow(key: Key('ev_tv_ai_jobs_empty'), title: '当前没有批量任务', subtitle: '整季生成任务会在这里展示进度')
            else
              for (final job in widget.jobs)
                () {
                  final active = job.episodes
                      .where(
                        (e) => e.state == EpisodeJobState.reading || e.state == EpisodeJobState.transcribing || e.state == EpisodeJobState.translating,
                      )
                      .firstOrNull;
                  final stText = active != null
                      ? '${switch (active.state) {
                          EpisodeJobState.reading => '正在读取', EpisodeJobState.transcribing => '正在听写', EpisodeJobState.translating => '正在翻译',
                          _ => '正在处理',
                        }}${active.episodeNumber != null ? '第 ${active.episodeNumber} 集' : active.name}'
                      : job.failure?.reason ?? (job.episodes.any((e) => e.state == EpisodeJobState.queued) ? '排队中' : '已完成');
                  return EvTvSettingsRow(
                    key: Key('ev_tv_ai_job_${job.id}'), title: job.seasonName, subtitle: '已完成 ${job.completedCount} / ${job.total} 集 · $stText',
                    trailing: EvTvButton.secondary(
                      key: Key('ev_tv_ai_cancel_job_${job.id}'), label: '取消', onActivity: act,
                      onPressed: () {
                        unawaited(widget.onCancelJob(job.id));
                        widget.onFallbackFocus?.call();
                      },
                    ),
                  );
                }(),
          ],
        ),
      ],
    );
  }
}

/// 8. Keychain secrets pane (`keys`).
class EvTvKeysSettingsPane extends StatelessWidget {
  const EvTvKeysSettingsPane({
    super.key, required this.services, required this.configuredSecrets, required this.loadingSecrets, required this.onSaveSecret,
  });

  final EmbyViewServices services;
  final Set<SecretKind> configuredSecrets;
  final bool loadingSecrets;
  final Future<bool> Function(SecretKind kind, String? value) onSaveSecret;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), scale = EvTvScale.of(context);
    return Column(
      key: const Key('ev_tv_settings_pane_keys'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '密钥'),
        EvTvSettingsGroup(
          title: '存在本机钥匙串',
          children: [
            EvTvSettingsSecretRow(
              keyPrefix: 'ev_tv_secret_openai', title: '翻译密钥（OpenAI 兼容）', subtitle: '用于 AI 字幕翻译与语境精讲，不回显明文', kind: SecretKind.openAi,
              configured: configuredSecrets.contains(SecretKind.openAi), loading: loadingSecrets, voice: services.voice, onSave: onSaveSecret,
            ),
            EvTvSettingsSecretRow(
              keyPrefix: 'ev_tv_secret_assrt', title: '射手网 assrt', subtitle: '在线字幕检索（ASSRT Token）', kind: SecretKind.assrt,
              configured: configuredSecrets.contains(SecretKind.assrt), loading: loadingSecrets, voice: services.voice, onSave: onSaveSecret,
            ),
            EvTvSettingsSecretRow(
              keyPrefix: 'ev_tv_secret_opensubtitles', title: 'OpenSubtitles', subtitle: '在线字幕检索（API Key）', kind: SecretKind.openSubtitles,
              configured: configuredSecrets.contains(SecretKind.openSubtitles), loading: loadingSecrets, voice: services.voice,
              onSave: onSaveSecret,
            ),
          ],
        ),
      ],
    );
  }
}

/// 9. About pane (`about`).
class EvTvAboutSettingsPane extends StatefulWidget {
  const EvTvAboutSettingsPane({
    super.key,
    this.buildInfo = EvBuildInfo.current,
    this.diagnosticsExporter = const EvDiagnosticsExporter(),
    this.showGamepadGuide = false,
    this.onOpenGamepadGuide,
  });

  final EvBuildInfo buildInfo;
  final EvDiagnosticsExporter diagnosticsExporter;
  final bool showGamepadGuide;
  final VoidCallback? onOpenGamepadGuide;

  @override
  State<EvTvAboutSettingsPane> createState() => _EvTvAboutSettingsPaneState();
}

class _EvTvAboutSettingsPaneState extends State<EvTvAboutSettingsPane> {
  int? _recentLogBytes;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLogSize());
  }

  Future<void> _loadLogSize() async {
    try {
      final bytes = await widget.diagnosticsExporter.estimateRecentLogsBytes();
      if (mounted) setState(() => _recentLogBytes = bytes);
    } catch (_) { if (mounted) setState(() => _recentLogBytes = 0); }
  }

  Widget _buildGamepadGuideRow(EvTheme theme, EvTvTokens tokens, EvTvScale scale) {
    final act = EvTvScope.maybeOf(context)?.reportActivity;
    return EvTvFocusable(
      key: const Key('ev_tv_about_gamepad_guide_row'),
      kind: EvTvFocusKind.button,
      enableScale: false,
      onActivity: act,
      onSelect: widget.onOpenGamepadGuide,
      semanticLabel: '手柄操作',
      builder: (_, focused) {
        final fg = focused ? tokens.focusFg : theme.ink;
        final sub = focused ? tokens.focusFg.withValues(alpha: 0.78) : theme.ink3;
        return AnimatedContainer(
          duration: EvDurations.fast,
          curve: EvCurves.out,
          padding: EdgeInsets.symmetric(horizontal: scale.dp(26), vertical: scale.dp(20)),
          decoration: BoxDecoration(
            color: focused ? tokens.focusBg : const Color(0x00000000),
            boxShadow: focused ? tokens.focusRing(scale) : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '手柄操作',
                      style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: fg),
                    ),
                    SizedBox(height: scale.dp(6)),
                    Text(
                      '查看手柄按键说明',
                      style: theme.bodyStyle(scale.type.aux, color: sub, height: 1.38),
                    ),
                  ],
                ),
              ),
              SizedBox(width: scale.dp(20)),
              EvIcon(EvIcons.right, size: scale.dp(26), color: sub),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context), tokens = EvTvTokens.of(context), scale = EvTvScale.of(context);
    final logText = _recentLogBytes == null ? '计算中…' : EvDiagnosticsExporter.formatByteSize(_recentLogBytes!);
    return Column(
      key: const Key('ev_tv_settings_pane_about'), crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        evTvSettingsPaneTitle(theme, scale, '关于'),
        EvTvSettingsGroup(
          children: [
            Padding(
              padding: EdgeInsets.all(scale.dp(28)),
              child: Row(
                children: [
                  EvAppIcon(size: scale.dp(88), dark: !theme.isPaper), SizedBox(width: scale.dp(24)),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('EmbyView', style: theme.displayStyle(scale.type.title, color: theme.ink)), SizedBox(height: scale.dp(8)),
                        Text(
                          widget.buildInfo.formattedVersion, key: const Key('ev_tv_about_version'),
                          style: theme.bodyStyle(scale.type.body, fontWeight: FontWeight.w600, color: theme.ink2),
                        ), SizedBox(height: scale.dp(6)),
                        Text(
                          '基于 ${widget.buildInfo.upstreamBase}（${widget.buildInfo.license}）', key: const Key('ev_tv_about_upstream'),
                          style: theme.bodyStyle(scale.type.body, color: theme.ink2),
                        ), SizedBox(height: scale.dp(6)),
                        Text('开源仓库：${widget.buildInfo.sourceRepoUrl}', style: theme.bodyStyle(scale.type.aux, color: theme.ink3)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (widget.showGamepadGuide)
          EvTvSettingsGroup(
            title: '操控',
            children: [_buildGamepadGuideRow(theme, tokens, scale)],
          ),
        EvTvSettingsGroup(
          title: '本机诊断',
          children: [
            EvTvSettingsRow(
              key: const Key('ev_tv_about_diag_row'), title: '最近诊断日志', subtitle: '自动脱敏记录连接切换、起播与字幕状态，不含服务器地址与密钥',
              trailing: evTvSettingsValueText(theme, scale, logText),
            ),
          ],
        ),
      ],
    );
  }
}
