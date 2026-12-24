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
    final sent = <int>[];
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'send') sent.add((call.arguments as Uint8List).first);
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
      'nonce': 'test',
      'host': 'PC',
    });
    await emit({'type': 'data', 'bytes': challenge.sublist(0, 2)});
    expect(sent, isEmpty);
    await emit({'type': 'data', 'bytes': challenge.sublist(2)});
    expect(sent, [MsgType.authResponse]);
    await emit({
      'type': 'data',
      'bytes': encodeJsonFrame(MsgType.authResult, {'ok': true}),
    });
    expect(c.activeChannel, 'BLE');
    c.sendMouseMove(1, 2);
    expect(sent, [MsgType.authResponse, MsgType.ping, MsgType.mouseMove]);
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
