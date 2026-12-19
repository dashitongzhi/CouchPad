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
    return DeckTile(
      actionId: (json['id'] as String? ?? '').trim(),
      x: (json['x'] as num?)?.toInt() ?? 0,
      y: (json['y'] as num?)?.toInt() ?? 0,
      w: (json['w'] as num?)?.toInt() ?? 1,
      h: (json['h'] as num?)?.toInt() ?? 1,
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
    final clampedX = targetX.clamp(0, cols - current.w);
    final clampedY = targetY.clamp(0, rows - current.h);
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

    // Smart swap if colliding with a single tile of identical size
    if (blockers.length == 1) {
      final other = blockers.first;
      if (other.w == current.w && other.h == current.h) {
        final otherIdx = tiles.indexWhere((t) => t.actionId == other.actionId);
        final swappedOther = other.copyWith(x: current.x, y: current.y);
        final next = List<DeckTile>.from(tiles);
        next[idx] = moved;
        next[otherIdx] = swappedOther;
        // Double-check zero overlap
        if (canPlace(next, swappedOther, ignoreId: swappedOther.actionId) &&
            canPlace(next, moved, ignoreId: moved.actionId)) {
          return next;
        }
      }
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
    int newX = tile.x;
    int newW = tile.w;
    if (dw >= 0) {
      newW = (tile.w + dw).clamp(1, cols - tile.x);
    } else if (tile.w + dw >= 1) {
      newW = tile.w + dw;
    } else {
      final extraLeft = (1 - (tile.w + dw)).clamp(0, tile.x);
      newX = tile.x - extraLeft;
      newW = 1 + extraLeft;
    }

    int newY = tile.y;
    int newH = tile.h;
    if (dh >= 0) {
      newH = (tile.h + dh).clamp(1, rows - tile.y);
    } else if (tile.h + dh >= 1) {
      newH = tile.h + dh;
    } else {
      final extraUp = (1 - (tile.h + dh)).clamp(0, tile.y);
      newY = tile.y - extraUp;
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

  /// Build an attractive default 4x3 Bento layout from available desktop action IDs.
  static List<DeckTile> buildDefaultLayout(List<String> availableIds) {
    final valid = availableIds.toSet();
    final tiles = <DeckTile>[];

    void addIfPresent(String id, int x, int y, int w, int h) {
      if (!valid.contains(id)) return;
      if (tiles.any((t) => t.actionId == id)) return;
      final candidate = DeckTile(actionId: id, x: x, y: y, w: w, h: h);
      if (canPlace(tiles, candidate)) {
        tiles.add(candidate);
      }
    }

    // Row 0: Two wide 2x1 hero voice triggers
    addIfPresent('voice_input', 0, 0, 2, 1);
    addIfPresent('kettu_voice', 2, 0, 2, 1);

    // Row 1: Core Kettu & App navigation (4 x 1x1)
    addIfPresent('switch_app', 0, 1, 1, 1);
    addIfPresent('kettu_prev', 1, 1, 1, 1);
    addIfPresent('kettu_next', 2, 1, 1, 1);
    addIfPresent('kettu_focus', 3, 1, 1, 1);

    // Row 2: Everyday dev & media keys (4 x 1x1)
    addIfPresent('copy', 0, 2, 1, 1);
    addIfPresent('paste', 1, 2, 1, 1);
    addIfPresent('screenshot', 2, 2, 1, 1);
    addIfPresent('play_pause', 3, 2, 1, 1);

    // Fill any remaining free 1x1 cells from available actions
    for (final id in availableIds) {
      if (tiles.any((t) => t.actionId == id)) continue;
      final slot = findFirstFreeSlot(tiles, w: 1, h: 1);
      if (slot == null) break;
      tiles.add(DeckTile(actionId: id, x: slot.$1, y: slot.$2, w: 1, h: 1));
    }

    return tiles;
  }

  /// Sanitize a loaded tile list against current valid desktop action IDs,
  /// guaranteeing zero overlaps and bounds integrity.
  static List<DeckTile> reconcile(
    List<DeckTile> saved,
    List<String> availableIds,
  ) {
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
      return buildDefaultLayout(availableIds);
    }
    return cleaned;
  }
}
