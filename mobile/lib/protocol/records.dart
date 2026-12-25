import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart'
    show AesGcm, SecretBox, SecretKeyData;
import 'frame.dart';

String clientNonce() {
  final random = Random.secure();
  return List.generate(
    32,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class Records {
  final _cipher = AesGcm.with256bits();
  final SecretKeyData key;
  int _sequence = 0;
  Records(String token, String direction, String context)
    : key = SecretKeyData(
        Hmac(
          sha256,
          utf8.encode(token),
        ).convert(utf8.encode('LD2:$direction:$context')).bytes,
      );
  Uint8List _nonce() {
    if (_sequence < 0) throw StateError('record limit');
    return (ByteData(12)..setUint64(4, _sequence++)).buffer.asUint8List();
  }

  Future<Uint8List> seal(Uint8List frame) async {
    final box = await _cipher.encrypt(frame, secretKey: key, nonce: _nonce());
    final ct = box.cipherText;
    final mac = box.mac.bytes;
    final out = Uint8List(3 + ct.length + mac.length);
    out[0] = 254;
    out[1] = frame[1];
    out[2] = frame[2];
    out.setRange(3, 3 + ct.length, ct);
    out.setRange(3 + ct.length, out.length, mac);
    return out;
  }

  Future<RawFrame> open(RawFrame record) async {
    if (record.msgType != 254) throw const FormatException();
    final bytes = await _cipher.decrypt(
      SecretBox.fromConcatenation(
        [..._nonce(), ...record.payload],
        nonceLength: 12,
        macLength: 16,
      ),
      secretKey: key,
    );
    if (bytes.length != 3 + bytes[1] + 256 * bytes[2]) {
      throw const FormatException();
    }
    return RawFrame(bytes.first, Uint8List.fromList(bytes.sublist(3)));
  }
}
