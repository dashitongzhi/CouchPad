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
  final LazyDeckController controller;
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

class _DeckPageSlice {
  final String title;
  final List<ActionItemModel>? items; // null means the customizable Bento home tab
  const _DeckPageSlice({required this.title, this.items});
}

class _DeckPanelState extends State<DeckPanel> {
  PageController? _pageController;
  final ScrollController _tabScrollController = ScrollController();
  int _selectedTab = 0;
  int? _animatingTargetTab;
  bool _restoredInitialTab = false;

  /// Build all horizontal deck pages dynamically from config.yaml groups:
  /// - Tab 0 is always the customizable 4x3 Bento home deck ("躺椅主控")
  /// - Every other group in config.yaml appends to the right infinitely (up to 64 groups)
  /// - Any group with >10 items automatically chunks into consecutive 10-key pages
  List<_DeckPageSlice> get _pages {
    if (widget.controller.groups.isEmpty) return const [];
    final out = <_DeckPageSlice>[const _DeckPageSlice(title: '躺椅主控')];
    for (final g in widget.controller.groups) {
      if (g.id == 'builtins' || g.items.isEmpty) continue;
      if (g.items.length <= 10) {
        out.add(_DeckPageSlice(title: g.name, items: g.items));
      } else {
        for (int i = 0; i < g.items.length; i += 10) {
          final end = (i + 10).clamp(0, g.items.length);
          final pageIdx = (i ~/ 10) + 1;
          out.add(
            _DeckPageSlice(
              title: pageIdx == 1 ? g.name : '${g.name} $pageIdx',
              items: g.items.sublist(i, end),
            ),
          );
        }
      }
    }
    return out;
  }

  PageController _ensureController() {
    if (!_restoredInitialTab && _tabCount > 0) {
      _restoredInitialTab = true;
      _selectedTab = widget.controller.selectedDeckTab.clamp(0, _tabCount - 1);
      _pageController?.dispose();
      _pageController = PageController(initialPage: _selectedTab);
    }
    return _pageController ??= PageController(initialPage: _selectedTab);
  }

  // Live drag-to-swap preview state in standard template edit mode
  String? _activeTileId;
  DeckTile? _previewTile;
  bool _previewValid = true;
  Offset _dragAccum = Offset.zero;

  int get _tabCount => _pages.length;

  @override
  void didUpdateWidget(covariant DeckPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final pc = _pageController;
    if (oldWidget.editMode && !widget.editMode) {
      _activeTileId = null;
      _previewTile = null;
      _dragAccum = Offset.zero;
    }
    if (widget.editMode && _selectedTab != 0) {
      _selectedTab = 0;
      if (pc != null && pc.hasClients) {
        pc.jumpToPage(0);
      }
    }
    if (_selectedTab >= _tabCount && _tabCount > 0) {
      _selectedTab = 0;
      if (pc != null && pc.hasClients) {
        pc.jumpToPage(0);
      }
    }
  }

  @override
  void dispose() {
    _pageController?.dispose();
    _tabScrollController.dispose();
    super.dispose();
  }

  void _scrollTabIntoView(int idx) {
    if (!_tabScrollController.hasClients) return;
    final maxExtent = _tabScrollController.position.maxScrollExtent;
    if (maxExtent <= 0) return;
    final target = (idx * 78.0 - 90.0).clamp(0.0, maxExtent);
    _tabScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  void _selectTab(int idx) {
    if (idx == _selectedTab || widget.editMode) return;
    HapticFeedback.selectionClick();
    _animatingTargetTab = idx;
    setState(() => _selectedTab = idx);
    widget.controller.setSelectedDeckTab(idx);
    _scrollTabIntoView(idx);
    _ensureController()
        .animateToPage(
          idx,
          duration: const Duration(milliseconds: 190),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (_animatingTargetTab == idx) {
            _animatingTargetTab = null;
          }
        });
  }

  Future<void> _openReplaceSlotSheet(
    DeckTile slotTile,
    ActionItemModel currentItem,
  ) async {
    HapticFeedback.selectionClick();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (ctx, _) {
            final groups = widget.controller.groups;
            final placedIds = widget.controller.deckTiles
                .map((t) => t.actionId)
                .toSet();

            return Container(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.72,
              ),
              decoration: BoxDecoration(
                color: LazyDeckColors.bgPanel,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(22),
                ),
                border: Border(top: BorderSide(color: LazyDeckColors.borderStrong)),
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
                        color: LazyDeckColors.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '替换「${currentItem.label}」键位',
                    style: TextStyle(
                      color: LazyDeckColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '点选下方任意动作即可换上（若已在主控台则自动互换位置）',
                    style: TextStyle(
                      color: LazyDeckColors.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final g in groups)
                            if (g.items.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 6,
                                  bottom: 8,
                                ),
                                child: Text(
                                  g.id == 'builtins' ? '躺椅常用与效率' : g.name,
                                  style: TextStyle(
                                    color: LazyDeckColors.textMuted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: g.items.map((cand) {
                                  final isCurrent = cand.id == currentItem.id;
                                  final inUse =
                                      !isCurrent && placedIds.contains(cand.id);
                                  return GestureDetector(
                                    onTap: () async {
                                      HapticFeedback.lightImpact();
                                      await widget.controller
                                          .replaceDeckTileAction(
                                            slotTile.actionId,
                                            cand.id,
                                          );
                                      if (ctx.mounted) {
                                        Navigator.of(ctx).pop();
                                      }
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 8.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isCurrent
                                            ? LazyDeckColors.appleBlue.withValues(
                                                alpha: 0.20,
                                              )
                                            : LazyDeckColors.keycapBottom,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isCurrent
                                              ? LazyDeckColors.appleBlue
                                              : LazyDeckColors.borderOnKeycap,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          buildLazyDeckIcon(
                                            cand.icon,
                                            size: 14,
                                            color: isCurrent
                                                ? LazyDeckColors.appleBlue
                                                : LazyDeckColors.onKeycap,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            cand.label,
                                            style: TextStyle(
                                              color: LazyDeckColors.onKeycap,
                                              fontSize: 12.5,
                                              fontWeight: isCurrent
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                            ),
                                          ),
                                          if (isCurrent) ...[
                                            const SizedBox(width: 5),
                                            Icon(
                                              lc.LucideIcons.check,
                                              size: 12.5,
                                              color: LazyDeckColors.appleBlue,
                                            ),
                                          ] else if (inUse) ...[
                                            const SizedBox(width: 5),
                                            Icon(
                                              lc.LucideIcons.arrowLeftRight,
                                              size: 11.5,
                                              color: LazyDeckColors.textMuted,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(growable: false),
                              ),
                              const SizedBox(height: 8),
                            ],
                        ],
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
    _ensureController();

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
                  colors: LazyDeckColors.current.brightness == Brightness.light
                      ? const [Color(0xFF191A1C), Color(0xFF161718)]
                      : const [Color(0xFF0C0C0E), Color(0xFF0A0A0C)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: widget.editMode
                      ? LazyDeckColors.appleBlue.withValues(alpha: 0.55)
                      : LazyDeckColors.borderOnKeycap,
                ),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: ClipRect(
                      child: PageView.builder(
                        controller: _ensureController(),
                        physics: widget.editMode
                            ? const NeverScrollableScrollPhysics()
                            : const PageScrollPhysics(),
                        onPageChanged: (idx) {
                          if (_animatingTargetTab != null &&
                              idx != _animatingTargetTab) {
                            return;
                          }
                          _animatingTargetTab = null;
                          if (idx != _selectedTab) {
                            HapticFeedback.selectionClick();
                            setState(() => _selectedTab = idx);
                            widget.controller.setSelectedDeckTab(idx);
                            _scrollTabIntoView(idx);
                          }
                        },
                        itemCount: _tabCount,
                        itemBuilder: (context, idx) {
                          final page = _pages[idx];
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: page.items == null
                                ? _buildBentoCanvas()
                                : _buildGroupGrid(page.items!),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  // Auxiliary row for remote operation: esc / tab / space / delete / return + inverted-T arrows
                  Opacity(
                    opacity: c.isConnected ? 1.0 : 0.42,
                    child: SizedBox(
                      height: 46,
                      child: Row(
                        children: [
                          Expanded(
                            flex: 9,
                            child: _MacFunctionKey(
                              label: 'esc',
                              fontSize: 10,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_esc'),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            flex: 10,
                            child: _MacFunctionKey(
                              label: 'tab',
                              fontSize: 10,
                              cornerGlyph: _MacCornerGlyph.tab,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_tab'),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            flex: 14,
                            child: _MacFunctionKey(
                              label: 'space',
                              fontSize: 10,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_space'),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            flex: 12,
                            child: _MacFunctionKey(
                              label: 'delete',
                              fontSize: 10,
                              cornerGlyph: _MacCornerGlyph.delete,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_backspace'),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            flex: 13,
                            child: _MacFunctionKey(
                              label: 'return',
                              fontSize: 10,
                              cornerGlyph: _MacCornerGlyph.ret,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_return'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          // Inverted-T Arrow Cluster (21.5pt half-height caps, 3pt gaps)
                          Expanded(
                            flex: 9,
                            child: _MacArrowKey(
                              direction: _ArrowDir.left,
                              bottomAlignedWithFullHitArea: true,
                              enabled: c.isConnected,
                              onTap: () => c.triggerAction('__key_left'),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            flex: 9,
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
                            flex: 9,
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
    final pages = _pages;
    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: ListView.separated(
        controller: _tabScrollController,
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: pages.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, idx) {
          final active = idx == _selectedTab;
          final label = pages[idx].title;
          return GestureDetector(
            onTap: () => _selectTab(idx),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? LazyDeckColors.tabActiveBg : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                label,
                style: TextStyle(
                  color: active ? LazyDeckColors.textPrimary : LazyDeckColors.textMuted,
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildEditToolbar() {
    final activePreset = widget.controller.activePreset;
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final preset in DeckPreset.values) ...[
                  _PresetChip(
                    label: preset.label,
                    selected: activePreset == preset,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      widget.controller.applyPreset(preset);
                    },
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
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
                              colors: LazyDeckColors.current.brightness ==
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
                      color: widget.editMode ? LazyDeckColors.editSlotBg : null,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: widget.editMode
                            ? LazyDeckColors.editSlotBorder
                            : Colors.white.withValues(
                                alpha: LazyDeckColors.current.brightness ==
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
                              ? LazyDeckColors.appleBlue
                              : LazyDeckColors.appleRed)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: _previewValid
                            ? LazyDeckColors.appleBlue
                            : LazyDeckColors.appleRed,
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
              recordingActive:
                  widget.controller.isVoiceActive &&
                  item.id == 'voice_input',
              holdToTrigger:
                  item.id == 'voice_input' &&
                  widget.controller.voiceTriggerMode !=
                      VoiceTriggerMode.tapToggle,
              onHoldStart: () {
                HapticFeedback.lightImpact();
                widget.controller.beginVoiceHold();
              },
              onHoldEnd: () {
                HapticFeedback.selectionClick();
                widget.controller.endVoiceHold();
              },
              onTap: () {
                HapticFeedback.lightImpact();
                widget.controller.triggerAction(item.id);
              },
              onLongPress:
                  item.id == 'voice_input' &&
                          widget.controller.voiceTriggerMode !=
                              VoiceTriggerMode.tapToggle
                      ? null
                      : () {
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

    return GestureDetector(
      onTap: () => _openReplaceSlotSheet(tile, item),
      // Drag tile onto another same-size slot to swap positions cleanly
      onPanStart: (_) {
        HapticFeedback.selectionClick();
        setState(() {
          _activeTileId = tile.actionId;
          _dragAccum = Offset.zero;
          _previewTile = tile;
          _previewValid = true;
        });
      },
      onPanUpdate: (d) {
        if (_activeTileId != tile.actionId) return;
        _dragAccum += d.delta;
        final dxCells = (_dragAccum.dx / stepX).round();
        final dyCells = (_dragAccum.dy / stepY).round();
        final candX = (tile.x + dxCells).clamp(0, BentoGridEngine.cols - tile.w);
        final candY = (tile.y + dyCells).clamp(0, BentoGridEngine.rows - tile.h);
        final cand = tile.copyWith(x: candX, y: candY);
        final res = BentoGridEngine.tryMove(
          widget.controller.deckTiles,
          tile.actionId,
          candX,
          candY,
        );
        if (_previewTile?.x != cand.x || _previewTile?.y != cand.y) {
          HapticFeedback.selectionClick();
        }
        setState(() {
          _previewTile = cand;
          _previewValid = res != null;
        });
      },
      onPanEnd: (_) {
        if (_previewTile != null) {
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
      onPanCancel: () {
        if (_activeTileId == tile.actionId) {
          setState(() {
            _activeTileId = null;
            _previewTile = null;
            _dragAccum = Offset.zero;
          });
        }
      },
      child: Stack(
        children: [
          Opacity(
            opacity: isActive ? 0.55 : 1.0,
            child: _MagicKeycap(
              item: item,
              w: tile.w,
              h: tile.h,
              enabled: true,
              editModeOutline: true,
              onTap: () => _openReplaceSlotSheet(tile, item),
            ),
          ),
          Positioned(
            top: 5,
            right: 6,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: BoxDecoration(
                  color: LazyDeckColors.appleBlue.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      lc.LucideIcons.arrowLeftRight,
                      size: 9.5,
                      color: LazyDeckColors.appleBlue,
                    ),
                    const SizedBox(width: 2.5),
                    Text(
                      '换键',
                      style: TextStyle(
                        color: LazyDeckColors.appleBlue,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Render secondary tabs on the exact same 4x3 recessed socket chassis as Tab 0:
  /// - 10 items -> signature hardware layout (2 wide 2x1 hero keys on Row 0 + 8 standard 1x1 keys on Rows 1..2)
  /// - <= 12 items -> clean 4x3 standard keycaps
  Widget _buildGroupGrid(List<ActionItemModel> items) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const cols = BentoGridEngine.cols; // 4
        const rows = BentoGridEngine.rows; // 3
        const gap = 7.0;
        final cellW = (constraints.maxWidth - gap * (cols - 1)) / cols;
        final cellH = (constraints.maxHeight - gap * (rows - 1)) / rows;

        Rect rectAt(int x, int y, int w, int h) => Rect.fromLTWH(
          x * (cellW + gap),
          y * (cellH + gap),
          w * cellW + (w - 1) * gap,
          h * cellH + (h - 1) * gap,
        );

        final socketBgColors = LazyDeckColors.current.brightness == Brightness.light
            ? const [Color(0xFF0E0F11), Color(0xFF121315)]
            : const [Color(0xFF08080A), Color(0xFF0C0C0E)];
        final socketBorderColor = Colors.white.withValues(
          alpha: LazyDeckColors.current.brightness == Brightness.light
              ? 0.05
              : 0.035,
        );

        // Build identical 2x1+2x1 + 4 + 4 geometry when group has 9..10 items, or uniform 4x3 up to 12
        final placements = <(ActionItemModel, int, int, int, int)>[];
        if (items.length == 10) {
          placements.add((items[0], 0, 0, 2, 1));
          placements.add((items[1], 2, 0, 2, 1));
          for (int i = 0; i < 4; i++) {
            placements.add((items[2 + i], i, 1, 1, 1));
          }
          for (int i = 0; i < 4; i++) {
            placements.add((items[6 + i], i, 2, 1, 1));
          }
        } else if (items.length <= 12) {
          for (int i = 0; i < items.length; i++) {
            placements.add((items[i], i % cols, i ~/ cols, 1, 1));
          }
        }

        if (placements.isNotEmpty) {
          return Stack(
            children: [
              for (int r = 0; r < rows; r++)
                for (int col = 0; col < cols; col++)
                  Positioned(
                    left: col * (cellW + gap),
                    top: r * (cellH + gap),
                    width: cellW,
                    height: cellH,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: socketBgColors,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: socketBorderColor,
                          width: 0.65,
                        ),
                      ),
                    ),
                  ),
              for (final (item, x, y, w, h) in placements)
                Positioned.fromRect(
                  rect: rectAt(x, y, w, h),
                  child: _MagicKeycap(
                    item: item,
                    w: w,
                    h: h,
                    enabled: widget.controller.isConnected,
                    recordingActive:
                        widget.controller.isVoiceActive &&
                        item.id == 'voice_input',
                    holdToTrigger:
                        item.id == 'voice_input' &&
                        (widget.controller.voiceTriggerMode ==
                                VoiceTriggerMode.holdToggle ||
                            widget.controller.voiceTriggerMode ==
                                VoiceTriggerMode.holdKey),
                    onHoldStart: item.id == 'voice_input'
                        ? () {
                            HapticFeedback.mediumImpact();
                            widget.controller.beginVoiceHold();
                          }
                        : null,
                    onHoldEnd: item.id == 'voice_input'
                        ? () {
                            HapticFeedback.lightImpact();
                            widget.controller.endVoiceHold();
                          }
                        : null,
                    onTap: () {
                      HapticFeedback.lightImpact();
                      widget.controller.triggerAction(item.id);
                    },
                  ),
                ),
            ],
          );
        }

        final ratio = (cellW / cellH.clamp(44.0, 140.0)).clamp(0.75, 2.4);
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
            final isVoice = item.id == 'voice_input';
            return _MagicKeycap(
              item: item,
              w: 1,
              h: 1,
              enabled: widget.controller.isConnected,
              recordingActive: widget.controller.isVoiceActive && isVoice,
              holdToTrigger:
                  isVoice &&
                  (widget.controller.voiceTriggerMode ==
                          VoiceTriggerMode.holdToggle ||
                      widget.controller.voiceTriggerMode ==
                          VoiceTriggerMode.holdKey),
              onHoldStart: isVoice
                  ? () {
                      HapticFeedback.mediumImpact();
                      widget.controller.beginVoiceHold();
                    }
                  : null,
              onHoldEnd: isVoice
                  ? () {
                      HapticFeedback.lightImpact();
                      widget.controller.endVoiceHold();
                    }
                  : null,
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
    final paired = widget.controller.token.isNotEmpty;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: LazyDeckColors.bgPanel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: LazyDeckColors.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(lc.LucideIcons.laptop,
                  color: LazyDeckColors.textPrimary, size: 28),
              const SizedBox(height: 12),
              Text(
                paired ? '正在连接 ${widget.controller.hostName}' : '等待连接电脑',
                style: TextStyle(
                  color: LazyDeckColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                paired ? '已保留配对信息，网络恢复后会自动重连' : '配对一次后自动记住设备，下次插线或局域网即连',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: LazyDeckColors.textSecondary,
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
                child: Text(paired ? '连接设置' : '扫码配对设备'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PresetChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? LazyDeckColors.appleBlue.withValues(alpha: 0.18)
              : LazyDeckColors.toolbarChipBg,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: selected
                ? LazyDeckColors.appleBlue.withValues(alpha: 0.8)
                : LazyDeckColors.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? LazyDeckColors.appleBlue : LazyDeckColors.textSecondary,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _ToolbarChip extends StatelessWidget {
  final String label;
  final bool primary;
  final VoidCallback onTap;

  const _ToolbarChip({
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
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? LazyDeckColors.appleBlue : LazyDeckColors.toolbarChipBg,
          borderRadius: BorderRadius.circular(7),
          border: primary
              ? null
              : Border.all(color: LazyDeckColors.borderSubtle),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: primary ? Colors.white : LazyDeckColors.textPrimary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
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
  final bool recordingActive;
  final bool editModeOutline;
  final bool holdToTrigger;
  final VoidCallback? onHoldStart;
  final VoidCallback? onHoldEnd;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _MagicKeycap({
    required this.item,
    required this.w,
    required this.h,
    required this.enabled,
    this.recordingActive = false,
    this.editModeOutline = false,
    this.holdToTrigger = false,
    this.onHoldStart,
    this.onHoldEnd,
    required this.onTap,
    this.onLongPress,
  });

  @override
  State<_MagicKeycap> createState() => _MagicKeycapState();
}

class _MagicKeycapState extends State<_MagicKeycap> {
  bool _pressed = false;
  bool _holdingActive = false;

  void _releaseHoldIfNeeded({bool callSetState = true}) {
    final wasHolding = _holdingActive;
    _holdingActive = false;
    if (callSetState && mounted && _pressed) {
      setState(() => _pressed = false);
    } else {
      _pressed = false;
    }
    if (wasHolding) {
      widget.onHoldEnd?.call();
    }
  }

  @override
  void didUpdateWidget(covariant _MagicKeycap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_holdingActive && (!widget.enabled || !widget.holdToTrigger)) {
      _holdingActive = false;
      _pressed = false;
      oldWidget.onHoldEnd?.call();
    } else if (_pressed && !widget.enabled) {
      _pressed = false;
    }
  }

  @override
  void dispose() {
    if (_holdingActive) {
      _holdingActive = false;
      widget.onHoldEnd?.call();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isPrimaryVoice = widget.item.id == 'voice_input';
    final isHero = widget.w >= 2;
    final isWide = widget.w >= 2 && widget.h == 1;
    final isLarge = widget.w >= 2 && widget.h >= 2;
    final opacity = widget.enabled ? 1.0 : 0.42;

    return GestureDetector(
      onTapDown: widget.enabled
          ? (_) {
              setState(() => _pressed = true);
              if (widget.holdToTrigger) {
                _holdingActive = true;
                widget.onHoldStart?.call();
              }
            }
          : null,
      onTapUp: widget.enabled
          ? (_) {
              setState(() => _pressed = false);
              if (widget.holdToTrigger) {
                if (_holdingActive) {
                  _holdingActive = false;
                  widget.onHoldEnd?.call();
                }
              } else {
                widget.onTap();
              }
            }
          : null,
      onTapCancel: () {
        if (_pressed || _holdingActive) {
          _releaseHoldIfNeeded();
        }
      },
      onLongPress: widget.holdToTrigger ? null : widget.onLongPress,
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
                ? [LazyDeckColors.keycapPressed, LazyDeckColors.keycapPressed]
                : (isHero
                    ? [LazyDeckColors.keycapHeroTop, LazyDeckColors.keycapHeroBottom]
                    : [LazyDeckColors.keycapTop, LazyDeckColors.keycapBottom]),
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
              pressed:
                  _pressed || widget.recordingActive || widget.editModeOutline,
              isSilver: LazyDeckColors.current.brightness == Brightness.light,
              pressedColor: widget.recordingActive
                  ? LazyDeckColors.orange
                  : (widget.editModeOutline
                        ? LazyDeckColors.appleBlue.withValues(alpha: 0.55)
                        : LazyDeckColors.appleBlue),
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
                                  alpha: LazyDeckColors.current.brightness ==
                                          Brightness.light
                                      ? 0.16
                                      : 0.22),
                              Colors.black.withValues(alpha: 0.04),
                              Colors.white.withValues(
                                  alpha: LazyDeckColors.current.brightness ==
                                          Brightness.light
                                      ? 0.045
                                      : 0.032),
                            ],
                          ),
                        ),
                      ),
                    ),
              if (widget.recordingActive)
                Positioned(
                  top: 7,
                  right: 7,
                  child: Container(
                    width: 6.5,
                    height: 6.5,
                    decoration: BoxDecoration(
                      color: LazyDeckColors.orange,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: LazyDeckColors.orange.withValues(alpha: 0.6),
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
                    final scale = tight ? 0.78 : 1.0;
                    final isTall = widget.w == 1 && widget.h >= 2;
                    final isMega = widget.w >= 3 && widget.h >= 3;
                    final iconSize = (isMega
                            ? 40.0
                            : isLarge
                                ? 32.0
                                : isTall
                                    ? 25.0
                                    : 21.0) *
                        scale;
                    final fontSize = (isMega
                            ? 15.5
                            : isLarge
                                ? 14.0
                                : 12.0) *
                        scale;
                    final gap = (isLarge ? 8.5 : 6.5) * scale;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(6, 0, 6, 1),
                      child: isWide
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                buildLazyDeckIcon(
                                  widget.item.icon,
                                  size: (tight ? 16.0 : 20.5),
                                  color: _pressed
                                      ? LazyDeckColors.appleBlue
                                      : (isPrimaryVoice
                                          ? LazyDeckColors.orange
                                          : LazyDeckColors.onKeycap),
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
                                          : LazyDeckColors.onKeycap
                                              .withValues(alpha: 0.95),
                                      fontSize: tight ? 11.5 : 13.5,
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
                                buildLazyDeckIcon(
                                  widget.item.icon,
                                  size: iconSize,
                                  color: _pressed
                                      ? LazyDeckColors.appleBlue
                                      : (isPrimaryVoice
                                          ? LazyDeckColors.orange
                                          : LazyDeckColors.onKeycap
                                              .withValues(alpha: 0.92)),
                                ),
                                SizedBox(height: gap),
                                Text(
                                  widget.item.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: _pressed
                                        ? Colors.white
                                        : LazyDeckColors.onKeycap
                                            .withValues(alpha: 0.94),
                                    fontSize: fontSize,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.15,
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
                ? [LazyDeckColors.keycapPressed, LazyDeckColors.keycapPressed]
                : [LazyDeckColors.keycapTop, LazyDeckColors.keycapBottom],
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
              isSilver: LazyDeckColors.current.brightness == Brightness.light,
              pressedColor: LazyDeckColors.appleBlue,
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
                                alpha: LazyDeckColors.current.brightness ==
                                        Brightness.light
                                    ? 0.15
                                    : 0.20),
                            Colors.black.withValues(alpha: 0.04),
                            Colors.white.withValues(
                                alpha: LazyDeckColors.current.brightness ==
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
                      color: LazyDeckColors.onKeycap.withValues(alpha: 0.5),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 6.5),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      color: _down
                          ? Colors.white
                          : LazyDeckColors.onKeycap.withValues(alpha: 0.90),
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
              ? [LazyDeckColors.keycapPressed, LazyDeckColors.keycapPressed]
              : [LazyDeckColors.keycapTop, LazyDeckColors.keycapBottom],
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
            isSilver: LazyDeckColors.current.brightness == Brightness.light,
            pressedColor: LazyDeckColors.appleBlue,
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
                              alpha: LazyDeckColors.current.brightness ==
                                      Brightness.light
                                  ? 0.15
                                  : 0.20),
                          Colors.black.withValues(alpha: 0.04),
                          Colors.white.withValues(
                              alpha: LazyDeckColors.current.brightness ==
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
                          ? LazyDeckColors.appleBlue
                          : LazyDeckColors.onKeycap.withValues(alpha: 0.88),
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
