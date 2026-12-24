enum DeckPreset {
  daily('ADE 主控', '语音协作、切窗、⌘K 面板、⌃C 中断与截屏复制'),
  ide('IDE 编码', '⌘P 搜文件、⇧⌘P 命令面板、开关终端与侧栏'),
  webDebug('前端联调', '刷新预览、DevTools 调试面板、切标签与截屏');

  final String label;
  final String subtitle;
  const DeckPreset(this.label, this.subtitle);
}

/// Pure 4x3 (max 12 cells) collision-free Bento layout engine.
/// Supports tile sizes from 1x1 up to 4x3 with strict non-overlapping guarantees.
class DeckTile {
  final String actionId;
  final int x; // 0..3
  final int y; // 0..2
  final int w; // 1..4
  final int h; // 1..3

  const DeckTile({
    required this.actionId,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
  });

  DeckTile copyWith({int? x, int? y, int? w, int? h}) {
    return DeckTile(
      actionId: actionId,
      x: x ?? this.x,
      y: y ?? this.y,
      w: w ?? this.w,
      h: h ?? this.h,
    );
  }

  bool overlaps(DeckTile other) {
    return x < other.x + other.w &&
        x + w > other.x &&
        y < other.y + other.h &&
        y + h > other.y;
  }

  Map<String, dynamic> toJson() => {
        'id': actionId,
        'x': x,
        'y': y,
        'w': w,
        'h': h,
      };

  factory DeckTile.fromJson(Map<String, dynamic> json) {
    final w = ((json['w'] as num?)?.toInt() ?? 1).clamp(1, BentoGridEngine.cols);
    final h = ((json['h'] as num?)?.toInt() ?? 1).clamp(1, BentoGridEngine.rows);
    final x = ((json['x'] as num?)?.toInt() ?? 0).clamp(0, BentoGridEngine.cols - w);
    final y = ((json['y'] as num?)?.toInt() ?? 0).clamp(0, BentoGridEngine.rows - h);
    return DeckTile(
      actionId: (json['id'] as String? ?? '').trim(),
      x: x,
      y: y,
      w: w,
      h: h,
    );
  }
}

class BentoGridEngine {
  static const int cols = 4;
  static const int rows = 3;
  static const int maxCells = cols * rows; // 12

  static bool inBounds(DeckTile tile) {
    return tile.x >= 0 &&
        tile.y >= 0 &&
        tile.w >= 1 &&
        tile.h >= 1 &&
        tile.x + tile.w <= cols &&
        tile.y + tile.h <= rows;
  }

  static bool canPlace(
    List<DeckTile> tiles,
    DeckTile candidate, {
    String? ignoreId,
  }) {
    if (!inBounds(candidate)) return false;
    for (final t in tiles) {
      if (ignoreId != null && t.actionId == ignoreId) continue;
      if (candidate.overlaps(t)) return false;
    }
    return true;
  }

  /// Move a tile to (targetX, targetY).
  /// - If destination is free, moves cleanly.
  /// - If destination hits exactly 1 tile of the exact same (w, h), swaps them.
  /// - Otherwise returns null (rejected, no overlap allowed).
  static List<DeckTile>? tryMove(
    List<DeckTile> tiles,
    String actionId,
    int targetX,
    int targetY,
  ) {
    final idx = tiles.indexWhere((t) => t.actionId == actionId);
    if (idx < 0) return null;
    final current = tiles[idx];
    final maxX = (cols - current.w).clamp(0, cols);
    final maxY = (rows - current.h).clamp(0, rows);
    final clampedX = targetX.clamp(0, maxX);
    final clampedY = targetY.clamp(0, maxY);
    if (clampedX == current.x && clampedY == current.y) return tiles;

    final moved = current.copyWith(x: clampedX, y: clampedY);
    if (!inBounds(moved)) return null;

    final blockers = tiles
        .where((t) => t.actionId != actionId && moved.overlaps(t))
        .toList(growable: false);

    if (blockers.isEmpty) {
      final next = List<DeckTile>.from(tiles);
      next[idx] = moved;
      return next;
    }

    // Smart swap: relocate all colliding tiles (1-to-1 or 1-to-many, e.g. 2x1 <-> two 1x1)
    // into the space vacated by moving `current` to `moved`.
    final blockerIds = blockers.map((b) => b.actionId).toSet();
    final placed = <DeckTile>[
      for (final t in tiles)
        if (t.actionId == actionId)
          moved
        else if (!blockerIds.contains(t.actionId))
          t,
    ];

    // Sort blockers left-to-right, top-to-bottom so pairs keep natural visual order
    final sortedBlockers = List<DeckTile>.from(blockers)
      ..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));

    final dx = current.x - moved.x;
    final dy = current.y - moved.y;
    bool allRelocated = true;

    for (final b in sortedBlockers) {
      // 1. Try mirrored offset into `current`'s original footprint first
      final mirrored = b.copyWith(x: b.x + dx, y: b.y + dy);
      if (canPlace(placed, mirrored)) {
        placed.add(mirrored);
        continue;
      }
      // 2. Otherwise find the first free slot inside `current`'s vacated rectangle
      DeckTile? fallback;
      for (int y = current.y; y <= current.y + current.h - b.h; y++) {
        for (int x = current.x; x <= current.x + current.w - b.w; x++) {
          final cand = b.copyWith(x: x, y: y);
          if (canPlace(placed, cand)) {
            fallback = cand;
            break;
          }
        }
        if (fallback != null) break;
      }
      if (fallback == null) {
        allRelocated = false;
        break;
      }
      placed.add(fallback);
    }

    if (allRelocated) {
      return placed;
    }

    return null;
  }

  /// Resize a tile to (targetW, targetH) anchored at its top-left (x, y).
  /// Returns null if out-of-bounds or overlapping any neighbor.
  static List<DeckTile>? tryResize(
    List<DeckTile> tiles,
    String actionId,
    int targetW,
    int targetH,
  ) {
    final idx = tiles.indexWhere((t) => t.actionId == actionId);
    if (idx < 0) return null;
    final current = tiles[idx];
    if (current.x < 0 || current.x >= cols || current.y < 0 || current.y >= rows) {
      return null;
    }
    return tryResizeRect(
      tiles,
      actionId,
      current.x,
      current.y,
      targetW.clamp(1, cols - current.x),
      targetH.clamp(1, rows - current.y),
    );
  }

  /// Resize a tile to an arbitrary target rectangle (supporting upward/leftward expansion
  /// when the tile sits on the bottom row or right edge), strictly preventing overlaps.
  static List<DeckTile>? tryResizeRect(
    List<DeckTile> tiles,
    String actionId,
    int targetX,
    int targetY,
    int targetW,
    int targetH,
  ) {
    final idx = tiles.indexWhere((t) => t.actionId == actionId);
    if (idx < 0) return null;
    final current = tiles[idx];
    final resized = current.copyWith(
      x: targetX,
      y: targetY,
      w: targetW,
      h: targetH,
    );

    if (!canPlace(tiles, resized, ignoreId: actionId)) {
      return null;
    }
    final next = List<DeckTile>.from(tiles);
    next[idx] = resized;
    return next;
  }

  /// Compute a 4-way candidate rectangle given drag deltas in cells (dw, dh).
  /// - Dragging right/down expands rightward/downward.
  /// - Dragging left/up shrinks first; once at size 1, expands leftward/upward into free space.
  static DeckTile computeFourWayResizeCandidate(DeckTile tile, int dw, int dh) {
    final safeX = tile.x.clamp(0, cols - 1);
    final safeY = tile.y.clamp(0, rows - 1);
    int newX = safeX;
    int newW = tile.w.clamp(1, cols - safeX);
    if (dw >= 0) {
      newW = (newW + dw).clamp(1, cols - safeX);
    } else if (newW + dw >= 1) {
      newW = newW + dw;
    } else {
      final extraLeft = (1 - (newW + dw)).clamp(0, safeX);
      newX = safeX - extraLeft;
      newW = 1 + extraLeft;
    }

    int newY = safeY;
    int newH = tile.h.clamp(1, rows - safeY);
    if (dh >= 0) {
      newH = (newH + dh).clamp(1, rows - safeY);
    } else if (newH + dh >= 1) {
      newH = newH + dh;
    } else {
      final extraUp = (1 - (newH + dh)).clamp(0, safeY);
      newY = safeY - extraUp;
      newH = 1 + extraUp;
    }

    return tile.copyWith(x: newX, y: newY, w: newW, h: newH);
  }

  /// Find the first top-left-to-bottom-right free slot of size (w x h).
  static (int, int)? findFirstFreeSlot(
    List<DeckTile> tiles, {
    int w = 1,
    int h = 1,
  }) {
    for (int y = 0; y <= rows - h; y++) {
      for (int x = 0; x <= cols - w; x++) {
        final probe = DeckTile(actionId: '__probe', x: x, y: y, w: w, h: h);
        if (canPlace(tiles, probe)) {
          return (x, y);
        }
      }
    }
    return null;
  }

  /// Build a curated 10-key standard hardware layout (2 wide 2x1 hero keys + 8 crisp 1x1 keys)
  /// tailored for one-handed recliner use.
  static List<DeckTile> buildPresetLayout(
    DeckPreset preset,
    List<String> availableIds,
  ) {
    final valid = availableIds.toSet();
    final tiles = <DeckTile>[];

    String? pickFirst(List<String> candidates) {
      for (final id in candidates) {
        if (valid.contains(id) && !tiles.any((t) => t.actionId == id)) {
          return id;
        }
      }
      for (final id in availableIds) {
        if (!tiles.any((t) => t.actionId == id)) {
          return id;
        }
      }
      return null;
    }

    void placeSlot(List<String> preferred, int x, int y, int w, int h) {
      final chosen = pickFirst(preferred);
      if (chosen == null) return;
      final candidate = DeckTile(actionId: chosen, x: x, y: y, w: w, h: h);
      if (canPlace(tiles, candidate)) {
        tiles.add(candidate);
      }
    }

    switch (preset) {
      case DeckPreset.daily:
        // Row 0: Voice input & Spotlight / command palette (2 x 2x1)
        placeSlot(['voice_input'], 0, 0, 2, 1);
        placeSlot(['spotlight', 'cmd_palette', 'quick_palette'], 2, 0, 2, 1);
        // Row 1: Core developer workspace control (4 x 1x1)
        placeSlot(['switch_app'], 0, 1, 1, 1);
        placeSlot(['mission_control'], 1, 1, 1, 1);
        placeSlot(['quick_palette', 'cmd_palette'], 2, 1, 1, 1);
        placeSlot(['terminal_interrupt'], 3, 1, 1, 1);
        // Row 2: Clipboard, select-all & region screenshot-to-clipboard (4 x 1x1)
        placeSlot(['copy'], 0, 2, 1, 1);
        placeSlot(['paste'], 1, 2, 1, 1);
        placeSlot(['select_all', 'undo'], 2, 2, 1, 1);
        placeSlot(['screenshot'], 3, 2, 1, 1);

      case DeckPreset.ide:
        placeSlot(['quick_open'], 0, 0, 2, 1);
        placeSlot(['cmd_palette'], 2, 0, 2, 1);
        placeSlot(['toggle_terminal'], 0, 1, 1, 1);
        placeSlot(['toggle_sidebar'], 1, 1, 1, 1);
        placeSlot(['find'], 2, 1, 1, 1);
        placeSlot(['terminal_interrupt'], 3, 1, 1, 1);
        placeSlot(['copy'], 0, 2, 1, 1);
        placeSlot(['paste'], 1, 2, 1, 1);
        placeSlot(['save'], 2, 2, 1, 1);
        placeSlot(['undo'], 3, 2, 1, 1);

      case DeckPreset.webDebug:
        placeSlot(['voice_input'], 0, 0, 2, 1);
        placeSlot(['refresh'], 2, 0, 2, 1);
        placeSlot(['prev_tab'], 0, 1, 1, 1);
        placeSlot(['next_tab'], 1, 1, 1, 1);
        placeSlot(['browser_back'], 2, 1, 1, 1);
        placeSlot(['close_tab'], 3, 1, 1, 1);
        placeSlot(['copy'], 0, 2, 1, 1);
        placeSlot(['paste'], 1, 2, 1, 1);
        placeSlot(['devtools'], 2, 2, 1, 1);
        placeSlot(['screenshot'], 3, 2, 1, 1);
    }

    return tiles;
  }

  /// Build an attractive default 4x3 Bento layout from available desktop action IDs.
  static List<DeckTile> buildDefaultLayout(List<String> availableIds) {
    return buildPresetLayout(DeckPreset.daily, availableIds);
  }

  /// Sanitize a loaded tile list against current valid desktop action IDs,
  /// guaranteeing zero overlaps and automatically refilling any vacated slots
  /// from the active preset so desktop config replacements never leave holes.
  static List<DeckTile> reconcile(
    List<DeckTile> saved,
    List<String> availableIds, {
    DeckPreset preset = DeckPreset.daily,
  }) {
    final valid = availableIds.toSet();
    final cleaned = <DeckTile>[];
    for (final t in saved) {
      if (!valid.contains(t.actionId)) continue;
      if (cleaned.any((e) => e.actionId == t.actionId)) continue;
      if (canPlace(cleaned, t)) {
        cleaned.add(t);
      }
    }
    if (cleaned.isEmpty && availableIds.isNotEmpty) {
      return buildPresetLayout(preset, availableIds);
    }
    // Refill any empty slots (e.g. when a desktop action id was replaced in config.yaml)
    // using the matching geometry from the active standard preset, then remaining available IDs.
    final template = buildPresetLayout(preset, availableIds);
    final usedIds = cleaned.map((e) => e.actionId).toSet();
    final remainingIds = availableIds.where((id) => !usedIds.contains(id)).toList();
    for (final slot in template) {
      if (canPlace(cleaned, slot)) {
        if (!usedIds.contains(slot.actionId)) {
          cleaned.add(slot);
          usedIds.add(slot.actionId);
          remainingIds.remove(slot.actionId);
        } else if (remainingIds.isNotEmpty) {
          final nextId = remainingIds.removeAt(0);
          cleaned.add(
            DeckTile(
              actionId: nextId,
              x: slot.x,
              y: slot.y,
              w: slot.w,
              h: slot.h,
            ),
          );
          usedIds.add(nextId);
        }
      }
    }
    return cleaned;
  }
}
