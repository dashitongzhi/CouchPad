import 'package:lazydeck/protocol/records.dart';
import 'dart:convert';
import 'package:lazydeck/app/state.dart';
import 'package:lazydeck/protocol/frame.dart';
import 'package:lazydeck/transport/lazydeck_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('BLE starts on request and accepts a fragmented handshake', () async {
    const channel = MethodChannel('com.kral.lazydeck/ble');
    const events = EventChannel('com.kral.lazydeck/ble_events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final nonce = clientNonce();
    final sent = <Uint8List>[];
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'send') sent.add(call.arguments as Uint8List);
      return true;
    });
    messenger.setMockMethodCallHandler(
      MethodChannel(events.name),
      (call) async => null,
    );
    Future<void> emit(Map<String, dynamic> value) async {
      await messenger.handlePlatformMessage(
        events.name,
        const StandardMethodCodec().encodeSuccessEnvelope(value),
        null,
      );
      await Future<void>.delayed(Duration.zero);
    }

    final c = LazyDeckClient(
      onStatusChanged: (_, ch, msg) {},
      onRttUpdated: (_) {},
      onActionResult: (_, msg) {},
      onConfigSync: (_) {},
    );
    addTearDown(() async {
      await c.dispose();
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(MethodChannel(events.name), null);
    });
    await c.configureAndStart(
      host: '',
      lanPort: 19420,
      usbPort: 19421,
      token: 'secret',
      mode: ConnectionMode.bleOnly,
    );
    await emit({'type': 'connected'});
    final challenge = encodeJsonFrame(MsgType.authChallenge, {
      'nonce': nonce,
      'proto': 2,
      'host': 'PC',
    });
    await emit({'type': 'data', 'bytes': challenge.sublist(0, 2)});
    expect(sent, isEmpty);
    await emit({'type': 'data', 'bytes': challenge.sublist(2)});
    expect(sent.single.first, MsgType.authResponse);
    final response = jsonDecode(utf8.decode(sent.single.sublist(3)));
    final context = "$nonce:${response['client_nonce']}";
    final server = Records('secret', 'server', context);
    await emit({
      'type': 'data',
      'bytes': await server.seal(
        encodeJsonFrame(MsgType.authResult, {'ok': true}),
      ),
    });
    expect(c.activeChannel, 'BLE');
    c.sendMouseMove(1, 2);
    await Future<void>.delayed(Duration.zero);
    expect(sent.map((e) => e.first), [MsgType.authResponse, 254, 254]);
    await c.stop();
    expect(calls.last, 'stop');
  });
  test(
    'forgetting current computer persists without switching to another computer',
    () async {
      SharedPreferences.setMockInitialValues({
        'cp_token': 'one',
        'cp_mode': 2,
        'cp_saved_devices_v1': jsonEncode([
          {'token': 'one'},
          {'token': 'two'},
        ]),
      });
      final c = LazyDeckController();
      addTearDown(c.dispose);
      await c.init();
      await c.removeSavedDevice('one');
      final next = LazyDeckController();
      addTearDown(next.dispose);
      await next.init();
      expect(next.token, isEmpty);
      expect(next.savedDevices.single.token, 'two');
    },
  );
}
