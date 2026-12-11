import 'package:flutter/widgets.dart';
import 'package:moonfin/embyview/ui/components/components.dart';
import 'package:moonfin/embyview/ui/focus/focus.dart';
import 'package:moonfin/embyview/ui/icons/ev_icons.dart';
import 'package:moonfin/embyview/ui/theme/ev_controls.dart';
import 'package:moonfin/embyview/ui/theme/ev_primitives.dart';
import 'package:moonfin/embyview/ui/theme/ev_scale.dart';
import 'package:moonfin/embyview/ui/theme/ev_theme.dart';

/// Initial state for the 「焦点与浮层」 demo inside [EvComponentGalleryPage].
enum EvGalleryFocusDemoMode { none, button, fence }

/// Debug-only component gallery mirroring `vComps` in `mockups/proto/proto.js`.
/// Displays every shared component across normal / focused / active states so
/// Cinema/Paper × Desktop/Big-screen can be verified side by side against the
/// mockup.
class EvComponentGalleryPage extends StatefulWidget {
  const EvComponentGalleryPage({
    super.key,
    this.scrollController,
    this.focusDemoMode = EvGalleryFocusDemoMode.none,
    this.focusDemoOnly = false,
    this.onRegisterFocusSnapshotPrep,
  });

  final ScrollController? scrollController;
  final EvGalleryFocusDemoMode focusDemoMode;
  final bool focusDemoOnly;
  final ValueChanged<VoidCallback>? onRegisterFocusSnapshotPrep;

  @override
  State<EvComponentGalleryPage> createState() => _EvComponentGalleryPageState();
}

class _EvComponentGalleryPageState extends State<EvComponentGalleryPage> {
  final FocusNode _openFenceBtnNode = FocusNode(debugLabel: 'gallery_open_fence_btn');
  final FocusNode _demoPlayNode = FocusNode(debugLabel: 'gallery_demo_play_btn');
  final FocusNode _demoFavNode = FocusNode(debugLabel: 'gallery_demo_fav_btn');
  final FocusNode _demoMenuNode = FocusNode(debugLabel: 'gallery_demo_menu_btn');
  final FocusNode _selectedFenceOptionNode = FocusNode(
    debugLabel: 'gallery_fence_selected_option',
  );

  bool _fenceOpen = false;
  bool _demoFavorite = true;
  int _selectedSortIndex = 1;
  String _lastIntentText = '方向键移动焦点 · 鼠标移动隐藏焦点框';

  static const List<String> _sortOptions = [
    '默认排序',
    '最新上映',
    '高分优先',
    '片名排序',
  ];

  @override
  void initState() {
    super.initState();
    _fenceOpen = widget.focusDemoMode == EvGalleryFocusDemoMode.fence;
    widget.onRegisterFocusSnapshotPrep?.call(_assertDemoFocus);
    if (widget.focusDemoMode != EvGalleryFocusDemoMode.none) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _assertDemoFocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _assertDemoFocus();
        });
      });
    }
  }

  void _assertDemoFocus() {
    if (!mounted) return;
    EvFocusModality.maybeControllerOf(context)?.enterKeyboardMode();
    if (widget.focusDemoMode == EvGalleryFocusDemoMode.button) {
      _openFenceBtnNode.requestFocus();
    } else if (widget.focusDemoMode == EvGalleryFocusDemoMode.fence) {
      _selectedFenceOptionNode.requestFocus();
    }
  }

  @override
  void dispose() {
    _openFenceBtnNode.dispose();
    _demoPlayNode.dispose();
    _demoFavNode.dispose();
    _demoMenuNode.dispose();
    _selectedFenceOptionNode.dispose();
    super.dispose();
  }

  void _openFence() {
    setState(() {
      _fenceOpen = true;
      _lastIntentText = '围栏弹层已打开：焦点落在当前选中项，按 Esc 返回';
    });
  }

  void _closeFence() {
    if (!_fenceOpen) return;
    setState(() {
      _fenceOpen = false;
      _lastIntentText = '围栏弹层已关闭：焦点已还给打开按钮';
    });
  }

  void _recordIntent(String label) {
    setState(() => _lastIntentText = label);
  }

  Widget _buildFocusDemoSection(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final isKeyboard = EvFocusModality.isKeyboardMode(context);

    return _GallerySpecSection(
      title: '焦点与浮层',
      codeName: 'EvFocusRoot · EvFocusFence',
      description:
          '鼠标移动时隐藏焦点框，按方向键或遥控器立即显示。打开围栏弹层后，焦点自动落到当前选中项，方向键锁在弹层内不漏出，按 Esc 关闭并把焦点还给打开按钮。',
      wideContent: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: s.rem(0.75),
            runSpacing: s.rem(0.75),
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              EvPlayButton(
                key: const Key('gallery_focus_demo_play'),
                progress: 0.45,
                tooltip: '演示播放钮',
                focusNode: _demoPlayNode,
                onPressed: () => _recordIntent('已触发：播放'),
              ),
              EvToggleIconButton.favorite(
                key: const Key('gallery_focus_demo_fav'),
                value: _demoFavorite,
                focusNode: _demoFavNode,
                onChanged: (v) {
                  setState(() {
                    _demoFavorite = v;
                    _lastIntentText = v ? '已触发：收藏' : '已触发：取消收藏';
                  });
                },
              ),
              EvChip(
                key: const Key('gallery_focus_demo_menu'),
                label: '筛选菜单 (F)',
                focusNode: _demoMenuNode,
                onPressed: () => _recordIntent('已触发：菜单（海报墙筛选）'),
              ),
              EvChip(
                key: const Key('gallery_focus_demo_open_fence'),
                label: '打开围栏弹层',
                selected: _fenceOpen,
                focusNode: _openFenceBtnNode,
                onPressed: _openFence,
              ),
            ],
          ),
          SizedBox(height: s.rem(1.0)),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: s.rem(1.0),
              vertical: s.rem(0.75),
            ),
            decoration: BoxDecoration(
              color: t.fill,
              borderRadius: BorderRadius.circular(s.rem(0.75)),
              border: Border.all(color: t.line, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '当前输入模式：${isKeyboard ? '键盘 / 遥控器（显示焦点）' : '鼠标（隐藏焦点）'} · 当前排序：${_sortOptions[_selectedSortIndex]}',
                  style: t.bodyStyle(
                    s.isBig ? s.fontAux : s.fontBody,
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
                SizedBox(height: s.rem(0.375)),
                Text(
                  _lastIntentText,
                  style: t.bodyStyle(
                    s.isBig ? s.fontAux : s.font(0.875),
                    color: t.ink2,
                  ),
                ),
                SizedBox(height: s.rem(0.5)),
                Text(
                  '按键意图：返回 (Esc / Back / B) · 长按返回 (回首页) · 切分区 ([ ] / PageUp·Down / LB·RB / 频道±) · 菜单 (F / Menu / Y)',
                  style: t.bodyStyle(
                    s.isBig ? s.fontAux : s.font(0.875),
                    color: t.ink3,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFenceOverlay(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);

    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: EvModalScrim(
            key: const Key('gallery_focus_fence_scrim'),
            color: t.isPaper
                ? const Color.fromRGBO(20, 20, 19, 0.24)
                : const Color.fromRGBO(0, 0, 0, 0.56),
            onDismiss: _closeFence,
          ),
        ),
        Center(
          child: EvFocusFence(
            key: const Key('gallery_focus_fence'),
            returnFocusNode: _openFenceBtnNode,
            onDismiss: _closeFence,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: s.rem(s.isBig ? 28.0 : 26.0),
              ),
              child: EvGlass(
                borderRadius: BorderRadius.circular(s.rem(1.25)),
                padding: EdgeInsets.all(s.rem(1.5)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '排序方式（围栏弹层）',
                      style: t.bodyStyle(
                        s.fontTitle,
                        fontWeight: FontWeight.w600,
                        color: t.ink,
                      ),
                    ),
                    SizedBox(height: s.rem(0.375)),
                    Text(
                      '打开时焦点落到当前选中项；方向键锁在弹层内，按 Esc 关闭并还焦点。',
                      style: t.bodyStyle(
                        s.isBig ? s.fontAux : s.font(0.875),
                        color: t.ink3,
                        height: 1.5,
                      ),
                    ),
                    SizedBox(height: s.rem(1.0)),
                    Wrap(
                      spacing: s.rem(0.625),
                      runSpacing: s.rem(0.625),
                      children: [
                        for (var i = 0; i < _sortOptions.length; i++)
                          EvChip(
                            key: Key('gallery_fence_option_$i'),
                            label: _sortOptions[i],
                            selected: i == _selectedSortIndex,
                            focusNode: i == _selectedSortIndex
                                ? _selectedFenceOptionNode
                                : null,
                            onPressed: () {
                              setState(() {
                                _selectedSortIndex = i;
                                _fenceOpen = false;
                                _lastIntentText =
                                    '已选「${_sortOptions[i]}」，焦点已还给打开按钮';
                              });
                            },
                          ),
                      ],
                    ),
                    SizedBox(height: s.rem(1.25)),
                    Align(
                      alignment: Alignment.centerRight,
                      child: EvChip(
                        key: const Key('gallery_fence_close'),
                        label: '关闭 (Esc)',
                        onPressed: _closeFence,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);

    final mainContent = SingleChildScrollView(
      key: const Key('ev_component_gallery_scroll'),
      controller: widget.scrollController,
      padding: EdgeInsets.fromLTRB(
        s.gutter,
        s.rem(s.isBig ? 4.5 : 6.0),
        s.gutter,
        s.rem(5.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.focusDemoOnly) ...[
            Text(
              '焦点与浮层',
              style: t.displayStyle(s.font(2.75), color: t.ink),
            ),
            SizedBox(height: s.rem(0.75)),
            _buildFocusDemoSection(context),
          ] else ...[
            Text(
              '组件',
              style: t.displayStyle(s.font(2.75), color: t.ink),
            ),
            SizedBox(height: s.rem(0.75)),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: s.rem(46.0)),
              child: Text(
                '页面只拼装下面这些组件；尺寸、焦点、按下和开启的样子只在这里定一次，换页面不重写。切到「大屏」看同一批组件的大屏尺寸。焦点一律实心白底深色图标（纸面主题、不在画面上时反过来：深墨底浅色图标）。',
                style: t.bodyStyle(s.font(1.0), color: t.ink3, height: 1.6),
              ),
            ),
            SizedBox(height: s.rem(2.5)),
            _GallerySpecSection(
              title: '播放钮',
              codeName: 'PlayButton',
              description:
                  '外圈是进度环，看到哪一眼就知道；不再展开「► · 41m」文字，剩余时间放在提示和读屏标签里。',
              cells: [
                _GalleryCell(
                  label: '没看过',
                  child: EvPlayButton(
                    progress: 0,
                    tooltip: '播放',
                    onPressed: () {},
                  ),
                ),
                _GalleryCell(
                  label: '看到一半',
                  child: EvPlayButton(
                    progress: 0.62,
                    tooltip: '继续播放 · 剩 9 分钟',
                    onPressed: () {},
                  ),
                ),
                _GalleryCell(
                  label: '焦点',
                  child: EvPlayButton(
                    progress: 0.62,
                    tooltip: '继续播放 · 剩 9 分钟',
                    previewFocused: true,
                    onPressed: () {},
                  ),
                ),
              ],
            ),
            _GallerySpecSection(
              title: '圆形图标钮',
              codeName: 'IconButton',
              description:
                  '所有图标操作同一尺寸（桌面 3.25rem、大屏 2.5rem），图标桌面 1.625rem、大屏 1.25rem；影院主题是圆形，纸面主题跟纸面按钮一样是圆角方形。从头播放：缺口在左上的逆时针圆箭头，实心箭头，中间实心播放三角。',
              cells: [
                _GalleryCell(
                  label: '从头播放',
                  child: EvIconButton.restart(onPressed: () {}),
                ),
                _GalleryCell(
                  label: '详情',
                  child: EvIconButton(
                    icon: EvIcons.info,
                    tooltip: '详情',
                    onPressed: () {},
                  ),
                ),
                _GalleryCell(
                  label: '焦点',
                  child: EvIconButton.restart(
                    previewFocused: true,
                    onPressed: () {},
                  ),
                ),
              ],
            ),
            _GallerySpecSection(
              title: '开关钮',
              codeName: 'ToggleIconButton',
              description: '按一下切换，焦点留在原处。收藏开启是红心，已看开启是陶土色实心底。',
              cells: [
                _GalleryCell(
                  label: '收藏',
                  child: EvToggleIconButton.favorite(
                    value: false,
                    onChanged: (_) {},
                  ),
                ),
                _GalleryCell(
                  label: '已收藏',
                  child: EvToggleIconButton.favorite(
                    value: true,
                    onChanged: (_) {},
                  ),
                ),
                _GalleryCell(
                  label: '标为已看',
                  child: EvToggleIconButton.watched(
                    value: false,
                    onChanged: (_) {},
                  ),
                ),
                _GalleryCell(
                  label: '已看',
                  child: EvToggleIconButton.watched(
                    value: true,
                    onChanged: (_) {},
                  ),
                ),
                _GalleryCell(
                  label: '焦点',
                  child: EvToggleIconButton.favorite(
                    value: true,
                    previewFocused: true,
                    onChanged: (_) {},
                  ),
                ),
              ],
            ),
            _GallerySpecSection(
              title: '下载钮',
              codeName: 'DownloadButton',
              description:
                  '下载中外圈走进度；下好变绿；再按一次变垃圾桶确认删除，3 秒不按自动退回。按完焦点不丢。',
              cells: [
                _GalleryCell(
                  label: '未下载',
                  child: EvDownloadButton(
                    phase: EvDownloadPhase.idle,
                    onStartDownload: () {},
                  ),
                ),
                _GalleryCell(
                  label: '下载中 42%',
                  child: EvDownloadButton(
                    phase: EvDownloadPhase.downloading,
                    progress: 0.42,
                    onDownloadingTap: () {},
                  ),
                ),
                _GalleryCell(
                  label: '已下载',
                  child: EvDownloadButton(
                    phase: EvDownloadPhase.downloaded,
                    sizeLabel: '4.2 GB',
                    onConfirmDelete: () {},
                  ),
                ),
                _GalleryCell(
                  label: '再按删除',
                  child: EvDownloadButton(
                    phase: EvDownloadPhase.armedDelete,
                    sizeLabel: '4.2 GB',
                    onConfirmDelete: () {},
                  ),
                ),
                _GalleryCell(
                  label: '焦点',
                  child: EvDownloadButton(
                    phase: EvDownloadPhase.downloaded,
                    sizeLabel: '4.2 GB',
                    previewFocused: true,
                    onConfirmDelete: () {},
                  ),
                ),
              ],
            ),
            _GallerySpecSection(
              title: '媒体操作行',
              codeName: 'MediaActions',
              description:
                  '首页大图、空格一瞥共用：► ↺（有进度才有）ⓘ ♥ 下载。遥控器 ← → 依次走，► 上再按 ← 开左栏。大图不轮播，显示第一排焦点那部片：↓ 到第一排 ← → 换片，↑ 回这排按钮。',
              wideContent: _MediaActionsBackdropPreview(
                child: EvMediaActions(
                  progress: 0.62,
                  playTooltip: '继续播放 · S1 E9 · 剩 9 分钟',
                  onPlay: () {},
                  onRestart: () {},
                  onInfo: () {},
                  isFavorite: true,
                  onToggleFavorite: (_) {},
                  downloadPhase: EvDownloadPhase.idle,
                  onStartDownload: () {},
                ),
              ),
            ),
            _GallerySpecSection(
              title: '播放器底栏钮',
              codeName: 'PlayerBarButton',
              description:
                  '高度统一（桌面 3.5rem、大屏 2.875rem），图标桌面 2rem、大屏 1.5rem。左边放信息：播放 详情 选集 章节 人物 学习；右边放影音：Anime4K 倍速 字幕 音轨，桌面再加音量 画中画 全屏。锁定钮单独浮在屏幕左边中间。',
              wideContent: _PlayerOsdPreview(
                children: [
                  _GalleryCell(
                    label: '图标',
                    darkSurface: true,
                    child: EvPlayerBarButton(
                      icon: EvIcons.info,
                      tooltip: '详情',
                      onPressed: () {},
                    ),
                  ),
                  _GalleryCell(
                    label: '图标 + 当前值',
                    darkSurface: true,
                    child: EvPlayerBarButton(
                      icon: EvIcons.cc,
                      label: '中文',
                      tooltip: '字幕',
                      onPressed: () {},
                    ),
                  ),
                  _GalleryCell(
                    label: '开启',
                    darkSurface: true,
                    child: EvPlayerBarButton(
                      icon: EvIcons.a4k,
                      active: true,
                      tooltip: 'Anime4K 已开',
                      onPressed: () {},
                    ),
                  ),
                  _GalleryCell(
                    label: '焦点',
                    darkSurface: true,
                    child: EvPlayerBarButton(
                      icon: EvIcons.cc,
                      label: '中文',
                      tooltip: '字幕',
                      previewFocused: true,
                      onPressed: () {},
                    ),
                  ),
                ],
              ),
            ),
            _GallerySpecSection(
              title: '标签',
              codeName: 'Chip',
              description: '筛选、搜索建议、字幕语言共用。选中是实心底，数量是弱化小字。',
              cells: [
                _GalleryCell(
                  label: '常态',
                  child: EvChip(label: '科幻', onPressed: () {}),
                ),
                _GalleryCell(
                  label: '选中',
                  child: EvChip(label: '科幻', selected: true, onPressed: () {}),
                ),
                _GalleryCell(
                  label: '带数量',
                  child: EvChip(label: '4K', count: 128, onPressed: () {}),
                ),
                _GalleryCell(
                  label: '焦点',
                  child: EvChip(
                    label: '科幻',
                    previewFocused: true,
                    onPressed: () {},
                  ),
                ),
              ],
            ),
            _GallerySpecSection(
              title: '货架表头',
              codeName: 'ShelfHeader',
              description:
                  '衬线标题 + 小字说明（新增用绿色 +N）；右边一条位置滑块（8rem 长、亮色滑块）和「查看全部」，和标题同一条线。横排底下不再放拖动条；海报获得焦点时下面不再出片名。',
              wideContent: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: s.rem(40.0)),
                child: EvShelfHeader(
                  title: '继续观看',
                  newBadge: '+3 新',
                  sliderOffset: 0.20,
                  sliderFraction: 0.35,
                  onShowAll: () {},
                ),
              ),
            ),
            _GallerySpecSection(
              title: '类型面板项',
              codeName: 'GenreItem',
              description:
                  '侧栏旁边单独一块毛玻璃，间距 8px；三列等宽。顶行「全部××」加粗带箭头，右边一颗「随便看看」随机钮；焦点实心胶囊、深色字。',
              wideContent: EvGenrePanel(
                allItem: EvGenreItem.all(
                  label: '全部电影',
                  previewFocused: true,
                  onPressed: () {},
                ),
                shuffleItem: EvGenreItem.shuffle(onPressed: () {}),
                genreItems: [
                  EvGenreItem(label: '科幻', onPressed: () {}),
                  EvGenreItem(
                    label: '动作',
                    previewFocused: true,
                    onPressed: () {},
                  ),
                  EvGenreItem(label: '爱情', onPressed: () {}),
                ],
              ),
            ),
            _buildFocusDemoSection(context),
          ],
        ],
      ),
    );

    return Actions(
      actions: <Type, Action<Intent>>{
        EvPrevZoneIntent: CallbackAction<EvPrevZoneIntent>(
          onInvoke: (_) {
            _recordIntent('已触发意图：切换上一个分区');
            return null;
          },
        ),
        EvNextZoneIntent: CallbackAction<EvNextZoneIntent>(
          onInvoke: (_) {
            _recordIntent('已触发意图：切换下一个分区');
            return null;
          },
        ),
        EvMenuIntent: CallbackAction<EvMenuIntent>(
          onInvoke: (_) {
            _recordIntent('已触发意图：菜单（海报墙筛选）');
            return null;
          },
        ),
        EvBackHoldIntent: CallbackAction<EvBackHoldIntent>(
          onInvoke: (_) {
            _recordIntent('已触发意图：长按返回（回首页）');
            return null;
          },
        ),
      },
      child: ColoredBox(
        color: t.bg,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: _fenceOpen,
              child: mainContent,
            ),
            if (_fenceOpen) _buildFenceOverlay(context),
          ],
        ),
      ),
    );
  }
}

class _GallerySpecSection extends StatelessWidget {
  const _GallerySpecSection({
    required this.title,
    required this.codeName,
    required this.description,
    this.cells,
    this.wideContent,
  });

  final String title;
  final String codeName;
  final String description;
  final List<Widget>? cells;
  final Widget? wideContent;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);
    final leftW = s.rem(s.isBig ? 12.0 : 16.0);
    final colGap = s.rem(s.isBig ? 1.5 : 2.5);

    return Container(
      padding: EdgeInsets.symmetric(vertical: s.rem(1.75)),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line, width: 1)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: leftW,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: t.bodyStyle(
                    s.fontTitle,
                    fontWeight: FontWeight.w600,
                    color: t.ink,
                  ),
                ),
                SizedBox(height: s.rem(0.25)),
                Text(
                  codeName,
                  style: TextStyle(
                    fontFamily: 'Menlo',
                    fontFamilyFallback: const ['SF Mono', 'monospace'],
                    fontSize: s.isBig ? s.fontAux : s.font(0.875),
                    fontWeight: FontWeight.w500,
                    color: t.ink3,
                    decoration: TextDecoration.none,
                  ),
                ),
                SizedBox(height: s.rem(0.5)),
                Text(
                  description,
                  style: t.bodyStyle(
                    s.isBig ? s.fontAux : s.fontBody,
                    color: t.ink3,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: colGap),
          Expanded(
            child: wideContent ??
                Wrap(
                  spacing: s.rem(s.isBig ? 1.25 : 2.0),
                  runSpacing: s.rem(s.isBig ? 1.0 : 1.25),
                  crossAxisAlignment: WrapCrossAlignment.start,
                  children: cells ?? const [],
                ),
          ),
        ],
      ),
    );
  }
}

class _GalleryCell extends StatelessWidget {
  const _GalleryCell({
    required this.label,
    required this.child,
    this.darkSurface = false,
  });

  final String label;
  final Widget child;
  final bool darkSurface;

  @override
  Widget build(BuildContext context) {
    final t = EvTheme.of(context);
    final s = EvScale.of(context);

    return ConstrainedBox(
      constraints: BoxConstraints(minWidth: s.rem(s.isBig ? 4.25 : 5.0)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: s.rem(4.0)),
            child: Align(
              alignment: Alignment.center,
              widthFactor: 1.0,
              child: child,
            ),
          ),
          SizedBox(height: s.rem(0.75)),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: t.bodyStyle(
              s.isBig ? s.fontAux : s.font(0.875),
              color: darkSurface
                  ? const Color.fromRGBO(245, 245, 247, 0.60)
                  : t.ink3,
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaActionsBackdropPreview extends StatelessWidget {
  const _MediaActionsBackdropPreview({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: s.rem(40.0)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(s.rem(1.25)),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: [
                Color(0xFF2D4359),
                Color(0xFF1F2B38),
                Color(0xFF0E1117),
              ],
            ),
          ),
          child: Container(
            padding: EdgeInsets.fromLTRB(
              s.rem(2.0),
              s.rem(3.5),
              s.rem(2.0),
              s.rem(2.0),
            ),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.fromRGBO(0, 0, 0, 0.10),
                  Color.fromRGBO(0, 0, 0, 0.70),
                ],
              ),
            ),
            child: EvOnImage(child: child),
          ),
        ),
      ),
    );
  }
}

class _PlayerOsdPreview extends StatelessWidget {
  const _PlayerOsdPreview({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final s = EvScale.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: s.rem(1.5),
        vertical: s.rem(1.25),
      ),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0B0D),
        borderRadius: BorderRadius.circular(s.rem(1.25)),
      ),
      child: IconTheme(
        data: const IconThemeData(color: Color(0xFFFFFFFF)),
        child: Wrap(
          spacing: s.rem(s.isBig ? 1.25 : 2.0),
          runSpacing: s.rem(1.25),
          children: children,
        ),
      ),
    );
  }
}
