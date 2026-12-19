import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lc;
import 'package:shadcn_ui/shadcn_ui.dart';

import '../app/state.dart';
import '../app/theme.dart';
import '../protocol/models.dart';
import '../utils/bento_grid.dart';
import 'icon_mapper.dart';

/// Space Black Magic Keyboard with a 4x3 (max 12 cells) Tetris-like Bento canvas:
/// - Normal mode: tap any keycap to trigger Mac actions (1x1 up to 4x3 sizes)
/// - Edit mode: drag keycaps to move/swap, drag bottom-right handle to resize (1x1..4x3)
///   with strict zero-overlap collision detection and live snap ghost preview.
class DeckPanel extends StatefulWidget {
  final CouchPadController controller;
  final bool editMode;
  final VoidCallback onToggleEditMode;
  final VoidCallback onOpenConnect;

  const DeckPanel({
    super.key,
    required this.controller,
    required this.editMode,
    required this.onToggleEditMode,
    required this.onOpenConnect,
  });

  @override
  State<DeckPanel> createState() => _DeckPanelState();
}

class _DeckPanelState extends State<DeckPanel> {
  final PageController _pageController = PageController();
  int _selectedTab = 0;

  // Live drag / resize preview state in 4x3 Bento edit mode
  String? _activeTileId;
  bool _isResizing = false;
  DeckTile? _previewTile;
  bool _previewValid = true;
  Offset _dragAccum = Offset.zero;

  List<ActionGroupModel> get _visibleGroups => widget.controller.groups
      .where((g) => g.id != 'builtins')
      .toList(growable: false);

  int get _tabCount =>
      widget.controller.groups.isEmpty ? 0 : _visibleGroups.length + 1;

  @override
  void didUpdateWidget(covariant DeckPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.editMode && _selectedTab != 0) {
      _selectedTab = 0;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    }
    if (_selectedTab >= _tabCount && _tabCount > 0) {
      _selectedTab = 0;
      if (_pageController.hasClients) {
        _pageController.jumpToPage(0);
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _selectTab(int idx) {
    if (idx == _selectedTab || widget.editMode) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedTab = idx);
    _pageController.animateToPage(
      idx,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _openAddActionSheet() async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (ctx, _) {
            final placed =
                widget.controller.deckTiles.map((t) => t.actionId).toSet();
            final available = widget.controller.allActions
                .where((a) => !placed.contains(a.id))
                .toList(growable: false);

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.65,
              ),
              decoration: BoxDecoration(
                color: CouchColors.bgPanel,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
                border: Border(top: BorderSide(color: CouchColors.borderStrong)),
              ),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: CouchColors.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '添加电脑端快捷键到 4×3 主控台',
                    style: TextStyle(
                      color: CouchColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '所有动作均由 Mac config.yaml 实时同步，支持 Agent 自定义新增',
                    style: TextStyle(
                        color: CouchColors.textSecondary, fontSize: 11.5),
                  ),
                  const SizedBox(height: 14),
                  if (available.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text(
                          '当前配置中的动作均已在主控台\n编辑电脑端 desktop/config.yaml（或让你的 Agent 添加）即可实时同步',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: CouchColors.textMuted,
                            fontSize: 12,
                            height: 1.5,
                          ),
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: available.map((item) {
                            return GestureDetector(
                              onTap: () async {
                                HapticFeedback.lightImpact();
                                final ok = await widget.controller
                                    .addTileToDeck(item.id);
                                if (ok && ctx.mounted) {
                                  Navigator.of(ctx).pop();
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 9),
                                decoration: BoxDecoration(
                                  color: CouchColors.keycapBottom,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                      color: CouchColors.borderOnKeycap),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(mapCouchIcon(item.icon),
                                        size: 14,
                                        color: CouchColors.onKeycap),
                                    const SizedBox(width: 6),
                                    Text(
                                      item.label,
                                      style: TextStyle(
                                        color: CouchColors.onKeycap,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Icon(lc.LucideIcons.plus,
                                        size: 13,
                                        color: CouchColors.appleBlue),
                                  ],
                                ),
                              ),
                            );
                          }).toList(growable: false),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    if (c.groups.isEmpty) {
      return _buildEmptyState();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        children: [
          // Top bar: Edit toolbar OR minimalist Apple tab bar
          SizedBox(
            height: 32,
            child: widget.editMode ? _buildEditToolbar() : _buildTabStrip(),
          ),
          const SizedBox(height: 8),
          // Recessed MacBook keyboard well containing 4x3 custom Bento deck + 10pt partition + 46pt Mac function row
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: CouchColors.current.brightness == Brightness.light
                      ? const [Color(0xFF191A1C), Color(0xFF161718)]
                      : const [Color(0xFF0C0C0E), Color(0xFF0A0A0C)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: widget.editMode
                      ? CouchColors.appleBlue.withValues(alpha: 0.55)
                      : CouchColors.borderOnKeycap,
                ),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ClipRect(
                      child: PageView.builder(
                        controller: _pageController,
                        physics: widget.editMode
                            ? const NeverScrollableScrollPhysics()
                            : const PageScrollPhysics(),
                        onPageChanged: (idx) {
                          if (idx != _selectedTab) {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedTab = idx);
                          }
                        },
                        itemCount: _tabCount,
                        itemBuilder: (context, idx) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: idx == 0
                                ? _buildBentoCanvas()
                                : _buildGroupGrid(_visibleGroups[idx - 1].items),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Authentic 46pt MacBook bottom function row: tab / delete / return / caps + inverted-T arrows
                  Opacity(
                    opacity: c.isConnected ? 1.0 : 0.42,
                    child: SizedBox(
                      height: 46,
                      child: Row(
                        children: [
                          Expanded(
                            flex: 12,
                            child: _MacFunctionKey(
                              label: 'tab',
                              fontSize: 10.5,
                              cornerGlyph: _MacCornerGlyph.tab,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_tab'),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            flex: 15,
                            child: _MacFunctionKey(
                              label: 'delete',
                              fontSize: 10.5,
                              cornerGlyph: _MacCornerGlyph.delete,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_backspace'),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            flex: 17,
                            child: _MacFunctionKey(
                              label: 'return',
                              fontSize: 10.5,
                              cornerGlyph: _MacCornerGlyph.ret,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_return'),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            flex: 13,
                            child: _MacFunctionKey(
                              label: 'caps',
                              fontSize: 10.5,
                              cornerGlyph: _MacCornerGlyph.caps,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_capslock'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          // Inverted-T Arrow Cluster (21.5pt half-height caps, 3pt gaps)
                          Expanded(
                            flex: 10,
                            child: _MacArrowKey(
                              direction: _ArrowDir.left,
                              bottomAlignedWithFullHitArea: true,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_left'),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            flex: 10,
                            child: Column(
                              children: [
                                Expanded(
                                  child: _MacArrowKey(
                                    direction: _ArrowDir.up,
                                    enabled: c.isConnected,
                                    onTap: () => c.triggerAction('__key_up'),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Expanded(
                                  child: _MacArrowKey(
                                    direction: _ArrowDir.down,
                                    enabled: c.isConnected,
                                    onTap: () => c.triggerAction('__key_down'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            flex: 10,
                            child: _MacArrowKey(
                              direction: _ArrowDir.right,
                              bottomAlignedWithFullHitArea: true,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_right'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabStrip() {
    final visible = _visibleGroups;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: _tabCount,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (context, idx) {
        final active = idx == _selectedTab;
        final label = idx == 0 ? '主控台' : visible[idx - 1].name;
        return GestureDetector(
          onTap: () => _selectTab(idx),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active ? CouchColors.tabActiveBg : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: active ? CouchColors.textPrimary : CouchColors.textMuted,
                fontSize: 12,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEditToolbar() {
    return Row(
      children: [
        Text(
          '4×3 自由编排 · 拖动移位 / 拖右下角缩放',
          style: TextStyle(
            color: CouchColors.appleBlue,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        _ToolbarChip(
          icon: lc.LucideIcons.plus,
          label: '添加',
          onTap: _openAddActionSheet,
        ),
        const SizedBox(width: 6),
        _ToolbarChip(
          icon: lc.LucideIcons.rotateCcw,
          label: '重置',
          onTap: () {
            HapticFeedback.selectionClick();
            widget.controller.resetDeckToDefault();
          },
        ),
        const SizedBox(width: 6),
        _ToolbarChip(
          label: '完成',
          primary: true,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onToggleEditMode();
          },
        ),
      ],
    );
  }

  /// 4 columns x 3 rows interactive Bento canvas supporting 1x1..4x3 tiles.
  Widget _buildBentoCanvas() {
    final c = widget.controller;
    final tiles = c.deckTiles;
    final byId = c.actionById;

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 7.0;
        final cellW =
            (constraints.maxWidth - gap * (BentoGridEngine.cols - 1)) /
                BentoGridEngine.cols;
        final cellH =
            (constraints.maxHeight - gap * (BentoGridEngine.rows - 1)) /
                BentoGridEngine.rows;

        Rect rectFor(DeckTile t) => Rect.fromLTWH(
              t.x * (cellW + gap),
              t.y * (cellH + gap),
              t.w * cellW + (t.w - 1) * gap,
              t.h * cellH + (t.h - 1) * gap,
            );

        return Stack(
          clipBehavior: Clip.none,
          children: [
            // Background 4x3 recessed slot guides (subtle recessed sockets in normal mode, crisp slots in edit mode)
            for (int r = 0; r < BentoGridEngine.rows; r++)
              for (int col = 0; col < BentoGridEngine.cols; col++)
                Positioned(
                  left: col * (cellW + gap),
                  top: r * (cellH + gap),
                  width: cellW,
                  height: cellH,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: widget.editMode
                          ? null
                          : LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: CouchColors.current.brightness ==
                                      Brightness.light
                                  ? const [
                                      Color(0xFF0E0F11),
                                      Color(0xFF121315),
                                    ]
                                  : const [
                                      Color(0xFF08080A),
                                      Color(0xFF0C0C0E),
                                    ],
                            ),
                      color: widget.editMode ? CouchColors.editSlotBg : null,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: widget.editMode
                            ? CouchColors.editSlotBorder
                            : Colors.white.withValues(
                                alpha: CouchColors.current.brightness ==
                                        Brightness.light
                                    ? 0.05
                                    : 0.035),
                        width: 0.65,
                      ),
                    ),
                  ),
                ),

            // Live collision-checked snap ghost during drag/resize
            if (widget.editMode && _previewTile != null)
              Positioned.fromRect(
                rect: rectFor(_previewTile!),
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 60),
                    decoration: BoxDecoration(
                      color: (_previewValid
                              ? CouchColors.appleBlue
                              : CouchColors.appleRed)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: _previewValid
                            ? CouchColors.appleBlue
                            : CouchColors.appleRed,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ),

            // Actual keycap tiles
            for (final tile in tiles)
              if (byId[tile.actionId] != null)
                _buildPositionedTile(
                  tile: tile,
                  item: byId[tile.actionId]!,
                  rect: rectFor(tile),
                  cellW: cellW,
                  cellH: cellH,
                  gap: gap,
                ),
          ],
        );
      },
    );
  }

  Widget _buildPositionedTile({
    required DeckTile tile,
    required ActionItemModel item,
    required Rect rect,
    required double cellW,
    required double cellH,
    required double gap,
  }) {
    final isBeingEdited = _activeTileId == tile.actionId;

    return AnimatedPositioned(
      key: ValueKey('bento-${tile.actionId}'),
      duration: isBeingEdited
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      child: widget.editMode
          ? _buildEditableTile(tile, item, cellW + gap, cellH + gap)
          : _MagicKeycap(
              item: item,
              w: tile.w,
              h: tile.h,
              enabled: widget.controller.isConnected,
              onTap: () {
                HapticFeedback.lightImpact();
                widget.controller.triggerAction(item.id);
              },
              onLongPress: () {
                HapticFeedback.mediumImpact();
                widget.onToggleEditMode();
              },
            ),
    );
  }

  Widget _buildEditableTile(
    DeckTile tile,
    ActionItemModel item,
    double stepX,
    double stepY,
  ) {
    final isActive = _activeTileId == tile.actionId;
    final sizeLabel = '${tile.w}×${tile.h}';

    return GestureDetector(
      // Drag tile body to move or swap (strictly non-overlapping)
      onPanStart: (_) {
        HapticFeedback.selectionClick();
        setState(() {
          _activeTileId = tile.actionId;
          _isResizing = false;
          _dragAccum = Offset.zero;
          _previewTile = tile;
          _previewValid = true;
        });
      },
      onPanUpdate: (d) {
        if (_isResizing || _activeTileId != tile.actionId) return;
        _dragAccum += d.delta;
        final dxCells = (_dragAccum.dx / stepX).round();
        final dyCells = (_dragAccum.dy / stepY).round();
        final candX = (tile.x + dxCells).clamp(0, BentoGridEngine.cols - tile.w);
        final candY = (tile.y + dyCells).clamp(0, BentoGridEngine.rows - tile.h);
        final cand = tile.copyWith(x: candX, y: candY);
        final res = BentoGridEngine.tryMove(
            widget.controller.deckTiles, tile.actionId, candX, candY);
        if (_previewTile?.x != cand.x || _previewTile?.y != cand.y) {
          HapticFeedback.selectionClick();
        }
        setState(() {
          _previewTile = cand;
          _previewValid = res != null;
        });
      },
      onPanEnd: (_) {
        if (!_isResizing && _previewTile != null) {
          final res = BentoGridEngine.tryMove(
            widget.controller.deckTiles,
            tile.actionId,
            _previewTile!.x,
            _previewTile!.y,
          );
          if (res != null) {
            widget.controller.updateDeckTiles(res);
          }
        }
        setState(() {
          _activeTileId = null;
          _previewTile = null;
          _dragAccum = Offset.zero;
        });
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Opacity(
            opacity: isActive ? 0.55 : 1.0,
            child: _MagicKeycap(
              item: item,
              w: tile.w,
              h: tile.h,
              enabled: true,
              editBadge: sizeLabel,
              onTap: () {},
            ),
          ),
          // Top-left remove button
          Positioned(
            top: 3,
            left: 3,
            child: GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                widget.controller.removeTileFromDeck(tile.actionId);
              },
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: CouchColors.removeBadgeBg,
                  shape: BoxShape.circle,
                  border: Border.all(color: CouchColors.borderOnKeycap),
                ),
                child: Icon(lc.LucideIcons.minus,
                    size: 11, color: CouchColors.appleRed),
              ),
            ),
          ),
          // Bottom-right tactile resize handle (1x1 up to 4x3, zero overlap)
          Positioned(
            right: 0,
            bottom: 0,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) {
                HapticFeedback.selectionClick();
                setState(() {
                  _activeTileId = tile.actionId;
                  _isResizing = true;
                  _dragAccum = Offset.zero;
                  _previewTile = tile;
                  _previewValid = true;
                });
              },
              onPanUpdate: (d) {
                if (!_isResizing || _activeTileId != tile.actionId) return;
                _dragAccum += d.delta;
                final dw = (_dragAccum.dx / stepX).round();
                final dh = (_dragAccum.dy / stepY).round();
                final cand =
                    BentoGridEngine.computeFourWayResizeCandidate(tile, dw, dh);
                final res = BentoGridEngine.tryResizeRect(
                  widget.controller.deckTiles,
                  tile.actionId,
                  cand.x,
                  cand.y,
                  cand.w,
                  cand.h,
                );
                if (_previewTile?.x != cand.x ||
                    _previewTile?.y != cand.y ||
                    _previewTile?.w != cand.w ||
                    _previewTile?.h != cand.h) {
                  HapticFeedback.selectionClick();
                }
                setState(() {
                  _previewTile = cand;
                  _previewValid = res != null;
                });
              },
              onPanEnd: (_) {
                if (_isResizing && _previewTile != null) {
                  final res = BentoGridEngine.tryResizeRect(
                    widget.controller.deckTiles,
                    tile.actionId,
                    _previewTile!.x,
                    _previewTile!.y,
                    _previewTile!.w,
                    _previewTile!.h,
                  );
                  if (res != null) {
                    widget.controller.updateDeckTiles(res);
                  }
                }
                setState(() {
                  _activeTileId = null;
                  _isResizing = false;
                  _previewTile = null;
                  _dragAccum = Offset.zero;
                });
              },
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.bottomRight,
                padding: const EdgeInsets.only(right: 4, bottom: 4),
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: CouchColors.appleBlue.withValues(alpha: 0.25),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(4),
                      bottomRight: Radius.circular(6),
                    ),
                    border: Border.all(
                      color: CouchColors.appleBlue.withValues(alpha: 0.8),
                      width: 1,
                    ),
                  ),
                  child: Icon(lc.LucideIcons.moveDiagonal2,
                      size: 9, color: CouchColors.appleBlue),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGroupGrid(List<ActionItemModel> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const cols = 3;
        const gap = 7.0;
        final visibleRows = (items.length / cols).ceil().clamp(1, 3);
        final cellW = (constraints.maxWidth - gap * (cols - 1)) / cols;
        final cellH =
            ((constraints.maxHeight - gap * (visibleRows - 1)) / visibleRows)
                .clamp(48.0, 120.0);
        final ratio = (cellW / cellH).clamp(0.85, 2.4);

        return GridView.builder(
          padding: EdgeInsets.zero,
          physics: const ClampingScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: gap,
            crossAxisSpacing: gap,
            childAspectRatio: ratio,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) {
            final item = items[i];
            return _MagicKeycap(
              item: item,
              w: 1,
              h: 1,
              enabled: widget.controller.isConnected,
              onTap: () {
                HapticFeedback.lightImpact();
                widget.controller.triggerAction(item.id);
              },
            );
          },
        );
      },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: CouchColors.bgPanel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: CouchColors.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(lc.LucideIcons.laptop,
                  color: CouchColors.textPrimary, size: 28),
              const SizedBox(height: 12),
              Text(
                '等待连接 Mac',
                style: TextStyle(
                  color: CouchColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '配对一次后自动记住设备，下次插线或 AWDL 无线即连',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: CouchColors.textSecondary,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              ShadButton(
                onPressed: widget.onOpenConnect,
                leading: const Padding(
                  padding: EdgeInsets.only(right: 6),
                  child: Icon(lc.LucideIcons.qrCode, size: 15),
                ),
                child: const Text('扫码配对设备'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolbarChip extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool primary;
  final VoidCallback onTap;

  const _ToolbarChip({
    this.icon,
    required this.label,
    this.primary = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: primary ? CouchColors.appleBlue : CouchColors.toolbarChipBg,
          borderRadius: BorderRadius.circular(7),
          border: primary
              ? null
              : Border.all(color: CouchColors.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon,
                  size: 12,
                  color: primary ? Colors.white : CouchColors.textPrimary),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: TextStyle(
                color: primary ? Colors.white : CouchColors.textPrimary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Space Black Magic Keyboard scissor-switch keycap adapting cleanly to 1x1..4x3 sizes.
class _MagicKeycap extends StatefulWidget {
  final ActionItemModel item;
  final int w;
  final int h;
  final bool enabled;
  final String? editBadge;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _MagicKeycap({
    required this.item,
    required this.w,
    required this.h,
    required this.enabled,
    this.editBadge,
    required this.onTap,
    this.onLongPress,
  });

  @override
  State<_MagicKeycap> createState() => _MagicKeycapState();
}

class _MagicKeycapState extends State<_MagicKeycap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isVoice =
        widget.item.id == 'voice_input' || widget.item.id == 'kettu_voice';
    final isWide = widget.w >= 2 && widget.h == 1;
    final isLarge = widget.w >= 2 && widget.h >= 2;
    final opacity = widget.enabled ? 1.0 : 0.42;

    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _pressed = true) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              widget.onTap();
            }
          : null,
      onTapCancel: () {
        if (_pressed) setState(() => _pressed = false);
      },
      onLongPress: widget.onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 65),
        curve: Curves.easeOut,
        transform: Matrix4.translationValues(0, _pressed ? 1.6 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: _pressed
                ? [CouchColors.keycapPressed, CouchColors.keycapPressed]
                : (isVoice
                    ? [CouchColors.keycapHeroTop, CouchColors.keycapHeroBottom]
                    : [CouchColors.keycapTop, CouchColors.keycapBottom]),
          ),
          boxShadow: _pressed
              ? const []
              : const [
                  // Ultra-thin 1mm scissor-switch contact shadow (no heavy plastic drop block)
                  BoxShadow(
                    color: Color(0x6B000000),
                    offset: Offset(0, 1.0),
                    blurRadius: 2.0,
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: CustomPaint(
            foregroundPainter: _KeycapRimPainter(
              radius: 8,
              pressed: _pressed,
              isSilver: CouchColors.current.brightness == Brightness.light,
              pressedColor: CouchColors.appleBlue,
            ),
            child: Opacity(
              opacity: opacity,
              child: Stack(
                children: [
                  // Authentic concave keycap dish: slightly darker recessed center, gently raised outer rim
                  if (!_pressed)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: const Alignment(0.0, 0.04),
                            radius: 0.88,
                            stops: const [0.0, 0.62, 1.0],
                            colors: [
                              Colors.black.withValues(
                                  alpha: CouchColors.current.brightness ==
                                          Brightness.light
                                      ? 0.16
                                      : 0.22),
                              Colors.black.withValues(alpha: 0.04),
                              Colors.white.withValues(
                                  alpha: CouchColors.current.brightness ==
                                          Brightness.light
                                      ? 0.045
                                      : 0.032),
                            ],
                          ),
                        ),
                      ),
                    ),
              if (widget.editBadge != null)
                Positioned(
                  top: 4,
                  right: 6,
                  child: Text(
                    widget.editBadge!,
                    style: TextStyle(
                      color: CouchColors.onKeycap.withValues(alpha: 0.55),
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                )
              else if (isVoice)
                Positioned(
                  top: 7,
                  right: 7,
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: CouchColors.orange,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: CouchColors.orange.withValues(alpha: 0.45),
                          blurRadius: 8,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              Center(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final tight = box.maxHeight < 48;
                    final scale = tight ? 0.76 : 1.0;
                    final isTall = widget.w == 1 && widget.h >= 2;
                    final isMega = widget.w >= 3 && widget.h >= 3;
                    final iconSize = (isMega
                            ? 44.0
                            : isLarge
                                ? 36.0
                                : isTall
                                    ? 28.0
                                    : 25.0) *
                        scale;
                    final fontSize = (isMega
                            ? 16.0
                            : isLarge
                                ? 14.5
                                : 12.5) *
                        scale;
                    final gap = (isLarge ? 9.0 : 6.0) * scale;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(5, 0, 5, 1),
                      child: isWide
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  mapCouchIcon(widget.item.icon),
                                  size: (tight ? 16.0 : 22.0),
                                  color: _pressed
                                      ? CouchColors.appleBlue
                                      : (isVoice
                                          ? CouchColors.orange
                                          : CouchColors.onKeycap),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    widget.item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _pressed
                                          ? Colors.white
                                          : CouchColors.onKeycap
                                              .withValues(alpha: 0.94),
                                      fontSize: tight ? 11.5 : 14.5,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                      height: 1.15,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  mapCouchIcon(widget.item.icon),
                                  size: iconSize,
                                  color: _pressed
                                      ? CouchColors.appleBlue
                                      : (isVoice
                                          ? CouchColors.orange
                                          : CouchColors.onKeycap),
                                ),
                                SizedBox(height: gap),
                                Text(
                                  widget.item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _pressed
                                        ? Colors.white
                                        : CouchColors.onKeycap
                                            .withValues(alpha: 0.94),
                                    fontSize: fontSize,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.2,
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                    );
                  },
                ),
              ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _MacCornerGlyph { tab, delete, ret, caps }

enum _ArrowDir { left, up, down, right }

/// Authentic MacBook bottom function keycap (esc, tab, delete, return, quick-type)
/// with Apple-style bottom silk-screened legend & custom-drawn top-right corner glyph.
class _MacFunctionKey extends StatefulWidget {
  final String label;
  final double fontSize;
  final _MacCornerGlyph? cornerGlyph;
  final bool enabled;
  final VoidCallback onTap;

  const _MacFunctionKey({
    required this.label,
    this.fontSize = 11,
    this.cornerGlyph,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_MacFunctionKey> createState() => _MacFunctionKeyState();
}

class _MacFunctionKeyState extends State<_MacFunctionKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _down = false);
              HapticFeedback.selectionClick();
              widget.onTap();
            }
          : null,
      onTapCancel: () {
        if (_down) setState(() => _down = false);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        transform: Matrix4.translationValues(0, _down ? 1.5 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7.5),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: _down
                ? [CouchColors.keycapPressed, CouchColors.keycapPressed]
                : [CouchColors.keycapTop, CouchColors.keycapBottom],
          ),
          boxShadow: _down
              ? const []
              : const [
                  BoxShadow(
                    color: Color(0x6B000000),
                    offset: Offset(0, 1.0),
                    blurRadius: 2.0,
                  ),
                ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7.5),
          child: CustomPaint(
            foregroundPainter: _KeycapRimPainter(
              radius: 7.5,
              pressed: _down,
              isSilver: CouchColors.current.brightness == Brightness.light,
              pressedColor: CouchColors.appleBlue,
            ),
            child: Stack(
              children: [
                // Authentic concave keycap dish: slightly darker recessed center, gently raised outer rim
                if (!_down)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0.0, 0.04),
                          radius: 0.88,
                          stops: const [0.0, 0.62, 1.0],
                          colors: [
                            Colors.black.withValues(
                                alpha: CouchColors.current.brightness ==
                                        Brightness.light
                                    ? 0.15
                                    : 0.20),
                            Colors.black.withValues(alpha: 0.04),
                            Colors.white.withValues(
                                alpha: CouchColors.current.brightness ==
                                        Brightness.light
                                    ? 0.04
                                    : 0.03),
                          ],
                        ),
                      ),
                    ),
                  ),
            if (widget.cornerGlyph != null)
              Positioned(
                top: 4.5,
                right: 5,
                child: SizedBox(
                  width: 9,
                  height: 7,
                  child: CustomPaint(
                    painter: _CornerGlyphPainter(
                      glyph: widget.cornerGlyph!,
                      color: CouchColors.onKeycap.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: widget.cornerGlyph != null
                  ? Alignment.bottomCenter
                  : Alignment.center,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  5,
                  0,
                  5,
                  widget.cornerGlyph != null ? 7 : 0,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      color: _down
                          ? Colors.white
                          : CouchColors.onKeycap.withValues(alpha: 0.92),
                      fontSize: widget.fontSize,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
              ),
            ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Inverted-T MacBook arrow key (half-height 21.5pt cap, with optional full-row hit target for ◀/▶).
class _MacArrowKey extends StatefulWidget {
  final _ArrowDir direction;
  final bool bottomAlignedWithFullHitArea;
  final bool enabled;
  final VoidCallback onTap;

  const _MacArrowKey({
    required this.direction,
    this.bottomAlignedWithFullHitArea = false,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_MacArrowKey> createState() => _MacArrowKeyState();
}

class _MacArrowKeyState extends State<_MacArrowKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final cap = AnimatedContainer(
      duration: const Duration(milliseconds: 55),
      height: widget.bottomAlignedWithFullHitArea ? 21.5 : double.infinity,
      transform: Matrix4.translationValues(0, _down ? 1.0 : 0, 0),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(5.0),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: _down
              ? [CouchColors.keycapPressed, CouchColors.keycapPressed]
              : [CouchColors.keycapTop, CouchColors.keycapBottom],
        ),
        boxShadow: _down
            ? const []
            : const [
                BoxShadow(
                  color: Color(0x6B000000),
                  offset: Offset(0, 1.0),
                  blurRadius: 1.8,
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(5.0),
        child: CustomPaint(
          foregroundPainter: _KeycapRimPainter(
            radius: 5.0,
            pressed: _down,
            isSilver: CouchColors.current.brightness == Brightness.light,
            pressedColor: CouchColors.appleBlue,
          ),
          child: Stack(
            children: [
              // Authentic concave keycap dish: slightly darker recessed center, gently raised outer rim
              if (!_down)
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0.0, 0.04),
                        radius: 0.88,
                        stops: const [0.0, 0.62, 1.0],
                        colors: [
                          Colors.black.withValues(
                              alpha: CouchColors.current.brightness ==
                                      Brightness.light
                                  ? 0.15
                                  : 0.20),
                          Colors.black.withValues(alpha: 0.04),
                          Colors.white.withValues(
                              alpha: CouchColors.current.brightness ==
                                      Brightness.light
                                  ? 0.04
                                  : 0.03),
                        ],
                      ),
                    ),
                  ),
                ),
              Center(
                child: SizedBox(
                  width: 9,
                  height: 8,
                  child: CustomPaint(
                    painter: _ArrowTrianglePainter(
                      direction: widget.direction,
                      color: _down
                          ? CouchColors.appleBlue
                          : CouchColors.onKeycap.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.enabled ? (_) => setState(() => _down = true) : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _down = false);
              HapticFeedback.selectionClick();
              widget.onTap();
            }
          : null,
      onTapCancel: () {
        if (_down) setState(() => _down = false);
      },
      child: widget.bottomAlignedWithFullHitArea
          ? Align(alignment: Alignment.bottomCenter, child: cap)
          : cap,
    );
  }
}

class _CornerGlyphPainter extends CustomPainter {
  final _MacCornerGlyph glyph;
  final Color color;

  const _CornerGlyphPainter({required this.glyph, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final w = size.width;
    final h = size.height;
    switch (glyph) {
      case _MacCornerGlyph.tab:
        canvas.drawLine(Offset(0.5, h * 0.5), Offset(w - 2.5, h * 0.5), p);
        canvas.drawLine(Offset(w - 4.8, h * 0.2), Offset(w - 2.5, h * 0.5), p);
        canvas.drawLine(Offset(w - 4.8, h * 0.8), Offset(w - 2.5, h * 0.5), p);
        canvas.drawLine(Offset(w - 0.8, h * 0.12), Offset(w - 0.8, h * 0.88), p);
        break;
      case _MacCornerGlyph.delete:
        final path = Path()
          ..moveTo(w * 0.35, 0.5)
          ..lineTo(w - 0.5, 0.5)
          ..lineTo(w - 0.5, h - 0.5)
          ..lineTo(w * 0.35, h - 0.5)
          ..lineTo(0.8, h * 0.5)
          ..close();
        canvas.drawPath(path, p);
        break;
      case _MacCornerGlyph.ret:
        final path = Path()
          ..moveTo(w - 1, 0.8)
          ..lineTo(w - 1, h * 0.65)
          ..lineTo(1.5, h * 0.65);
        canvas.drawPath(path, p);
        canvas.drawLine(Offset(3.6, h * 0.35), Offset(1.5, h * 0.65), p);
        canvas.drawLine(Offset(3.6, h * 0.92), Offset(1.5, h * 0.65), p);
        break;
      case _MacCornerGlyph.caps:
        // Authentic MacBook Caps Lock glyph (⇪): hollow up-arrow + bottom bar
        final arrow = Path()
          ..moveTo(w * 0.5, 0.5)
          ..lineTo(w - 1.2, h * 0.48)
          ..lineTo(w * 0.68, h * 0.48)
          ..lineTo(w * 0.68, h * 0.72)
          ..lineTo(w * 0.32, h * 0.72)
          ..lineTo(w * 0.32, h * 0.48)
          ..lineTo(1.2, h * 0.48)
          ..close();
        canvas.drawPath(arrow, p);
        canvas.drawLine(
          Offset(w * 0.30, h - 0.5),
          Offset(w * 0.70, h - 0.5),
          p,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _CornerGlyphPainter old) =>
      old.glyph != glyph || old.color != color;
}

class _ArrowTrianglePainter extends CustomPainter {
  final _ArrowDir direction;
  final Color color;

  const _ArrowTrianglePainter({required this.direction, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final w = size.width;
    final h = size.height;
    final path = Path();
    switch (direction) {
      case _ArrowDir.up:
        path
          ..moveTo(w * 0.5, 1.0)
          ..lineTo(w - 1.2, h - 1.2)
          ..lineTo(1.2, h - 1.2)
          ..close();
        break;
      case _ArrowDir.down:
        path
          ..moveTo(1.2, 1.2)
          ..lineTo(w - 1.2, 1.2)
          ..lineTo(w * 0.5, h - 1.0)
          ..close();
        break;
      case _ArrowDir.left:
        path
          ..moveTo(1.2, h * 0.5)
          ..lineTo(w - 1.5, 1.0)
          ..lineTo(w - 1.5, h - 1.0)
          ..close();
        break;
      case _ArrowDir.right:
        path
          ..moveTo(1.5, 1.0)
          ..lineTo(w - 1.2, h * 0.5)
          ..lineTo(1.5, h - 1.0)
          ..close();
        break;
    }
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(covariant _ArrowTrianglePainter old) =>
      old.direction != direction || old.color != color;
}

/// Paints MiniMax M4's whisper-soft matte keycap bevel rim (pure optical luminance, zero harsh edge).
class _KeycapRimPainter extends CustomPainter {
  final double radius;
  final bool pressed;
  final bool isSilver;
  final Color pressedColor;

  const _KeycapRimPainter({
    required this.radius,
    required this.pressed,
    required this.isSilver,
    required this.pressedColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.45);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    if (pressed) {
      paint.color = pressedColor.withValues(alpha: 0.50);
    } else {
      paint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.55, 1.0],
        colors: isSilver
            ? const [
                Color(0x24FFFFFF), // 0.14 top specular
                Color(0x09FFFFFF), // 0.035 mid falloff
                Color(0x00FFFFFF), // 0.0 bottom fade
              ]
            : const [
                Color(0x1AFFFFFF), // 0.10 top specular
                Color(0x06FFFFFF), // 0.025 mid falloff
                Color(0x00FFFFFF), // 0.0 bottom fade
              ],
      ).createShader(rect);
    }

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _KeycapRimPainter old) =>
      old.radius != radius ||
      old.pressed != pressed ||
      old.isSilver != isSilver ||
      old.pressedColor != pressedColor;
}
