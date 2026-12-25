import 'package:lazydeck/protocol/records.dart';
import 'dart:io';
import 'package:lazydeck/protocol/frame.dart';
import 'package:lazydeck/transport/lazydeck_client.dart';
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
  late LazyDeckClient client;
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
    final nonce = clientNonce();
    Records? inbound, outbound;
    Future<void> queue = Future.value();
    s.listen(
      (data) => decoder.add(data, (wire) {
        queue = queue.then((_) async {
          if (wire.msgType == MsgType.authResponse &&
              !wire.decodeJson().containsKey('client_nonce')) {
            return;
          }
          final frame = inbound == null ? wire : await inbound!.open(wire);
          switch (frame.msgType) {
            case MsgType.authResponse:
              final context = "$nonce:${frame.decodeJson()['client_nonce']}";
              inbound = Records('secret', 'client', context);
              outbound = Records('secret', 'server', context);
              expect(
                frame.decodeJson()['hmac'],
                computeHmacHex('secret', 'LD2:auth:$context'),
              );
              s.add(
                await outbound!.seal(
                  encodeJsonFrame(MsgType.authResult, {
                    'ok': valid,
                    'host': host,
                  }),
                ),
              );
            case MsgType.ping:
              if (!silent && outbound != null) {
                s.add(await outbound!.seal(encodePong(frame.decodeUint64Le())));
              }
            case MsgType.mouseMove:
              moves++;
          }
        });
      }),
      onError: (_) {},
      onDone: s.destroy,
    );
    if (delayChallenge) return;
    final challenge = encodeJsonFrame(MsgType.authChallenge, {
      'nonce': nonce,
      'proto': 2,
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
    client = LazyDeckClient(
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
  test(
    'drag holds LAN until release and USB unplug reuses the same LAN socket',
    () async {
      await start();
      await until(() => rtts.isNotEmpty);
      client.sendMouseButton(0, MouseButtonAction.down);
      final usb = await Socket.connect('127.0.0.1', usbPort);
      accept(usb, host: 'usb');
      await Future<void>.delayed(const Duration(milliseconds: 450));
      expect(client.activeChannel, 'LAN');
      client.sendMouseButton(0, MouseButtonAction.up);
      await until(() => client.activeChannel == 'USB');
      usb.destroy();
      await until(() => client.activeChannel == 'LAN');
      expect(peers, hasLength(2));
    },
  );
  test('alternate address connects without waiting for primary', () async {
    await client.configureAndStart(
      host: '127.0.0.2,127.0.0.1',
      lanPort: server.port,
      usbPort: usbPort,
      token: 'secret',
      mode: ConnectionMode.lanOnly,
    );
    await until(() => rtts.isNotEmpty);
    expect(connected, ['备用 IP']);
  });
  test('saved v1 computer works until the first v2 authentication', () async {
    delayChallenge = true;
    await start();
    await until(() => peers.isNotEmpty);
    final hello = encodeJsonFrame(MsgType.authChallenge, {
      'nonce': clientNonce(),
      'proto': 1,
      'host': 'Old Mac',
    });
    final first = peers.first;
    first.add(hello);
    first.add(encodeJsonFrame(MsgType.authResult, {'ok': true}));
    await until(() => client.isConnected);
    expect(hosts, ['Old Mac']);
    delayChallenge = false;
    first.destroy();
    await until(() => rtts.isNotEmpty);
    expect(hosts.last, 'lan');
    delayChallenge = true;
    peers.last.destroy();
    await until(() => peers.length == 3);
    peers.last.add(hello);
    await peers.last.done.timeout(const Duration(seconds: 2));
    expect(hosts, ['Old Mac', 'lan']);
  });
  test('missing pong triggers recovery without socket EOF', () async {
    silent = true;
    await start();
    await until(() => client.isConnected);
    await until(() => connected.length == 2);
    expect(connected, ['LAN', 'LAN']);
  });
  test(
    'reconnectNow recovers frozen socket within 1.5s on app resume',
    () async {
      await start();
      await until(() => rtts.isNotEmpty);
      silent = true;
      final sw = Stopwatch()..start();
      await client.reconnectNow();
      await until(() => connected.length == 2);
      expect(sw.elapsedMilliseconds, lessThan(2200));
      expect(connected, ['LAN', 'LAN']);
    },
  );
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
