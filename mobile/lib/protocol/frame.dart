import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

class MsgType {
  static const int authChallenge = 0x01;
  static const int authResponse = 0x02;
  static const int authResult = 0x03;
  static const int ping = 0x04;
  static const int pong = 0x05;
  static const int configSync = 0x06;
  static const int mouseMove = 0x10;
  static const int mouseButton = 0x11;
  static const int mouseScroll = 0x12;
  static const int actionTrigger = 0x20;
  static const int actionResult = 0x21;
  static const int keyText = 0x22;
}

class MouseButtonKind {
  static const int left = 0;
  static const int right = 1;
  static const int middle = 2;
}

class MouseButtonAction {
  static const int up = 0;
  static const int down = 1;
  static const int click = 2;
  static const int doubleClick = 3;
}

class RawFrame {
  final int msgType;
  final Uint8List payload;

  const RawFrame(this.msgType, this.payload);

  Map<String, dynamic> decodeJson() {
    return jsonDecode(utf8.decode(payload)) as Map<String, dynamic>;
  }

  int decodeUint64Le() {
    final bd = ByteData.sublistView(payload);
    return bd.getUint64(0, Endian.little);
  }
}

/// Compute lowercase hex HMAC-SHA256(key = token, msg = nonce) matching Rust `lazydeck-protocol`.
String computeHmacHex(String token, String nonce) {
  final hmac = Hmac(sha256, utf8.encode(token));
  return hmac.convert(utf8.encode(nonce)).toString();
}

const int maxFramePayloadLen = 0xFFFF;

Uint8List encodeRawFrame(int msgType, List<int> payload) {
  final len = payload.length;
  if (len > maxFramePayloadLen) {
    throw RangeError.range(
      len,
      0,
      maxFramePayloadLen,
      'payload.length',
      'Frame payload exceeds 16-bit protocol limit',
    );
  }
  final out = Uint8List(3 + len);
  out[0] = msgType;
  out[1] = len & 0xFF;
  out[2] = (len >> 8) & 0xFF;
  if (len > 0) {
    out.setRange(3, 3 + len, payload);
  }
  return out;
}

Uint8List encodeJsonFrame(int msgType, Map<String, dynamic> json) {
  return encodeRawFrame(msgType, utf8.encode(jsonEncode(json)));
}

Uint8List encodeMouseMove(int dx, int dy) {
  final out = Uint8List(7);
  final bd = ByteData.sublistView(out);
  out[0] = MsgType.mouseMove;
  bd.setUint16(1, 4, Endian.little);
  bd.setInt16(3, dx.clamp(-32768, 32767), Endian.little);
  bd.setInt16(5, dy.clamp(-32768, 32767), Endian.little);
  return out;
}

Uint8List encodeMouseScroll(int dx, int dy) {
  final out = Uint8List(7);
  final bd = ByteData.sublistView(out);
  out[0] = MsgType.mouseScroll;
  bd.setUint16(1, 4, Endian.little);
  bd.setInt16(3, dx.clamp(-32768, 32767), Endian.little);
  bd.setInt16(5, dy.clamp(-32768, 32767), Endian.little);
  return out;
}

Uint8List encodeMouseButton(int button, int action) {
  final out = Uint8List(5);
  out[0] = MsgType.mouseButton;
  out[1] = 2;
  out[2] = 0;
  out[3] = button;
  out[4] = action;
  return out;
}

Uint8List encodePing(int timestampMs) {
  final out = Uint8List(11);
  final bd = ByteData.sublistView(out);
  out[0] = MsgType.ping;
  bd.setUint16(1, 8, Endian.little);
  bd.setUint64(3, timestampMs, Endian.little);
  return out;
}

Uint8List encodePong(int timestampMs) {
  final out = Uint8List(11);
  final bd = ByteData.sublistView(out);
  out[0] = MsgType.pong;
  bd.setUint16(1, 8, Endian.little);
  bd.setUint64(3, timestampMs, Endian.little);
  return out;
}

/// Incremental stream decoder for `[MsgType: 1B][PayloadLen: 2B LE][Payload]`.
class FrameStreamDecoder {
  final BytesBuilder _buffer = BytesBuilder(copy: false);

  void add(Uint8List chunk, void Function(RawFrame frame) onFrame) {
    _buffer.add(chunk);
    var data = _buffer.takeBytes();
    var offset = 0;

    while (data.length - offset >= 3) {
      final msgType = data[offset];
      final len =
          (data[offset + 1] | (data[offset + 2] << 8)) +
          (msgType == 254 ? 19 : 0);
      if (data.length - offset < 3 + len) {
        break;
      }
      final payload = Uint8List.sublistView(data, offset + 3, offset + 3 + len);
      onFrame(RawFrame(msgType, Uint8List.fromList(payload)));
      offset += 3 + len;
    }

    if (offset < data.length) {
      _buffer.add(Uint8List.sublistView(data, offset));
    }
  }

  void clear() {
    _buffer.clear();
  }
}
