import 'package:flutter_test/flutter_test.dart';
import 'package:lazydeck/protocol/frame.dart';
import 'package:lazydeck/protocol/records.dart';

void main() {
  test('fragmented maximum frame preserves all bytes', () async {
    final frame = encodeRawFrame(MsgType.keyText, List.filled(65535, 42));
    final wire = await Records('secret', 'server', 'fixture').seal(frame);
    final decoded = <RawFrame>[];
    final decoder = FrameStreamDecoder();
    decoder.add(wire.sublist(0, 65538), decoded.add);
    expect(decoded, isEmpty);
    decoder.add(wire.sublist(65538), decoded.add);
    final opened = await Records(
      'secret',
      'server',
      'fixture',
    ).open(decoded.single);
    expect(opened.payload, frame.sublist(3));
  });
  test('session and direction keys are distinct', () async {
    final wire = await Records(
      'secret',
      'server',
      'fixture',
    ).seal(encodePing(3));
    final frame = RawFrame(wire.first, wire.sublist(3));
    await expectLater(
      Records('secret', 'client', 'fixture').open(frame),
      throwsA(anything),
    );
    await expectLater(
      Records('secret', 'server', 'different').open(frame),
      throwsA(anything),
    );
  });
}
