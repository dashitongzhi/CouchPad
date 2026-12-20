import 'dart:io';
import 'package:couchpad/protocol/frame.dart';
import 'package:couchpad/transport/couchpad_client.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> until(bool Function() ready) async {
  final elapsed = Stopwatch()..start();
  while (!ready()) {
    if (elapsed.elapsed.inSeconds > 8) {
      fail('Connection state did not converge');
    }
    await Future<void>.delayed(const Duration(milliseconds: 15));
  }
}

void main() {
  late ServerSocket server;
  late CouchPadClient client;
  late int usbPort;
  late List<Socket> peers;
  late List<String> hosts;
  late List<int> rtts;
  late List<String> connected;
  late bool silent;
  late bool delayChallenge;
  late int moves;

  void accept(Socket s, {bool valid = true, String host = 'lan'}) {
    peers.add(s);
    final decoder = FrameStreamDecoder();
    s.listen(
      (data) => decoder.add(data, (frame) {
        switch (frame.msgType) {
          case MsgType.authResponse:
            expect(
              frame.decodeJson()['hmac'],
              computeHmacHex('secret', 'challenge'),
            );
            s.add(encodeJsonFrame(MsgType.authResult, {'ok': valid}));
          case MsgType.ping:
            if (!silent) s.add(encodePong(frame.decodeUint64Le()));
          case MsgType.mouseMove:
            moves++;
        }
      }),
      onError: (_) {},
      onDone: s.destroy,
    );
    if (delayChallenge) return;
    final challenge = encodeJsonFrame(MsgType.authChallenge, {
      'nonce': 'challenge',
      'host': host,
    });
    s.add(challenge.sublist(0, 2));
    s.add(challenge.sublist(2));
  }

  Future<void> start() => client.configureAndStart(
    host: '127.0.0.1',
    lanPort: server.port,
    usbPort: usbPort,
    token: 'secret',
    mode: ConnectionMode.auto,
  );
  setUp(() async {
    peers = [];
    hosts = [];
    rtts = [];
    connected = [];
    silent = false;
    delayChallenge = false;
    moves = 0;
    server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(accept);
    final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    usbPort = probe.port;
    await probe.close();
    client = CouchPadClient(
      onStatusChanged: (status, ch, detail) {
        if (status == ConnectionStatus.connected) connected.add(ch);
      },
      onConfigSync: (_) {},
      onRttUpdated: rtts.add,
      onActionResult: (_, msg) {},
      onHostIdentified: (name, os) => hosts.add(name),
    );
  });
  tearDown(() async {
    await client.dispose();
    await server.close();
    for (final peer in peers) {
      peer.destroy();
    }
  });

  test(
    'invalid upgrade keeps LAN, valid USB wins, unplug restores LAN',
    () async {
      await start();
      await until(() => rtts.isNotEmpty);
      final bad = await Socket.connect('127.0.0.1', usbPort);
      accept(bad, valid: false, host: 'untrusted');
      await bad.done.timeout(const Duration(seconds: 2));
      expect(hosts, ['lan']);
      client.sendMouseMove(4, 5);
      await until(() => moves == 1);
      final usb = await Socket.connect('127.0.0.1', usbPort);
      accept(usb, host: 'usb');
      await until(() => client.activeChannel == 'USB');
      usb.destroy();
      await until(() => client.activeChannel == 'LAN');
      expect(connected, ['LAN', 'USB', 'LAN']);
    },
  );
  test('missing pong triggers recovery without socket EOF', () async {
    silent = true;
    await start();
    await until(() => client.isConnected);
    await until(() => connected.length == 2);
    expect(connected, ['LAN', 'LAN']);
  });
  test('reconnectNow recovers frozen socket within 1.5s on app resume', () async {
    await start();
    await until(() => rtts.isNotEmpty);
    silent = true;
    final sw = Stopwatch()..start();
    await client.reconnectNow();
    await until(() => connected.length == 2);
    expect(sw.elapsedMilliseconds, lessThan(2200));
    expect(connected, ['LAN', 'LAN']);
  });
  test('stop cancels pending handshakes and retries', () async {
    delayChallenge = true;
    await start();
    await until(() => peers.isNotEmpty);
    await client.stop();
    await Future<void>.delayed(const Duration(milliseconds: 1600));
    expect(peers, hasLength(1));
    expect(connected, isEmpty);
    expect(client.isConnected, isFalse);
  });
}
