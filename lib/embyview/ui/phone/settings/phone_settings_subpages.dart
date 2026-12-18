import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../contracts/learning.dart';
import '../../../contracts/preferences.dart';
import '../../../contracts/subtitles.dart';
import '../../components/components.dart';
import '../../icons/ev_icons.dart';
import '../../theme/ev_motion.dart';
import '../../theme/ev_theme.dart';
import '../kit/phone_metrics.dart';
import '../kit/phone_motion.dart';
import '../kit/phone_widgets.dart';
import '../shell/phone_shell.dart';

/// Visual status tone used across settings cards (NAS, Anki, secrets).
enum PhoneSettingsStatusTone { ok, warn, error, neutral }

class _SettingsSubpageScaffold extends StatefulWidget {
  const _SettingsSubpageScaffold({
    super.key,
    required this.title,
    required this.children,
    this.backKey,
    this.onBack,
  });

  final String title;
  final List<Widget> children;
  final Key? backKey;
  final VoidCallback? onBack;

  @override
  State<_SettingsSubpageScaffold> createState() =>
      _SettingsSubpageScaffoldState();
}

class _SettingsSubpageScaffoldState extends State<_SettingsSubpageScaffold> {
  final PhoneScrollOffsetTracker _scrollOffset = PhoneScrollOffsetTracker();

  @override
  void dispose() {
    _scrollOffset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return PhoneSystemUiRegion(
      child: ColoredBox(
        color: theme.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const PhoneAmbient(),
            PhoneScrollOffsetObserver(
              tracker: _scrollOffset,
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: 72 + bottomInset),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 152,
                      child: Stack(
                        children: [
                          Positioned(
                            left: PhoneMetrics.pagePadding,
                            top: 98,
                            child: Text(
                              widget.title,
                              style: PhoneText.title(theme),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ...widget.children,
                  ],
                ),
              ),
            ),
            PhoneTopBarBackdropShield(
              scrollOffsetListenable: _scrollOffset,
              rampStart: 4.0,
              rampDistance: 36.0,
            ),
            Positioned(
              left: PhoneMetrics.topBarPaddingHorizontal,
              top: PhoneMetrics.topBarPaddingTop,
              child: EvIconButton(
                key: widget.backKey,
                icon: EvIcons.left,
                size: PhoneMetrics.iconBtnSize,
                iconSize: 22,
                semanticLabel: '返回',
                onPressed: widget.onBack,
              ),
            ),
            const PhoneBottomFade(height: 60),
          ],
        ),
      ),
    );
  }
}

class _PhoneSettingsField extends StatefulWidget {
  const _PhoneSettingsField({
    super.key,
    required this.label,
    required this.controller,
    this.hintText,
    this.obscureText = false,
    this.keyboardType = TextInputType.text,
  });

  final String label;
  final TextEditingController controller;
  final String? hintText;
  final bool obscureText;
  final TextInputType keyboardType;

  @override
  State<_PhoneSettingsField> createState() => _PhoneSettingsFieldState();
}

class _PhoneSettingsFieldState extends State<_PhoneSettingsField> {
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
    widget.controller.addListener(_onTextChange);
  }

  @override
  void didUpdateWidget(_PhoneSettingsField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChange);
      widget.controller.addListener(_onTextChange);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    widget.controller.removeListener(_onTextChange);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  void _onTextChange() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final focused = _focusNode.hasFocus;
    final borderColor = focused
        ? PhoneColors.brand(theme)
        : PhoneColors.input(theme);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label,
          style: PhoneText.meta(theme, size: 14, weight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _focusNode.requestFocus(),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: theme.isPaper
                  ? PhoneColors.card(theme)
                  : PhoneColors.secondary(theme),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: borderColor,
                width: focused ? 1.5 : 1,
              ),
            ),
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                if (widget.controller.text.isEmpty && widget.hintText != null)
                  IgnorePointer(
                    child: Text(
                      widget.hintText!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PhoneText.meta(
                        theme,
                        size: 15,
                        color: PhoneColors.faint(theme),
                      ),
                    ),
                  ),
                EditableText(
                  controller: widget.controller,
                  focusNode: _focusNode,
                  style: PhoneText.body(theme, size: 15),
                  cursorColor: PhoneColors.brand(theme),
                  backgroundCursorColor: PhoneColors.muted(theme),
                  obscureText: widget.obscureText,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: widget.keyboardType,
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Color phoneStatusToneColor(EvTheme theme, PhoneSettingsStatusTone tone) =>
    switch (tone) {
      PhoneSettingsStatusTone.ok => PhoneColors.success(theme),
      PhoneSettingsStatusTone.warn => PhoneColors.warning(theme),
      PhoneSettingsStatusTone.error => PhoneColors.destructive(theme),
      PhoneSettingsStatusTone.neutral => PhoneColors.mutedFg(theme),
    };

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.text,
    required this.tone,
  });

  final String text;
  final PhoneSettingsStatusTone tone;

  @override
  Widget build(BuildContext context) {
    if (tone == PhoneSettingsStatusTone.ok ||
        tone == PhoneSettingsStatusTone.error) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: PhoneSettingsToast(
          text: text,
          isError: tone == PhoneSettingsStatusTone.error,
        ),
      );
    }
    final theme = EvTheme.of(context);
    final color = phoneStatusToneColor(theme, tone);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: color.withValues(alpha: theme.isPaper ? 0.10 : 0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Text(
          text,
          style: PhoneText.body(theme, size: 14, color: color),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Default Subtitle Language subpage
// ---------------------------------------------------------------------------

class PhoneSubtitleLangSettingsPage extends StatelessWidget {
  const PhoneSubtitleLangSettingsPage({
    super.key,
    required this.autoMode,
    required this.languages,
    this.error,
    this.onBack,
    this.onAutoModeChanged,
    this.onLanguagesChanged,
  });

  final SubtitleAutoMode autoMode;
  final List<String> languages;
  final String? error;
  final VoidCallback? onBack;
  final ValueChanged<SubtitleAutoMode>? onAutoModeChanged;
  final ValueChanged<List<String>>? onLanguagesChanged;

  void _toggleLanguage(String code) {
    final next = List<String>.of(languages);
    if (next.contains(code)) {
      if (next.length <= 1) return;
      next.remove(code);
    } else {
      next.add(code);
    }
    onLanguagesChanged?.call(next);
  }

  void _moveLanguage(int index, int delta) {
    final target = index + delta;
    if (index < 0 ||
        index >= languages.length ||
        target < 0 ||
        target >= languages.length) {
      return;
    }
    final next = List<String>.of(languages);
    final item = next.removeAt(index);
    next.insert(target, item);
    onLanguagesChanged?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final autoDesc = switch (autoMode) {
      SubtitleAutoMode.always => '起播与读取 NAS 字幕时，按首选顺序自动打开字幕',
      SubtitleAutoMode.foreignOnly => '仅外语音轨时自动打开字幕，母语音轨保持关闭',
      SubtitleAutoMode.off => '起播时不自动打开字幕，可在播放器内手动切换',
    };
    final orderedSelected = [
      for (final code in languages) code,
    ];
    final unselected = [
      for (final opt in defaultSubtitleLanguageOptions)
        if (!orderedSelected.contains(opt.code)) opt,
    ];

    return _SettingsSubpageScaffold(
      key: const Key('ev_phone_subtitle_lang_page'),
      title: '默认字幕',
      backKey: const Key('ev_phone_subtitle_lang_back'),
      onBack: onBack,
      children: [
        if (error != null)
          _StatusBanner(text: error!, tone: PhoneSettingsStatusTone.error),
        const PhoneListHeader(
          title: '自动加载字幕',
          icon: EvIcons.cc,
          margin: EdgeInsets.fromLTRB(20, 4, 20, 12),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: PhoneSegmented<SubtitleAutoMode>(
            items: const [
              (SubtitleAutoMode.always, '自动匹配'),
              (SubtitleAutoMode.foreignOnly, '仅外语'),
              (SubtitleAutoMode.off, '关闭'),
            ],
            selected: autoMode,
            onChanged: onAutoModeChanged,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
          child: Text(autoDesc, style: PhoneText.meta(theme, size: 14)),
        ),
        const PhoneListHeader(title: '首选顺序', icon: EvIcons.sort),
        PhoneListCard(
          children: [
            for (var i = 0; i < orderedSelected.length; i++)
              ConstrainedBox(
                key: Key('ev_phone_sub_lang_selected_${orderedSelected[i]}'),
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${i + 1}',
                          style: PhoneText.meta(theme, size: 15),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          subtitleLanguageLabel(orderedSelected[i]),
                          style: PhoneText.body(
                            theme,
                            size: 16,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (i > 0)
                        PhonePressScale(
                          pressedScale: 0.97,
                          child: GestureDetector(
                            key: Key('ev_phone_sub_lang_up_${orderedSelected[i]}'),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _moveLanguage(i, -1),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: EvIcon(
                                EvIcons.arrowUp,
                                size: 18,
                                color: theme.ink,
                                active: false,
                              ),
                            ),
                          ),
                        ),
                      if (i < orderedSelected.length - 1)
                        PhonePressScale(
                          pressedScale: 0.97,
                          child: GestureDetector(
                            key: Key(
                              'ev_phone_sub_lang_down_${orderedSelected[i]}',
                            ),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _moveLanguage(i, 1),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: EvIcon(
                                EvIcons.arrowDown,
                                size: 18,
                                color: theme.ink,
                                active: false,
                              ),
                            ),
                          ),
                        ),
                      if (orderedSelected.length > 1)
                        PhonePressScale(
                          pressedScale: 0.97,
                          child: GestureDetector(
                            key: Key(
                              'ev_phone_sub_lang_remove_${orderedSelected[i]}',
                            ),
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _toggleLanguage(orderedSelected[i]),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: EvIcon(
                                EvIcons.x,
                                size: 18,
                                color: PhoneColors.mutedFg(theme),
                                active: false,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (unselected.isNotEmpty) ...[
          const PhoneListHeader(title: '添加语言', icon: EvIcons.globe),
          PhoneListCard(
            children: [
              for (final opt in unselected)
                PhonePressScale(
                  pressedScale: 0.97,
                  child: GestureDetector(
                    key: Key('ev_phone_sub_lang_add_${opt.code}'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _toggleLanguage(opt.code),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 56),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                opt.label,
                                style: PhoneText.body(theme, size: 16),
                              ),
                            ),
                            Text(
                              '添加',
                              style: PhoneText.meta(
                                theme,
                                size: 14,
                                color: PhoneColors.brand(theme),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Subtitle Sources subpage
// ---------------------------------------------------------------------------

class PhoneSubtitleSourcesSettingsPage extends StatefulWidget {
  const PhoneSubtitleSourcesSettingsPage({
    super.key,
    required this.enabledSources,
    required this.assrtConfigured,
    required this.openSubtitlesConfigured,
    required this.loadingSecrets,
    this.busy = false,
    this.notice,
    this.error,
    this.onBack,
    this.onToggleSource,
    this.onSaveSecret,
  });

  final Set<SubtitleSource> enabledSources;
  final bool assrtConfigured;
  final bool openSubtitlesConfigured;
  final bool loadingSecrets;
  final bool busy;
  final String? notice;
  final String? error;
  final VoidCallback? onBack;
  final ValueChanged<SubtitleSource>? onToggleSource;
  final Future<bool> Function(SecretKind kind, String? value)? onSaveSecret;

  @override
  State<PhoneSubtitleSourcesSettingsPage> createState() =>
      _PhoneSubtitleSourcesSettingsPageState();
}

class _PhoneSubtitleSourcesSettingsPageState
    extends State<PhoneSubtitleSourcesSettingsPage> {
  final _assrtCtrl = TextEditingController();
  final _openSubsCtrl = TextEditingController();

  @override
  void dispose() {
    _assrtCtrl.dispose();
    _openSubsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save(SecretKind kind, TextEditingController ctrl) async {
    final ok = await widget.onSaveSecret?.call(kind, ctrl.text) ?? false;
    if (ok && mounted) ctrl.clear();
  }

  Future<void> _clear(SecretKind kind, TextEditingController ctrl) async {
    final ok = await widget.onSaveSecret?.call(kind, null) ?? false;
    if (ok && mounted) ctrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    const sources = [
      (SubtitleSource.xunlei, '迅雷字幕', '无需密钥'),
      (SubtitleSource.assrt, '射手网 assrt', '需要射手网密钥'),
      (SubtitleSource.openSubtitles, 'OpenSubtitles', '需要密钥'),
      (SubtitleSource.anime, '动画字幕组', '北宇治、SweetSub、Jimaku、Kitsunekko'),
    ];
    return _SettingsSubpageScaffold(
      key: const Key('ev_phone_subtitle_sources_page'),
      title: '字幕来源',
      backKey: const Key('ev_phone_subtitle_sources_back'),
      onBack: widget.onBack,
      children: [
        const PhoneListHeader(
          title: '在线检索来源',
          icon: EvIcons.globe,
          margin: EdgeInsets.fromLTRB(20, 4, 20, 12),
        ),
        PhoneListCard(
          children: [
            for (final (src, label, sub) in sources)
              ConstrainedBox(
                key: Key('ev_phone_sub_source_${src.name}'),
                constraints: const BoxConstraints(minHeight: 62),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label, style: PhoneText.body(theme, size: 16)),
                            const SizedBox(height: 2),
                            Text(sub, style: PhoneText.meta(theme, size: 14)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      PhoneSwitch(
                        value: widget.enabledSources.contains(src),
                        onChanged: (_) => widget.onToggleSource?.call(src),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        const PhoneListHeader(title: '来源密钥', icon: EvIcons.key),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            _SecretEditorBlock(
              keyPrefix: 'ev_phone_secret_assrt',
              title: '射手网密钥',
              configured: widget.assrtConfigured,
              loading: widget.loadingSecrets,
              busy: widget.busy,
              controller: _assrtCtrl,
              onSave: () => _save(SecretKind.assrt, _assrtCtrl),
              onClear: () => _clear(SecretKind.assrt, _assrtCtrl),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: _SecretEditorBlock(
                keyPrefix: 'ev_phone_secret_opensubtitles',
                title: 'OpenSubtitles API Key',
                configured: widget.openSubtitlesConfigured,
                loading: widget.loadingSecrets,
                busy: widget.busy,
                controller: _openSubsCtrl,
                onSave: () => _save(SecretKind.openSubtitles, _openSubsCtrl),
                onClear: () => _clear(SecretKind.openSubtitles, _openSubsCtrl),
              ),
            ),
          ],
        ),
        if (widget.error != null)
          _StatusBanner(text: widget.error!, tone: PhoneSettingsStatusTone.error),
        if (widget.notice != null)
          _StatusBanner(text: widget.notice!, tone: PhoneSettingsStatusTone.ok),
      ],
    );
  }
}

class _SecretEditorBlock extends StatelessWidget {
  const _SecretEditorBlock({
    required this.keyPrefix,
    required this.title,
    required this.configured,
    required this.loading,
    required this.busy,
    required this.controller,
    required this.onSave,
    required this.onClear,
  });

  final String keyPrefix;
  final String title;
  final bool configured;
  final bool loading;
  final bool busy;
  final TextEditingController controller;
  final VoidCallback onSave;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final statusText = loading ? '读取中…' : (configured ? '已配置' : '未配置');
    final statusColor = loading
        ? PhoneColors.mutedFg(theme)
        : (configured
              ? PhoneColors.success(theme)
              : PhoneColors.warning(theme));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: PhoneText.body(theme, size: 16, weight: FontWeight.w600),
              ),
            ),
            Text(
              statusText,
              key: Key('${keyPrefix}_status'),
              style: PhoneText.meta(
                theme,
                size: 14,
                weight: FontWeight.w600,
                color: statusColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _PhoneSettingsField(
          key: Key('${keyPrefix}_input'),
          label: '密钥（仅存本机钥匙串，不回显明文）',
          controller: controller,
          obscureText: true,
          hintText: configured ? '已配置，输入新密钥可覆盖' : '输入密钥',
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: PhoneButton(
                key: Key('${keyPrefix}_save'),
                label: '保存密钥',
                icon: EvIcons.check,
                height: 44,
                style: PhoneButtonStyle.secondary,
                expand: true,
                onTap: busy ? null : onSave,
              ),
            ),
            if (configured) ...[
              const SizedBox(width: 10),
              PhoneButton(
                key: Key('${keyPrefix}_clear'),
                label: '清除',
                height: 44,
                style: PhoneButtonStyle.ghost,
                onTap: busy ? null : onClear,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3. AI Translation subpage
// ---------------------------------------------------------------------------

class PhoneAiSettingsPage extends StatefulWidget {
  const PhoneAiSettingsPage({
    super.key,
    required this.baseUrl,
    required this.model,
    required this.apiKeyConfigured,
    required this.loadingSecrets,
    this.saving = false,
    this.notice,
    this.error,
    this.onBack,
    this.onSaveEndpoint,
    this.onSaveApiKey,
  });

  final String baseUrl;
  final String model;
  final bool apiKeyConfigured;
  final bool loadingSecrets;
  final bool saving;
  final String? notice;
  final String? error;
  final VoidCallback? onBack;
  final Future<bool> Function(String address, String model)? onSaveEndpoint;
  final Future<bool> Function(String? value)? onSaveApiKey;

  @override
  State<PhoneAiSettingsPage> createState() => _PhoneAiSettingsPageState();
}

class _PhoneAiSettingsPageState extends State<PhoneAiSettingsPage> {
  late final _urlCtrl = TextEditingController(text: widget.baseUrl);
  late final _modelCtrl = TextEditingController(text: widget.model);
  final _keyCtrl = TextEditingController();

  @override
  void didUpdateWidget(PhoneAiSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.baseUrl != widget.baseUrl &&
        _urlCtrl.text == oldWidget.baseUrl) {
      _urlCtrl.text = widget.baseUrl;
    }
    if (oldWidget.model != widget.model && _modelCtrl.text == oldWidget.model) {
      _modelCtrl.text = widget.model;
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _modelCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveEndpoint() async {
    await widget.onSaveEndpoint?.call(_urlCtrl.text, _modelCtrl.text);
  }

  Future<void> _saveKey() async {
    final ok = await widget.onSaveApiKey?.call(_keyCtrl.text) ?? false;
    if (ok && mounted) _keyCtrl.clear();
  }

  Future<void> _clearKey() async {
    final ok = await widget.onSaveApiKey?.call(null) ?? false;
    if (ok && mounted) _keyCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    return _SettingsSubpageScaffold(
      key: const Key('ev_phone_ai_page'),
      title: 'AI 翻译',
      backKey: const Key('ev_phone_ai_back'),
      onBack: widget.onBack,
      children: [
        const PhoneListHeader(
          title: '翻译服务',
          icon: EvIcons.spark,
          margin: EdgeInsets.fromLTRB(20, 4, 20, 12),
        ),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PhoneSettingsField(
                  key: const Key('ev_phone_ai_url_input'),
                  label: '服务地址（OpenAI 兼容）',
                  controller: _urlCtrl,
                  hintText: defaultTranslationBaseUrl,
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 14),
                _PhoneSettingsField(
                  key: const Key('ev_phone_ai_model_input'),
                  label: '模型名称',
                  controller: _modelCtrl,
                  hintText: defaultTranslationModel,
                ),
                const SizedBox(height: 16),
                PhoneButton(
                  key: const Key('ev_phone_ai_save_btn'),
                  label: widget.saving ? '正在保存…' : '保存地址与模型',
                  icon: EvIcons.check,
                  style: PhoneButtonStyle.primary,
                  expand: true,
                  onTap: widget.saving ? null : _saveEndpoint,
                ),
              ],
            ),
          ],
        ),
        const PhoneListHeader(title: '翻译密钥', icon: EvIcons.key),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            _SecretEditorBlock(
              keyPrefix: 'ev_phone_ai_key',
              title: 'API Key',
              configured: widget.apiKeyConfigured,
              loading: widget.loadingSecrets,
              busy: widget.saving,
              controller: _keyCtrl,
              onSave: _saveKey,
              onClear: _clearKey,
            ),
          ],
        ),
        if (widget.error != null)
          _StatusBanner(text: widget.error!, tone: PhoneSettingsStatusTone.error),
        if (widget.notice != null)
          _StatusBanner(text: widget.notice!, tone: PhoneSettingsStatusTone.ok),
      ],
    );
  }
}

/// Pure-UI snapshot of the AI lookup connection test row, computed by
/// `PhoneSettingsView` from `logic/settings/settings_state.dart`.
@immutable
class PhoneAiLookupTestDisplay {
  const PhoneAiLookupTestDisplay({
    required this.subtitle,
    this.statusLabel,
    this.tone = PhoneSettingsStatusTone.neutral,
    this.isError = false,
    this.testing = false,
    this.hasResult = false,
    this.sampleSource,
    this.sampleTranslation,
    this.availableModels = const [],
  });

  final String subtitle;
  final String? statusLabel;
  final PhoneSettingsStatusTone tone;
  final bool isError;
  final bool testing;
  final bool hasResult;
  final String? sampleSource;
  final String? sampleTranslation;
  final List<String> availableModels;
}

/// Reusable "AI 查词" settings group embedded in `设置 → 外语学习` on phone.
/// Reuses [_PhoneSettingsField], [_SecretEditorBlock], and [_StatusBanner];
/// receives test presentation and origin-bound draft hooks from
/// `PhoneSettingsView` so this page stays free of `logic/` imports.
class PhoneAiLookupSection extends StatefulWidget {
  const PhoneAiLookupSection({
    super.key,
    required this.baseUrl,
    required this.model,
    required this.apiKeyConfigured,
    required this.loadingSecrets,
    this.savingEndpoint = false,
    this.busy = false,
    this.describeTest,
    this.notice,
    this.error,
    this.onSaveEndpoint,
    this.onSaveApiKey,
    this.onBindKeyDraft,
    this.onClearKeyDraft,
    this.onSyncKeyDraft,
    this.onTestConnection,
    this.onClearTest,
  });

  final String baseUrl;
  final String model;
  final bool apiKeyConfigured;
  final bool loadingSecrets;
  final bool savingEndpoint;
  final bool busy;
  final PhoneAiLookupTestDisplay Function({required bool dirty})? describeTest;
  final String? notice;
  final String? error;
  final Future<bool> Function(String address, String model)? onSaveEndpoint;
  final Future<bool> Function(String? value)? onSaveApiKey;
  final void Function(String? origin)? onBindKeyDraft;
  final VoidCallback? onClearKeyDraft;
  final bool Function({
    required String? previousOrigin,
    required String? currentOrigin,
    required bool blocked,
  })?
  onSyncKeyDraft;
  final Future<void> Function(String address, String model)? onTestConnection;
  final VoidCallback? onClearTest;

  @override
  State<PhoneAiLookupSection> createState() => _PhoneAiLookupSectionState();
}

class _PhoneAiLookupSectionState extends State<PhoneAiLookupSection> {
  late final _urlCtrl = TextEditingController(text: widget.baseUrl);
  late final _modelCtrl = TextEditingController(text: widget.model);
  final _keyCtrl = TextEditingController();
  bool _draftBound = false;
  late String _lastObservedUrl = widget.baseUrl;
  late String _lastObservedModel = widget.model;
  String? _urlError;
  String? _modelError;

  String? get _savedOrigin => parseTranslationBaseUrl(widget.baseUrl)?.origin;

  @override
  void initState() {
    super.initState();
    _urlCtrl.addListener(_onFieldChanged);
    _modelCtrl.addListener(_onFieldChanged);
    _keyCtrl.addListener(_onKeyChanged);
  }

  @override
  void didUpdateWidget(PhoneAiLookupSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.baseUrl != widget.baseUrl &&
        _urlCtrl.text.trim() == oldWidget.baseUrl) {
      _urlCtrl.text = widget.baseUrl;
      _lastObservedUrl = widget.baseUrl;
    }
    if (oldWidget.model != widget.model &&
        _modelCtrl.text.trim() == oldWidget.model) {
      _modelCtrl.text = widget.model;
      _lastObservedModel = widget.model;
    }
    final oldOrigin = parseTranslationBaseUrl(oldWidget.baseUrl)?.origin;
    final currentOrigin = _savedOrigin;
    final addressChanged = _urlCtrl.text.trim() != widget.baseUrl;
    final shouldClear =
        widget.onSyncKeyDraft?.call(
          previousOrigin: oldOrigin,
          currentOrigin: currentOrigin,
          blocked: addressChanged || currentOrigin == null,
        ) ??
        (addressChanged || currentOrigin == null || oldOrigin != currentOrigin);
    if (shouldClear) {
      _draftBound = false;
      _keyCtrl.clear();
    }
  }

  @override
  void dispose() {
    _urlCtrl.removeListener(_onFieldChanged);
    _modelCtrl.removeListener(_onFieldChanged);
    _keyCtrl.removeListener(_onKeyChanged);
    _urlCtrl.dispose();
    _modelCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  void _onKeyChanged() {
    if (_keyCtrl.text.isEmpty) {
      _draftBound = false;
      widget.onClearKeyDraft?.call();
      return;
    }
    final addressChanged = _urlCtrl.text.trim() != widget.baseUrl;
    final origin = _savedOrigin;
    if (addressChanged || origin == null) {
      _draftBound = false;
      widget.onClearKeyDraft?.call();
      return;
    }
    if (!_draftBound) {
      _draftBound = true;
      widget.onBindKeyDraft?.call(origin);
    }
  }

  void _onFieldChanged() {
    final nextUrl = _urlCtrl.text;
    final nextModel = _modelCtrl.text;
    final changed = nextUrl != _lastObservedUrl || nextModel != _lastObservedModel;
    _lastObservedUrl = nextUrl;
    _lastObservedModel = nextModel;
    if (changed) {
      widget.onClearTest?.call();
      if (_urlError != null || _modelError != null) {
        _urlError = null;
        _modelError = null;
      }
      final addressChanged = nextUrl.trim() != widget.baseUrl;
      final origin = _savedOrigin;
      if (addressChanged) {
        final shouldClear =
            widget.onSyncKeyDraft?.call(
              previousOrigin: origin,
              currentOrigin: origin,
              blocked: true,
            ) ??
            true;
        if (shouldClear) {
          _draftBound = false;
          _keyCtrl.clear();
        }
      }
    }
    if (mounted) setState(() {});
  }

  bool _validateFields() {
    final address = _urlCtrl.text.trim();
    final model = _modelCtrl.text.trim();
    final validUrl = parseTranslationBaseUrl(address) != null;
    setState(() {
      _urlError = validUrl ? null : '请输入有效的服务地址';
      _modelError = model.isEmpty ? '请输入模型名称' : null;
    });
    return validUrl && model.isNotEmpty;
  }

  Future<void> _saveEndpoint() async {
    if (!_validateFields()) return;
    await widget.onSaveEndpoint?.call(
      _urlCtrl.text.trim(),
      _modelCtrl.text.trim(),
    );
  }

  Future<void> _saveKey() async {
    final ok = await widget.onSaveApiKey?.call(_keyCtrl.text) ?? false;
    if (ok && mounted) {
      _draftBound = false;
      widget.onClearKeyDraft?.call();
      _keyCtrl.clear();
    }
  }

  Future<void> _clearKey() async {
    final ok = await widget.onSaveApiKey?.call(null) ?? false;
    if (ok && mounted) {
      _draftBound = false;
      widget.onClearKeyDraft?.call();
      _keyCtrl.clear();
    }
  }

  Future<void> _runTest() async {
    if (!_validateFields()) return;
    await widget.onTestConnection?.call(
      _urlCtrl.text.trim(),
      _modelCtrl.text.trim(),
    );
  }

  void _pickSuggestedModel(String modelName) {
    _modelCtrl.text = modelName;
    _lastObservedModel = modelName;
    setState(() => _modelError = null);
    widget.onClearTest?.call();
    unawaited(_saveEndpoint());
    unawaited(_runTest());
  }

  Widget _buildTestBlock(EvTheme theme, {required bool dirty}) {
    final display =
        widget.describeTest?.call(dirty: dirty) ??
        PhoneAiLookupTestDisplay(
          subtitle: !widget.apiKeyConfigured
              ? '先填写密钥'
              : '连一次接口并试译一句，确认地址、模型和密钥都对${dirty ? '（测的是输入框里还没保存的值）' : ''}',
        );
    final canTest =
        !display.testing &&
        widget.apiKeyConfigured &&
        !widget.savingEndpoint &&
        !widget.loadingSecrets &&
        widget.onTestConnection != null;
    final statusColor = phoneStatusToneColor(theme, display.tone);

    return Padding(
      key: const Key('ev_phone_ai_lookup_test_block'),
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '连接测试',
                  style: PhoneText.body(
                    theme,
                    size: 16,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              if (display.statusLabel != null)
                Text(
                  display.statusLabel!,
                  key: const Key('ev_phone_ai_lookup_test_status'),
                  style: PhoneText.meta(
                    theme,
                    size: 14,
                    weight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            display.subtitle,
            key: const Key('ev_phone_ai_lookup_test_subtitle'),
            style: PhoneText.meta(
              theme,
              size: 14,
              color: display.isError
                  ? PhoneColors.destructive(theme)
                  : PhoneColors.mutedFg(theme),
            ),
          ),
          if (display.sampleSource != null &&
              display.sampleTranslation != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const Key('ev_phone_ai_lookup_test_sample'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.isPaper
                    ? PhoneColors.muted(theme)
                    : PhoneColors.secondary(theme),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: theme.line, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    display.sampleSource!,
                    style: PhoneText.meta(theme, size: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    display.sampleTranslation!,
                    style: PhoneText.body(
                      theme,
                      size: 14,
                      weight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (display.availableModels.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              key: const Key('ev_phone_ai_lookup_test_models'),
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final m in display.availableModels)
                  EvChip(
                    key: Key('ev_phone_ai_lookup_model_$m'),
                    label: m,
                    onPressed: () => _pickSuggestedModel(m),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Opacity(
            opacity: canTest ? 1.0 : 0.45,
            child: PhoneButton(
              key: const Key('ev_phone_ai_lookup_test_btn'),
              label: display.testing
                  ? '测试中…'
                  : (display.hasResult ? '重新测试' : '连接测试'),
              icon: EvIcons.refresh,
              height: 44,
              style: PhoneButtonStyle.secondary,
              expand: true,
              onTap: canTest ? () => unawaited(_runTest()) : null,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final addressChanged = _urlCtrl.text.trim() != widget.baseUrl;
    final modelChanged = _modelCtrl.text.trim() != widget.model;
    final dirty = addressChanged || modelChanged;
    final savedOrigin = parseTranslationBaseUrl(widget.baseUrl)?.origin;
    final keyBlocked =
        widget.busy || widget.savingEndpoint || addressChanged || savedOrigin == null;

    return Column(
      key: const Key('ev_phone_ai_lookup_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PhoneListHeader(title: 'AI 查词', icon: EvIcons.spark),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PhoneSettingsField(
                    key: const Key('ev_phone_ai_lookup_url_input'),
                    label: '服务地址（OpenAI 兼容）',
                    controller: _urlCtrl,
                    hintText: defaultTranslationBaseUrl,
                    keyboardType: TextInputType.url,
                  ),
                  if (_urlError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _urlError!,
                      style: PhoneText.meta(
                        theme,
                        size: 14,
                        color: PhoneColors.destructive(theme),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  _PhoneSettingsField(
                    key: const Key('ev_phone_ai_lookup_model_input'),
                    label: '模型',
                    controller: _modelCtrl,
                    hintText: defaultTranslationModel,
                  ),
                  if (_modelError != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      _modelError!,
                      style: PhoneText.meta(
                        theme,
                        size: 14,
                        color: PhoneColors.destructive(theme),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  PhoneButton(
                    key: const Key('ev_phone_ai_lookup_save_btn'),
                    label: widget.savingEndpoint ? '正在保存…' : '保存地址与模型',
                    icon: EvIcons.check,
                    height: 44,
                    style: PhoneButtonStyle.secondary,
                    expand: true,
                    onTap: widget.savingEndpoint || widget.busy
                        ? null
                        : () => unawaited(_saveEndpoint()),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SecretEditorBlock(
                    keyPrefix: 'ev_phone_ai_lookup_key',
                    title: '密钥',
                    configured: widget.apiKeyConfigured,
                    loading: widget.loadingSecrets,
                    busy: keyBlocked,
                    controller: _keyCtrl,
                    onSave: () => unawaited(_saveKey()),
                    onClear: () => unawaited(_clearKey()),
                  ),
                  if (addressChanged || savedOrigin == null) ...[
                    const SizedBox(height: 8),
                    Text(
                      '服务地址尚未保存，请先保存地址与模型再填写密钥',
                      style: PhoneText.meta(
                        theme,
                        size: 14,
                        color: PhoneColors.warning(theme),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _buildTestBlock(theme, dirty: dirty),
          ],
        ),
        if (widget.error != null)
          _StatusBanner(text: widget.error!, tone: PhoneSettingsStatusTone.error),
        if (widget.notice != null)
          _StatusBanner(text: widget.notice!, tone: PhoneSettingsStatusTone.ok),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 4. NAS Connection subpage
// ---------------------------------------------------------------------------

@immutable
class PhoneNasSettingsState {
  const PhoneNasSettingsState({
    this.statusLabel = '未配置',
    this.statusTone = PhoneSettingsStatusTone.warn,
    this.statusDetail = '直连 NAS 读写片子同目录字幕（片名.zh.ass）',
    this.credentialsConfigured = false,
    this.initialHost = '',
    this.initialShare = '',
    this.initialEmbyRoot = '/mnt/media',
    this.initialDirectory = '',
    this.busy = false,
    this.notice,
    this.error,
  });

  final String statusLabel;
  final PhoneSettingsStatusTone statusTone;
  final String statusDetail;
  final bool credentialsConfigured;
  final String initialHost;
  final String initialShare;
  final String initialEmbyRoot;
  final String initialDirectory;
  final bool busy;
  final String? notice;
  final String? error;
}

class PhoneNasSettingsPage extends StatefulWidget {
  const PhoneNasSettingsPage({
    super.key,
    required this.state,
    this.onBack,
    this.onSave,
    this.onVerify,
    this.onClear,
  });

  final PhoneNasSettingsState state;
  final VoidCallback? onBack;
  final Future<bool> Function({
    required String host,
    required String share,
    required String embyRoot,
    required String directory,
    String? username,
    String? password,
  })?
  onSave;
  final Future<void> Function()? onVerify;
  final Future<bool> Function()? onClear;

  @override
  State<PhoneNasSettingsPage> createState() => _PhoneNasSettingsPageState();
}

class _PhoneNasSettingsPageState extends State<PhoneNasSettingsPage> {
  late final _hostCtrl = TextEditingController(text: widget.state.initialHost);
  late final _shareCtrl = TextEditingController(
    text: widget.state.initialShare,
  );
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  late final _embyRootCtrl = TextEditingController(
    text: widget.state.initialEmbyRoot,
  );
  late final _dirCtrl = TextEditingController(
    text: widget.state.initialDirectory,
  );

  @override
  void didUpdateWidget(PhoneNasSettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.initialHost.isEmpty &&
        widget.state.initialHost.isNotEmpty &&
        _hostCtrl.text.isEmpty) {
      _hostCtrl.text = widget.state.initialHost;
    }
    if (oldWidget.state.initialShare.isEmpty &&
        widget.state.initialShare.isNotEmpty &&
        _shareCtrl.text.isEmpty) {
      _shareCtrl.text = widget.state.initialShare;
    }
    if (oldWidget.state.initialEmbyRoot != widget.state.initialEmbyRoot &&
        (_embyRootCtrl.text.isEmpty || _embyRootCtrl.text == '/mnt/media')) {
      _embyRootCtrl.text = widget.state.initialEmbyRoot;
    }
    if (oldWidget.state.initialDirectory.isEmpty &&
        widget.state.initialDirectory.isNotEmpty &&
        _dirCtrl.text.isEmpty) {
      _dirCtrl.text = widget.state.initialDirectory;
    }
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _shareCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _embyRootCtrl.dispose();
    _dirCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ok =
        await widget.onSave?.call(
          host: _hostCtrl.text,
          share: _shareCtrl.text,
          embyRoot: _embyRootCtrl.text,
          directory: _dirCtrl.text,
          username: _userCtrl.text.trim().isEmpty ? null : _userCtrl.text,
          password: _passCtrl.text.isEmpty ? null : _passCtrl.text,
        ) ??
        false;
    if (ok && mounted) {
      _passCtrl.clear();
    }
  }

  Future<void> _clear() async {
    final ok = await widget.onClear?.call() ?? false;
    if (ok && mounted) {
      _hostCtrl.clear();
      _shareCtrl.clear();
      _userCtrl.clear();
      _passCtrl.clear();
      _dirCtrl.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    final st = widget.state;
    final toneColor = phoneStatusToneColor(theme, st.statusTone);
    return _SettingsSubpageScaffold(
      key: const Key('ev_phone_nas_page'),
      title: 'NAS 连接',
      backKey: const Key('ev_phone_nas_back'),
      onBack: widget.onBack,
      children: [
        // Status & verification summary card
        PhoneListCard(
          key: const Key('ev_phone_nas_status_card'),
          padding: const EdgeInsets.all(16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: toneColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        st.statusLabel,
                        key: const Key('ev_phone_nas_status_label'),
                        style: PhoneText.body(
                          theme,
                          size: 17,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      st.credentialsConfigured ? '凭据已配置' : '凭据未配置',
                      key: const Key('ev_phone_nas_cred_status'),
                      style: PhoneText.meta(
                        theme,
                        size: 14,
                        color: st.credentialsConfigured
                            ? PhoneColors.success(theme)
                            : PhoneColors.mutedFg(theme),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  st.statusDetail,
                  key: const Key('ev_phone_nas_status_detail'),
                  style: PhoneText.meta(
                    theme,
                    size: 14,
                    color: st.statusTone == PhoneSettingsStatusTone.error
                        ? PhoneColors.destructive(theme)
                        : PhoneColors.mutedFg(theme),
                  ),
                ),
              ],
            ),
          ],
        ),
        const PhoneListHeader(title: 'SMB 共享配置', icon: EvIcons.server),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _PhoneSettingsField(
                  key: const Key('ev_phone_nas_host'),
                  label: 'NAS 地址（可带端口，如 192.168.1.2:445）',
                  controller: _hostCtrl,
                  hintText: '192.168.1.2',
                  keyboardType: TextInputType.url,
                ),
                const SizedBox(height: 14),
                _PhoneSettingsField(
                  key: const Key('ev_phone_nas_share'),
                  label: '共享文件夹',
                  controller: _shareCtrl,
                  hintText: 'Media',
                ),
                const SizedBox(height: 14),
                _PhoneSettingsField(
                  key: const Key('ev_phone_nas_username'),
                  label: '用户名',
                  controller: _userCtrl,
                  hintText: st.credentialsConfigured ? '已配置，留空保持不变' : 'SMB 用户名',
                ),
                const SizedBox(height: 14),
                _PhoneSettingsField(
                  key: const Key('ev_phone_nas_password'),
                  label: '密码（仅存本机钥匙串，不回显明文）',
                  controller: _passCtrl,
                  obscureText: true,
                  hintText: st.credentialsConfigured ? '已配置，留空保持不变' : 'SMB 密码',
                ),
                const SizedBox(height: 14),
                _PhoneSettingsField(
                  key: const Key('ev_phone_nas_emby_root'),
                  label: 'Emby 媒体根路径',
                  controller: _embyRootCtrl,
                  hintText: '/mnt/media',
                ),
                const SizedBox(height: 14),
                _PhoneSettingsField(
                  key: const Key('ev_phone_nas_dir'),
                  label: '对应 NAS 路径（可选）',
                  controller: _dirCtrl,
                  hintText: 'Media/',
                ),
                const SizedBox(height: 18),
                PhoneButton(
                  key: const Key('ev_phone_nas_save_btn'),
                  label: st.busy ? '处理中…' : '保存配置',
                  icon: EvIcons.check,
                  style: PhoneButtonStyle.primary,
                  expand: true,
                  onTap: st.busy ? null : _save,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: PhoneButton(
                        key: const Key('ev_phone_nas_verify_btn'),
                        label: '验证读写',
                        icon: EvIcons.refresh,
                        style: PhoneButtonStyle.secondary,
                        expand: true,
                        onTap: st.busy ? null : () => widget.onVerify?.call(),
                      ),
                    ),
                    const SizedBox(width: 10),
                    PhoneButton(
                      key: const Key('ev_phone_nas_clear_btn'),
                      label: '清除配置',
                      style: PhoneButtonStyle.ghost,
                      onTap: st.busy ? null : _clear,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
        if (st.error != null)
          _StatusBanner(text: st.error!, tone: PhoneSettingsStatusTone.error),
        if (st.notice != null)
          _StatusBanner(text: st.notice!, tone: PhoneSettingsStatusTone.ok),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Learning Mode subpage
// ---------------------------------------------------------------------------

class PhoneLearningModeSettingsPage extends StatelessWidget {
  const PhoneLearningModeSettingsPage({
    super.key,
    required this.autoSaveWord,
    required this.focusTags,
    this.error,
    this.onBack,
    this.onToggleAutoSave,
    this.onToggleFocusTag,
  });

  final bool autoSaveWord;
  final Set<ExamTag> focusTags;
  final String? error;
  final VoidCallback? onBack;
  final ValueChanged<bool>? onToggleAutoSave;
  final ValueChanged<ExamTag>? onToggleFocusTag;

  @override
  Widget build(BuildContext context) {
    final theme = EvTheme.of(context);
    return _SettingsSubpageScaffold(
      key: const Key('ev_phone_learning_mode_page'),
      title: '学习模式',
      backKey: const Key('ev_phone_learning_mode_back'),
      onBack: onBack,
      children: [
        if (error != null)
          _StatusBanner(text: error!, tone: PhoneSettingsStatusTone.error),
        const PhoneListHeader(
          title: '查词与收藏',
          icon: EvIcons.lang,
          margin: EdgeInsets.fromLTRB(20, 4, 20, 12),
        ),
        PhoneListCard(
          children: [
            ConstrainedBox(
              key: const Key('ev_phone_learning_auto_save'),
              constraints: const BoxConstraints(minHeight: 62),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '点词自动加入生词本',
                            style: PhoneText.body(theme, size: 16),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '播放时点词查释义自动收藏到生词本',
                            style: PhoneText.meta(theme, size: 14),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    PhoneSwitch(
                      value: autoSaveWord,
                      onChanged: onToggleAutoSave,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const PhoneListHeader(title: '重点词表', icon: EvIcons.tag),
        PhoneListCard(
          padding: const EdgeInsets.all(16),
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '查词卡只高亮选中词表的考试标签；柯林斯星级与词频始终显示',
                  style: PhoneText.meta(theme, size: 14),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final tag in ExamTag.values)
                      PhonePressScale(
                        enabled: onToggleFocusTag != null,
                        pressedScale: 0.96,
                        releaseDuration: const Duration(milliseconds: 300),
                        releaseCurve: EvCurves.spring,
                        child: AnimatedScale(
                          scale: focusTags.contains(tag) ? 1.04 : 1.0,
                          duration: PhoneMotion.resolve(
                            context,
                            const Duration(milliseconds: 300),
                          ),
                          curve: EvCurves.spring,
                          child: EvChip(
                            key: Key('ev_phone_exam_tag_${tag.name}'),
                            label: tag.label,
                            selected: focusTags.contains(tag),
                            onPressed: () => onToggleFocusTag?.call(tag),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
