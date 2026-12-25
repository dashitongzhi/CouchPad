import 'dart:async';
import 'package:lazydeck/protocol/frame.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:lazydeck/protocol/records.dart';
import 'package:lazydeck/transport/lazydeck_client.dart';

void main() {
  test(
    'Rust daemon accepts encrypted Flutter and legacy mobile clients',
    () async {
      final dir = await Directory.systemTemp.createTemp('ld-interop');
      addTearDown(() => dir.delete(recursive: true));
      final portProbe = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final port = portProbe.port;
      await portProbe.close();
      final token = clientNonce();
      final config = File('${dir.path}/config.yaml');
      await config.writeAsString(
        (await File('../desktop/config.example.yaml').readAsString())
            .replaceFirst('token: ""', 'token: "$token"')
            .replaceFirst('lan_port: 19420', 'lan_port: $port'),
      );
      final daemon = await Process.start(
        '../desktop/target/debug/lazydeck-daemon',
        ['--no-qr', '--no-mdns', '--no-usb', '--config', config.path],
      );
      daemon.stdout.drain<void>();
      daemon.stderr.drain<void>();
      addTearDown(() async {
        daemon.kill();
        await daemon.exitCode;
      });
      final sync = Completer<void>(), pong = Completer<void>();
      final client = LazyDeckClient(
        onStatusChanged: (_, ch, msg) {},
        onActionResult: (_, msg) {},
        onConfigSync: (cfg) {
          if (cfg.groups.isNotEmpty && !sync.isCompleted) sync.complete();
        },
        onRttUpdated: (_) {
          if (!pong.isCompleted) pong.complete();
        },
      );
      addTearDown(client.dispose);
      await client.configureAndStart(
        host: '127.0.0.1',
        lanPort: port,
        usbPort: 19421,
        token: token,
        mode: ConnectionMode.lanOnly,
      );
      await Future.wait([
        sync.future,
        pong.future,
      ]).timeout(const Duration(seconds: 10));
      final old = await Socket.connect('127.0.0.1', port);
      addTearDown(old.destroy);
      final decoder = FrameStreamDecoder();
      final legacyPong = Completer<int>();
      old.listen(
        (bytes) => decoder.add(bytes, (frame) {
          switch (frame.msgType) {
            case MsgType.authChallenge:
              final nonce = frame.decodeJson()['nonce'] as String;
              old.add(
                encodeJsonFrame(MsgType.authResponse, {
                  'hmac': computeHmacHex(token, nonce),
                  'client': 'iPhone',
                }),
              );
            case MsgType.authResult:
              expect(frame.decodeJson()['ok'], true);
              old.add(encodePing(47));
            case MsgType.pong:
              legacyPong.complete(frame.decodeUint64Le());
          }
        }),
      );
      expect(await legacyPong.future.timeout(const Duration(seconds: 5)), 47);
    },
    skip: Platform.environment['LD_INTEROP'] != '1',
  );
}
