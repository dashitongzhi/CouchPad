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

  int get _tabCount =>
      widget.controller.groups.isEmpty ? 0 : widget.controller.groups.length + 1;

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
                          '所有可用动作都已在主控台上',
                          style: TextStyle(
                              color: CouchColors.textMuted, fontSize: 12.5),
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

  Future<void> _openQuickType() async {
    HapticFeedback.selectionClick();
    final ctrl = TextEditingController();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final inset = MediaQuery.of(ctx).viewInsets.bottom;
        return Container(
          decoration: BoxDecoration(
            color: CouchColors.bgPanel,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border(top: BorderSide(color: CouchColors.borderStrong)),
          ),
          padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + inset),
          child: Row(
            children: [
              Expanded(
                child: ShadInput(
                  controller: ctrl,
                  autofocus: true,
                  placeholder: const Text('输入文字直接发送到 Mac…'),
                  onSubmitted: (val) {
                    if (val.isNotEmpty) {
                      widget.controller.sendText(val);
                      Navigator.of(ctx).pop();
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              ShadButton(
                size: ShadButtonSize.sm,
                onPressed: () {
                  if (ctrl.text.isNotEmpty) {
                    widget.controller.sendText(ctrl.text);
                  }
                  Navigator.of(ctx).pop();
                },
                child: const Text('发送'),
              ),
            ],
          ),
        );
      },
    );
    ctrl.dispose();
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
          // Recessed Space Black keyboard well
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: CouchColors.keycapWell,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: widget.editMode
                      ? CouchColors.appleBlue.withValues(alpha: 0.55)
                      : CouchColors.borderOnKeycap,
                ),
              ),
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
                  if (idx == 0) {
                    return _buildBentoCanvas();
                  }
                  return _buildGroupGrid(c.groups[idx - 1].items);
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          // Slim MacBook function & arrow key row
          SizedBox(
            height: 34,
            child: Row(
              children: [
                _MiniMacKey(
                  label: 'esc',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_esc'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  label: 'tab',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_tab'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  label: '←',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_left'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  label: '↑',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_up'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  label: '↓',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_down'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  label: '→',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_right'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  label: '⌫',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_backspace'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  label: '⏎',
                  enabled: c.isConnected,
                  onTap: () => c.triggerAction('__key_return'),
                ),
                const SizedBox(width: 5),
                _MiniMacKey(
                  icon: lc.LucideIcons.keyboard,
                  enabled: c.isConnected,
                  onTap: _openQuickType,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabStrip() {
    final c = widget.controller;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: _tabCount,
      separatorBuilder: (_, _) => const SizedBox(width: 6),
      itemBuilder: (context, idx) {
        final active = idx == _selectedTab;
        final label = idx == 0 ? '主控台' : c.groups[idx - 1].name;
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
        const gap = 6.0;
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
            // Background 4x3 recessed slot guides (visible in edit mode)
            if (widget.editMode)
              for (int r = 0; r < BentoGridEngine.rows; r++)
                for (int col = 0; col < BentoGridEngine.cols; col++)
                  Positioned(
                    left: col * (cellW + gap),
                    top: r * (cellH + gap),
                    width: cellW,
                    height: cellH,
                    child: Container(
                      decoration: BoxDecoration(
                        color: CouchColors.editSlotBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: CouchColors.editSlotBorder,
                          width: 0.8,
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
    return GridView.builder(
      physics: const ClampingScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 1.25,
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
          borderRadius: BorderRadius.circular(10),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: _pressed
                ? [CouchColors.keycapPressed, CouchColors.keycapPressed]
                : (isVoice
                    ? [CouchColors.keycapHeroTop, CouchColors.keycapHeroBottom]
                    : [CouchColors.keycapTop, CouchColors.keycapBottom]),
          ),
          border: Border.all(
            color: _pressed
                ? CouchColors.orange.withValues(alpha: 0.75)
                : CouchColors.keycapRimTop.withValues(alpha: 0.55),
            width: 0.9,
          ),
          boxShadow: _pressed
              ? const []
              : const [
                  BoxShadow(
                    color: Color(0xFF121216),
                    offset: Offset(0, 2.5),
                    blurRadius: 0,
                  ),
                  BoxShadow(
                    color: Color(0x99000000),
                    offset: Offset(0, 4),
                    blurRadius: 6,
                  ),
                ],
        ),
        child: Opacity(
          opacity: opacity,
          child: Stack(
            children: [
              Positioned(
                top: 0,
                left: 6,
                right: 6,
                child: Container(
                  height: 0.8,
                  color: _pressed
                      ? Colors.transparent
                      : CouchColors.keycapHighlight,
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
                    final iconSize =
                        isLarge ? 26.0 : (tight ? 14.0 : 18.0);
                    final fontSize =
                        isLarge ? 13.5 : (tight ? 9.5 : 10.5);
                    final gap = isLarge ? 8.0 : (tight ? 2.0 : 5.0);

                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: isWide
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  mapCouchIcon(widget.item.icon),
                                  size: tight ? 14.5 : 18.0,
                                  color: _pressed
                                      ? CouchColors.appleBlue
                                      : (isVoice
                                          ? CouchColors.orange
                                          : CouchColors.onKeycap),
                                ),
                                const SizedBox(width: 7),
                                Flexible(
                                  child: Text(
                                    widget.item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: _pressed
                                          ? Colors.white
                                          : CouchColors.onKeycap,
                                      fontSize: tight ? 11.0 : 12.5,
                                      fontWeight: FontWeight.w600,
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
                                            .withValues(alpha: 0.92),
                                    fontSize: fontSize,
                                    fontWeight: FontWeight.w500,
                                    letterSpacing: -0.1,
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
    );
  }
}

class _MiniMacKey extends StatefulWidget {
  final String? label;
  final IconData? icon;
  final bool enabled;
  final VoidCallback onTap;

  const _MiniMacKey({
    this.label,
    this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  State<_MiniMacKey> createState() => _MiniMacKeyState();
}

class _MiniMacKeyState extends State<_MiniMacKey> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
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
          transform: Matrix4.translationValues(0, _down ? 1.2 : 0, 0),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: _down ? CouchColors.keycapPressed : CouchColors.keycapBottom,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: _down
                  ? CouchColors.appleBlue.withValues(alpha: 0.6)
                  : CouchColors.keycapRimTop.withValues(alpha: 0.55),
              width: 0.8,
            ),
          ),
          child: widget.icon != null
              ? Icon(widget.icon, size: 14, color: CouchColors.onKeycap)
              : Text(
                  widget.label ?? '',
                  style: TextStyle(
                    color: CouchColors.onKeycap,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
        ),
      ),
    );
  }
}
