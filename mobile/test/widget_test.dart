import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';

import 'package:lazydeck/protocol/frame.dart';
import 'package:lazydeck/protocol/models.dart';
import 'package:lazydeck/utils/accel.dart';
import 'package:lazydeck/utils/bento_grid.dart';

void main() {
  test('binary mouse move frame matches 7-byte Rust wire format', () {
    final encoded = encodeMouseMove(-128, 345);
    expect(encoded.length, 7);
    expect(encoded[0], MsgType.mouseMove);

    final decoder = FrameStreamDecoder();
    final frames = <RawFrame>[];
    // Feed in fragmented chunks to verify incremental framing
    decoder.add(Uint8List.sublistView(encoded, 0, 2), frames.add);
    expect(frames, isEmpty);
    decoder.add(Uint8List.sublistView(encoded, 2), frames.add);

    expect(frames.length, 1);
    expect(frames.first.msgType, MsgType.mouseMove);
    final bd = ByteData.sublistView(frames.first.payload);
    expect(bd.getInt16(0, Endian.little), -128);
    expect(bd.getInt16(2, Endian.little), 345);
  });

  test('HMAC-SHA256 digest is 64-char lowercase hex', () {
    final sig = computeHmacHex('secret-token', 'nonce-123');
    expect(sig.length, 64);
    expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(sig), isTrue);
  });

  test('pointer accelerator preserves sub-pixel precision on slow drags', () {
    final accel = PointerAccelerator();
    var totalX = 0;
    for (var i = 0; i < 10; i++) {
      final (dx, _) = accel.transform(0.5, 0, 1.0);
      totalX += dx;
    }
    expect(totalX, greaterThan(0));
  });

  test('Bento 4x3 engine prevents overlaps on move and resize', () {
    final tiles = [
      const DeckTile(actionId: 'a', x: 0, y: 0, w: 2, h: 1),
      const DeckTile(actionId: 'b', x: 2, y: 0, w: 1, h: 1),
    ];

    // Expanding 'a' into 'b' must be rejected
    expect(BentoGridEngine.tryResize(tiles, 'a', 3, 1), isNull);

    // Expanding 'a' vertically into free space succeeds (up to 4x3 bounds)
    final resized = BentoGridEngine.tryResize(tiles, 'a', 2, 3);
    expect(resized, isNotNull);
    expect(resized!.first.h, 3);

    // Moving 'b' onto free cell (3, 2) succeeds
    final moved = BentoGridEngine.tryMove(resized, 'b', 3, 2);
    expect(moved, isNotNull);
    expect(moved![1].x, 3);
    expect(moved[1].y, 2);

    // Moving 'b' onto occupied (0, 0) fails (different size, no overlap)
    expect(BentoGridEngine.tryMove(moved, 'b', 0, 0), isNull);
  });

  test('Bento 4x3 engine supports max 12 tiles of 1x1 and full 4x3 tile', () {
    final full = [const DeckTile(actionId: 'mega', x: 0, y: 0, w: 4, h: 3)];
    expect(BentoGridEngine.inBounds(full.first), isTrue);
    expect(BentoGridEngine.findFirstFreeSlot(full), isNull);

    final twelve = <DeckTile>[];
    for (var i = 0; i < 12; i++) {
      final slot = BentoGridEngine.findFirstFreeSlot(twelve);
      expect(slot, isNotNull);
      twelve.add(DeckTile(actionId: 'k$i', x: slot!.$1, y: slot.$2, w: 1, h: 1));
    }
    expect(twelve.length, 12);
    expect(BentoGridEngine.findFirstFreeSlot(twelve), isNull);
  });

  test('Bento 4x3 engine supports upward and leftward expansion from bottom/right edges', () {
    final tiles = [
      const DeckTile(actionId: 'top', x: 0, y: 0, w: 2, h: 1),
      const DeckTile(actionId: 'bottom_right', x: 3, y: 2, w: 1, h: 1),
    ];

    // Dragging bottom-right 1x1 upward by 1 cell and leftward by 1 cell -> (2, 1, 2x2)
    final cand = BentoGridEngine.computeFourWayResizeCandidate(tiles[1], -1, -1);
    expect(cand.x, 2);
    expect(cand.y, 1);
    expect(cand.w, 2);
    expect(cand.h, 2);

    final resized = BentoGridEngine.tryResizeRect(
      tiles,
      'bottom_right',
      cand.x,
      cand.y,
      cand.w,
      cand.h,
    );
    expect(resized, isNotNull);
    expect(resized![1].y, 1);
    expect(resized[1].h, 2);
  });

  test('ConfigSyncModel parses audio_inputs and structured audio_input_devices', () {
    final model = ConfigSyncModel.fromJson({
      'version': 2,
      'default_sensitivity': 1.6,
      'natural_scroll': false,
      'groups': [],
      'audio_inputs': ['USB Mic [0000aaaa]'],
      'audio_input_devices': [
        {
          'id': '{0.0.1.00000000}.{11111111-aaaa-bbbb-cccc-00000000aaaa}',
          'name': 'USB Mic',
          'is_default': true,
          'available': true,
          'state': 'active',
        },
      ],
    });
    expect(model.version, 2);
    expect(model.audioInputs, ['USB Mic [0000aaaa]']);
    expect(model.audioInputDevices, hasLength(1));
    expect(model.audioInputDevices.first.name, 'USB Mic');
    expect(model.audioInputDevices.first.isDefault, isTrue);
    expect(model.audioInputDevices.first.available, isTrue);
    expect(model.audioInputDevices.first.state, 'active');
  });

  test('encodeRawFrame rejects payloads exceeding 16-bit frame length limit', () {
    expect(
      () => encodeRawFrame(MsgType.keyText, List<int>.filled(65536, 0x41)),
      throwsRangeError,
    );
  });

  test('DeckTile.fromJson clamps invalid coordinates and reconcile refills moved slots', () {
    final sanitized = DeckTile.fromJson({
      'id': 'bad',
      'x': 99,
      'y': -5,
      'w': 10,
      'h': 0,
    });
    expect(BentoGridEngine.inBounds(sanitized), isTrue);
    expect(BentoGridEngine.tryMove([sanitized], 'bad', 2, 1), isNotNull);

    final reconciled = BentoGridEngine.reconcile(
      const [DeckTile(actionId: 'a', x: 0, y: 0, w: 2, h: 1)],
      const ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'],
    );
    expect(reconciled.length, greaterThan(1));
  });
}
