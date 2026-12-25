import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/frame.dart';
import '../protocol/records.dart';
import '../protocol/models.dart';

enum ConnectionMode { auto, usbOnly, lanOnly, autoBle, bleOnly }

enum ConnectionStatus {
  disconnected,
  listening,
  connecting,
  authenticating,
  connected,
}

class LazyDeckClient {
  final void Function(ConnectionStatus status, String channel, String? detail)
  onStatusChanged;
  final void Function(ConfigSyncModel config) onConfigSync;
  final void Function(int rttMs) onRttUpdated;
  final void Function(bool ok, String message) onActionResult;
  final void Function(String hosts, int port)? onResolved;
  final void Function(String hostName, String osName)? onHostIdentified;

  LazyDeckClient({
    required this.onStatusChanged,
    required this.onConfigSync,
    required this.onRttUpdated,
    required this.onActionResult,
    this.onHostIdentified,
    this.onResolved,
  });

  String _host = '';
  final _discovered = <(String, int)>[];
  int _cursor = 0;
  Timer? _networkTimer;
  String? _network;
  Future<void> _watchNetwork(int epoch) async {
    if (epoch != _epoch || _disposed || !_lan) return;
    try {
      if (isConnected) return;
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      if (epoch != _epoch || isConnected) return;
      final addresses = [
        for (final i in interfaces)
          for (final a in i.addresses) '${i.name}=${a.address}',
      ]..sort();
      final signature = addresses.join(',');
      final changed = _network != null && _network != signature;
      _network = signature;
      if (changed) {
        _cursor = 0;
        _discovered.clear();
        _retry.remove('LAN')?.cancel();
        _retry.remove('WAN')?.cancel();
        final discovery = _discovery;
        _discovery = null;
        await discovery?.cancel();
        if (epoch != _epoch || isConnected) return;
        if (_native.containsKey('AWDL')) await _pauseNative('AWDL');
        if (epoch != _epoch || isConnected) return;
      }
      // A Windows hotspot is just a candidate. Only authenticated v2
      // sessions may replace the primary address.
      final hotspot = ('192.168.137.1', _lanPort);
      if ((_targetOs == 'windows' || _hostName.toLowerCase() == 'windows') &&
          !_addresses.contains(hotspot.$1) &&
          !_discovered.contains(hotspot) &&
          interfaces.any(
            (i) =>
                (i.name == 'en0' || i.name.startsWith('wlan')) &&
                i.addresses.any((ip) => ip.address.startsWith('192.168.137.')),
          )) {
        _discovered.add(hotspot);
      }
    } on Exception {
      // Keep using the saved address when the OS cannot list interfaces.
    } finally {
      if (epoch == _epoch && !_disposed) {
        _networkTimer = Timer(
          const Duration(seconds: 2),
          () => _watchNetwork(epoch),
        );
        if (!isConnected) _discover();
      }
    }
  }

  StreamSubscription<dynamic>? _discovery;
  List<String> get _addresses => _host
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .take(2)
      .toList();
  static bool _overlay(String host) {
    final ip = InternetAddress.tryParse(host);
    return ip != null &&
        ip.type == InternetAddressType.IPv4 &&
        ip.rawAddress[0] == 100 &&
        (ip.rawAddress[1] & 192) == 64;
  }

  void _browse() {
    if (!Platform.isAndroid || _discovery != null) return;
    final epoch = _epoch;
    _discovery = const EventChannel('com.kral.lazydeck/discovery')
        .receiveBroadcastStream()
        .listen(
          (event) {
            if (epoch != _epoch || event is! List || event.length != 2) return;
            final address = event[0] as String;
            final port = event[1] as int;
            final ip = InternetAddress.tryParse(address);
            if (ip == null ||
                ip.isLoopback ||
                ip.isMulticast ||
                port <= 0 ||
                port > 65535) {
              return;
            }
            final endpoint = (address, port);
            _discovered.remove(endpoint);
            _discovered.insert(0, endpoint);
            if (_discovered.length > 16) _discovered.removeLast();
            if (_wanted('LAN')) {
              _retry.remove('LAN')?.cancel();
              _dial('LAN');
            }
          },
          onError: (_) {
            if (epoch == _epoch) {
              _discovery?.cancel();
              _discovery = null;
              _later('NSD', 5000);
            }
          },
        );
  }

  String _hostName = '';
  String _targetOs = '';
  int _lanPort = 19420;
  int _usbPort = 19421;
  String _token = '';
  bool _requireV2 = false;
  SharedPreferences? _prefs;
  String get _pinKey => 'ld_v2_${computeHmacHex(_token, 'protocol-pin')}';
  ConnectionMode _mode = ConnectionMode.auto;

  int _epoch = 0, _reqSeq = 0;
  bool _disposed = false;
  final _links = <String, _Link>{};
  final _native = <String, StreamSubscription<dynamic>>{};
  final _retry = <String, Timer>{};
  final _dialing = <String>{};
  final _clock = Stopwatch()..start();
  ServerSocket? _usbServer;
  _Link? _active;
  final _held = <int>{};
  int _lastSwitch = 0;
  Timer? _resumeProbe;
  Future<void> _shutdown = Future.value();
  bool get isConnected => _active != null;
  bool get _authenticated => isConnected;
  String get activeChannel => _active?.name ?? '';
  bool get _auto =>
      _mode == ConnectionMode.auto || _mode == ConnectionMode.autoBle;
  bool get _usb => _auto || _mode == ConnectionMode.usbOnly;
  bool get _lan =>
      (_auto || _mode == ConnectionMode.lanOnly) && _addresses.isNotEmpty;

  bool _wanted(String name) =>
      _token.isNotEmpty && !_disposed && !_links.containsKey(name);
  bool _current(_Link l) => _links[l.name] == l;
  static MethodChannel _method(String name) =>
      MethodChannel('com.kral.lazydeck/${name.toLowerCase()}');

  Future<void> configureAndStart({
    required String host,
    String hostName = '',
    String targetOs = '',
    required int lanPort,
    required int usbPort,
    required String token,
    required ConnectionMode mode,
  }) async {
    final pending = stop();
    final epoch = _epoch;
    await pending;
    if (epoch != _epoch || _disposed) return;
    if (Platform.isIOS || Platform.isAndroid) {
      _prefs = await SharedPreferences.getInstance();
      if (epoch != _epoch || _disposed) return;
    }
    _host = host.trim();
    _hostName = hostName.trim();
    _targetOs = targetOs;
    _token = token.trim();
    _requireV2 = _prefs?.getBool(_pinKey) ?? false;
    _lanPort = lanPort;
    _usbPort = usbPort;
    _mode = mode;
    // Optional launch-time address hint for migration. Never replace a saved
    // address before the peer proves possession of the pairing secret.
    final hint = InternetAddress.tryParse(
      Platform.environment['LAZYDECK_LAN_IP'] ?? '',
    );
    if (hint != null &&
        hint.type == InternetAddressType.IPv4 &&
        !hint.isLoopback &&
        !hint.isMulticast &&
        hint.address != _addresses.firstOrNull) {
      _discovered.add((hint.address, lanPort));
    }
    if (_token.isEmpty) {
      onStatusChanged(ConnectionStatus.disconnected, '', '请先扫码配对');
      return;
    }
    if (_lan && (Platform.isAndroid || Platform.isIOS)) {
      unawaited(_watchNetwork(epoch));
    }
    onStatusChanged(ConnectionStatus.listening, '', '正在查找电脑…');
    _discover();
  }

  void _discover() {
    if (_disposed || _token.isEmpty) return;
    if (_usb && _wanted('USB')) {
      if (Platform.isAndroid) {
        _dial('USB');
      } else {
        _listenUsb();
      }
    }
    if (_lan) {
      if (!_retry.containsKey('NSD')) _browse();
      if (_wanted('LAN')) _dial('LAN');
      if (_addresses.length > 1 && _wanted('WAN')) _dial('WAN');
    }
    if ((_auto || _mode == ConnectionMode.lanOnly) &&
        Platform.isIOS &&
        _wanted('AWDL')) {
      _startNative('AWDL');
    }
    if ((_mode == ConnectionMode.autoBle || _mode == ConnectionMode.bleOnly) &&
        _wanted('BLE')) {
      _startNative('BLE');
    }
  }

  Future<void> reconnectNow() async {
    if (_disposed || _token.isEmpty) return;
    final l = _active;
    if (l != null) {
      // Fast 450ms wake-up liveness check: if iOS backgrounding froze the socket,
      // Give the resumed session a fresh probe deadline.
      _resumeProbe?.cancel();
      final sent = _clock.elapsedMilliseconds;
      for (final standby in _links.values) {
        if (standby != l && standby.ready) {
          standby.pending = null;
          standby.lastPong = null;
          _ping(standby);
        }
      }
      l.pending = sent;
      _write(l, encodePing(sent));
      _resumeProbe = Timer(const Duration(milliseconds: 450), () {
        if (_active == l && l.pending == sent) {
          _lost(l, '唤醒重连中…', true);
        }
      });
      // Also opportunistically check if a higher-priority channel (e.g. USB) appeared
      _discover();
      return;
    }
    await configureAndStart(
      host: _host,
      hostName: _hostName,
      targetOs: _targetOs,
      lanPort: _lanPort,
      usbPort: _usbPort,
      token: _token,
      mode: _mode,
    );
  }

  Future<void> stop() {
    _epoch++;
    _token = '';
    _held.clear();
    _resumeProbe?.cancel();
    for (final timer in _retry.values) {
      timer.cancel();
    }
    _retry.clear();
    _discovered.clear();
    _cursor = 0;
    _networkTimer?.cancel();
    _network = null;
    final discovery = _discovery;
    _discovery = null;
    _dialing.clear();
    // Socket.destroy can synchronously deliver onDone.
    final closing = _links.values.toList();
    _links.clear();
    _active = null;
    for (final l in closing) {
      l.close();
    }
    final server = _usbServer;
    _usbServer = null;
    final native = _native.keys.toList();
    return _shutdown = Future.wait<void>([
      if (discovery != null) discovery.cancel().catchError((_) {}),
      _shutdown.catchError((_) {}),
      if (server != null) server.close().then((_) {}).catchError((_) {}),
      for (final name in native) _stopNative(name),
    ]).then((_) {});
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
  }

  void _later(String name, [int ms = 1400]) {
    _retry.remove(name)?.cancel();
    _retry[name] = Timer(Duration(milliseconds: ms), () {
      _retry.remove(name);
      _discover();
    });
  }

  Future<void> _listenUsb() async {
    if (_usbServer != null ||
        _retry.containsKey('USB') ||
        !_dialing.add('USB')) {
      return;
    }
    final epoch = _epoch;
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _usbPort,
      );
      if (epoch != _epoch) {
        await server.close();
        return;
      }
      _usbServer = server;
      server.listen(
        (socket) {
          if (epoch != _epoch || _links.containsKey('USB')) {
            socket.destroy();
            return;
          }
          _attach('USB', socket);
        },
        onError: (_) {
          if (epoch == _epoch) {
            server.close().then<void>((_) {}, onError: (_) {});
            _usbServer = null;
            _later('USB');
          }
        },
        onDone: () {
          if (epoch == _epoch && identical(_usbServer, server)) {
            server.close().then<void>((_) {}, onError: (_) {});
            _usbServer = null;
            _later('USB');
          }
        },
      );
      if (!isConnected && _mode == ConnectionMode.usbOnly) {
        onStatusChanged(ConnectionStatus.listening, 'USB', '等待插线连接');
      }
    } catch (_) {
      if (epoch == _epoch) {
        _later('USB');
        if (!isConnected) {
          onStatusChanged(
            ConnectionStatus.disconnected,
            'USB',
            'USB 端口不可用，正在重试',
          );
        }
      }
    } finally {
      if (epoch == _epoch) _dialing.remove('USB');
    }
  }

  Future<void> _dial(String name) async {
    if (_retry.containsKey(name) ||
        _links.containsKey(name) ||
        !_dialing.add(name)) {
      return;
    }
    final epoch = _epoch;
    final usb = name == 'USB';
    final addresses = _addresses;
    final choices = [
      ..._discovered.where((e) => e != (addresses.firstOrNull, _lanPort)),
      if (addresses.isNotEmpty) (addresses.first, _lanPort),
    ];
    final destination = usb
        ? ('127.0.0.1', _usbPort)
        : name == 'WAN'
        ? (addresses[1], _lanPort)
        : choices[_cursor++ % choices.length];
    if (!isConnected && (!usb || !_auto)) {
      onStatusChanged(ConnectionStatus.connecting, name, '正在连接 $name');
    }
    try {
      final socket = await Socket.connect(
        destination.$1,
        destination.$2,
        timeout: const Duration(milliseconds: 1800),
      );
      if (epoch != _epoch || !_wanted(name)) {
        socket.destroy();
        return;
      }
      _attach(name, socket);
      if (!usb) {
        final link = _links[name];
        link?.route = _overlay(destination.$1)
            ? 'VPN'
            : name == 'WAN'
            ? '备用 IP'
            : 'LAN';
        if (name == 'LAN') link?.endpoint = destination;
      }
    } catch (_) {
      if (epoch == _epoch && _wanted(name)) {
        if (!isConnected && (!usb || !_auto)) {
          onStatusChanged(
            ConnectionStatus.listening,
            name,
            usb ? '等待 adb reverse' : '局域网未连通，正在重试',
          );
        }
        _later(name, name == "LAN" && choices.length > 1 ? 150 : 1400);
      }
    } finally {
      if (epoch == _epoch) _dialing.remove(name);
    }
  }

  Future<void> _stopNative(String name) async {
    final sub = _native.remove(name);
    try {
      await _method(name).invokeMethod<bool>('stop');
    } catch (_) {}
    try {
      await sub?.cancel();
    } on PlatformException {
      /* Already detached. */
    }
  }

  Future<void> _startNative(String name) async {
    if (_native.containsKey(name) ||
        _retry.containsKey(name) ||
        _dialing.contains(name)) {
      return;
    }
    final epoch = _epoch;
    void error(String message) {
      if (epoch != _epoch) return;
      if (!isConnected) {
        onStatusChanged(ConnectionStatus.listening, name, message);
      }
      final l = _links[name];
      if (l != null) {
        _lost(l);
      } else if (_native.containsKey(name)) {
        _stopNative(name);
        if (_wanted(name)) _later(name, 3000);
      }
    }

    _native[name] =
        EventChannel(
          'com.kral.lazydeck/${name.toLowerCase()}_events',
        ).receiveBroadcastStream().listen((event) {
          if (epoch != _epoch || event is! Map) return;
          final l = _links[name];
          switch (event['type']) {
            case 'connected':
              if (l == null && _wanted(name)) {
                _attach(name, null);
                if (name == 'AWDL') {
                  _links[name]?.route = event['route'] == 'AWDL'
                      ? 'AWDL'
                      : 'Bonjour';
                }
              }
            case 'disconnected':
              if (l != null) _lost(l);
            case 'data':
              if (l != null && event['bytes'] is Uint8List) {
                _receive(l, event['bytes']);
              }
            case 'error':
              error(event['message']?.toString() ?? '$name 不可用');
          }
        }, onError: (_) => error('$name 不可用'));
    try {
      final arg = name == 'AWDL' && _hostName.isNotEmpty ? _hostName : null;
      if (await _method(name).invokeMethod<bool>('start', arg) == false) {
        error('$name 未启动，请检查权限');
      }
    } catch (_) {
      error('$name 不可用');
    }
  }

  void _attach(String name, Socket? socket) {
    final l = _links[name] = _Link(name, socket);
    if (!isConnected) {
      onStatusChanged(ConnectionStatus.authenticating, name, '正在验证 $name');
    }
    l.timeout = Timer(const Duration(seconds: 5), () => _lost(l));
    try {
      socket?.setOption(SocketOption.tcpNoDelay, true);
    } on SocketException {
      _lost(l);
      return;
    }
    socket?.listen(
      (data) => _receive(l, data),
      onError: (_) => _lost(l),
      onDone: () => _lost(l),
      cancelOnError: true,
    );
  }

  void _receive(_Link l, Uint8List data) {
    if (!_current(l)) return;
    try {
      l.decoder.add(data, (wire) {
        l.receiving = l.receiving
            .then((_) async {
              if (!_current(l)) return;
              final frame = l.inbound == null
                  ? wire
                  : await l.inbound!.open(wire);
              if (!_current(l)) return;
              if (!l.ready) {
                final json = frame.decodeJson();
                if (frame.msgType == MsgType.authChallenge &&
                    l.inbound == null &&
                    !l.legacy) {
                  final nonce = json['nonce'] as String;
                  // Bonjour can return a different paired computer. Never try
                  // this pairing's credentials on an unrelated standby peer.
                  final knownOs = _active?.os ?? _targetOs;
                  final peerOs = json['os'];
                  if (l.name == 'AWDL' &&
                      knownOs.isNotEmpty &&
                      peerOs is String &&
                      peerOs != knownOs &&
                      (_active != null ||
                          _hostName.isNotEmpty && _hostName != 'MacBook')) {
                    _lost(l, '正在查找已配对电脑');
                    return;
                  }
                  if (json['proto'] == 1) {
                    final knownAddress =
                        l.name == 'LAN' &&
                        l.endpoint == (_addresses.firstOrNull, _lanPort);
                    if (_requireV2 ||
                        !(knownAddress || l.name == 'USB' || l.name == 'BLE') ||
                        !RegExp(r'^[a-f0-9]{64}$').hasMatch(nonce)) {
                      _lost(l, '旧版服务，请使用已保存的地址或更新电脑端');
                      return;
                    }
                    l.legacy = true;
                    l.host = json['host'] as String? ?? '';
                    l.os = json['os'] as String? ?? 'macos';
                    _write(
                      l,
                      encodeJsonFrame(MsgType.authResponse, {
                        'hmac': computeHmacHex(_token, nonce),
                        'client': Platform.isIOS ? 'iPhone' : 'Android',
                      }),
                    );
                    return;
                  }
                  if (json['proto'] != 2 ||
                      !RegExp(r'^[a-f0-9]{64}$').hasMatch(nonce)) {
                    _lost(l, '请同步更新电脑端和手机端');
                    return;
                  }
                  final random = clientNonce();
                  final context = '$nonce:$random';
                  l.inbound = Records(_token, 'server', context);

                  _write(
                    l,
                    encodeJsonFrame(MsgType.authResponse, {
                      'client_nonce': random,
                      'hmac': computeHmacHex(_token, 'LD2:auth:$context'),
                      'client': Platform.isIOS ? 'iPhone' : 'Android',
                    }),
                  );
                  l.outbound = Records(_token, "client", context);
                } else if (frame.msgType == MsgType.authResult &&
                    (l.inbound != null || l.legacy && !_requireV2) &&
                    json['ok'] == true) {
                  if (!l.legacy) {
                    l.host = json['host'] as String? ?? '';
                    l.os = json['os'] as String? ?? 'macos';
                    if (!_requireV2) {
                      _requireV2 = true;
                      unawaited(_prefs?.setBool(_pinKey, true));
                    }
                  }
                  l.ready = true;
                  final endpoint = l.endpoint;
                  if (!l.legacy &&
                      endpoint != null &&
                      _discovered.contains(endpoint) &&
                      (_addresses.first != endpoint.$1 ||
                          _lanPort != endpoint.$2)) {
                    final backup = _addresses.reversed
                        .where((e) => e != endpoint.$1)
                        .take(1);
                    _host = [endpoint.$1, ...backup].join(',');
                    _lanPort = endpoint.$2;
                    onResolved?.call(_host, _lanPort);
                  }
                  l.timeout?.cancel();
                  if (_active == null ||
                      (_held.isEmpty &&
                          (l.name == 'USB' ||
                              _active!.name == 'BLE' && l.name != 'BLE'))) {
                    _promote(l);
                  }
                  if (!l.legacy) {
                    if (_active?.legacy == true) _promote(l);
                    for (final old
                        in _links.values
                            .where((peer) => peer.legacy)
                            .toList()) {
                      _lost(old);
                    }
                  }
                  l.timer = Timer.periodic(
                    Duration(milliseconds: l.name == 'BLE' ? 1000 : 300),
                    (_) => _ping(l),
                  );
                  _ping(l);
                } else {
                  _lost(l, '该连接未通过验证，正在查找已配对电脑');
                }
                return;
              }
              if (l == _active) {
                _resumeProbe?.cancel();
              }
              switch (frame.msgType) {
                case MsgType.configSync:
                  l.config = ConfigSyncModel.fromJson(frame.decodeJson());
                  if (l == _active) onConfigSync(l.config!);
                case MsgType.ping:
                  _write(l, encodePong(frame.decodeUint64Le()));
                case MsgType.pong:
                  final sent = frame.decodeUint64Le();
                  if (sent == l.pending) {
                    l.pending = null;
                    final sample = (_clock.elapsedMilliseconds - sent).clamp(
                      0,
                      9999,
                    );
                    final previous = l.previous;
                    if (previous != null) {
                      l.jitter =
                          l.jitter * 0.75 + (sample - previous).abs() * 0.25;
                    }
                    l.previous = sample;
                    l.score = l.score == null
                        ? sample.toDouble()
                        : l.score! * 0.75 + sample * 0.25;
                    l.lastPong = _clock.elapsedMilliseconds;
                    if (l == _active) {
                      onRttUpdated(sample);
                    } else {
                      _compare(l);
                    }
                  }
                case MsgType.actionResult:
                  final json = frame.decodeJson();
                  onActionResult(
                    json['ok'] == true,
                    json['message'] as String? ?? '',
                  );
              }
            })
            .catchError((Object _) {
              _lost(l, '认证或数据校验失败，请检查配对');
            });
      });
    } catch (_) {
      _lost(l, '连接数据异常，正在重试');
    }
  }

  void _compare(_Link l) {
    final current = _active;
    if (current == null) {
      _promote(l);
      return;
    }
    if (_held.isNotEmpty || current.name == 'USB' || l.name == 'BLE') {
      l.wins = 0;
      return;
    }
    if (l.name == 'USB' || current.name == 'BLE') {
      _promote(l);
      return;
    }
    if (current.score != null && l.rank + 5 < current.rank * 0.8) {
      if (++l.wins >= 3 && _clock.elapsedMilliseconds - _lastSwitch >= 2500) {
        _promote(l);
      }
    } else {
      l.wins = 0;
    }
  }

  void _promote(_Link l) {
    _lastSwitch = _clock.elapsedMilliseconds;
    _active = l;
    for (final peer in _links.values) {
      peer.wins = 0;
    }
    if (l.host!.isNotEmpty) onHostIdentified?.call(l.host!, l.os);
    onStatusChanged(
      ConnectionStatus.connected,
      l.route,
      l.legacy ? '旧版连接 · 未加密' : '已加密连接',
    );
    if (l.config != null) onConfigSync(l.config!);
  }

  void _ping(_Link l) {
    if (!_current(l)) return;
    final now = _clock.elapsedMilliseconds;
    if (l.pending != null) {
      if (now - l.pending! >= (l.name == 'BLE' ? 4000 : 900)) {
        _lost(l, '心跳超时，正在重连', true);
      }
      return;
    }
    l.pending = now;
    _write(l, encodePing(now));
  }

  Future<void> _pauseNative(String name) async {
    final epoch = _epoch;
    if (!_dialing.add(name)) return;
    await _stopNative(name);
    if (epoch == _epoch) {
      _dialing.remove(name);
      if (_wanted(name)) _later(name, 600);
    }
  }

  void _discard(_Link l) {
    _links.remove(l.name);
    l.close();
    if (l.socket == null) _pauseNative(l.name);
  }

  void _lost(_Link l, [String? reason, bool fastRetry = false]) {
    if (!_current(l)) return;
    if (l == _active) {
      _held.clear();
      _resumeProbe?.cancel();
      _active = null;
    }
    _discard(l);
    if (!isConnected) {
      final candidates =
          _links.values
              .where(
                (p) =>
                    p.ready &&
                    p.lastPong != null &&
                    _clock.elapsedMilliseconds - p.lastPong! <
                        (p.name == 'BLE' ? 2500 : 900),
              )
              .toList()
            ..sort((a, b) => a.rank.compareTo(b.rank));
      if (candidates.isNotEmpty) _promote(candidates.first);
    }
    if (!isConnected) {
      onStatusChanged(
        ConnectionStatus.listening,
        l.name,
        reason ?? '连接已断开，正在重连',
      );
    }
    if (l.name == 'LAN' ||
        l.name == 'WAN' ||
        (l.name == 'USB' && Platform.isAndroid)) {
      final delayMs = fastRetry
          ? 80
          : (reason == null || l.endpoint != null && _discovered.isNotEmpty
                ? 300
                : 3000);
      _later(l.name, delayMs);
    }
    _discover();
  }

  Future<void> _write(_Link l, Uint8List plain) {
    final cipher = l.outbound;
    return l.sending = l.sending.then((_) async {
      if (!_current(l)) return;
      try {
        final bytes = cipher == null ? plain : await cipher.seal(plain);
        if (!_current(l)) return;
        if (l.socket != null) {
          l.socket!.add(bytes);
        } else if (await _method(l.name).invokeMethod<bool>('send', bytes) ==
            false) {
          _lost(l);
        }
      } catch (_) {
        _lost(l);
      }
    });
  }

  void _sendRaw(Uint8List bytes) {
    final l = _active;
    if (l != null) _write(l, bytes);
  }

  void sendMouseMove(int dx, int dy) {
    if (!_authenticated || (dx == 0 && dy == 0)) return;
    _sendRaw(encodeMouseMove(dx, dy));
  }

  void sendMouseScroll(int dx, int dy) {
    if (!_authenticated || (dx == 0 && dy == 0)) return;
    _sendRaw(encodeMouseScroll(dx, dy));
  }

  void sendMouseButton(int button, int action) {
    if (!_authenticated) return;
    if (action == MouseButtonAction.down) _held.add(button);
    if (action == MouseButtonAction.up) _held.remove(button);
    _sendRaw(encodeMouseButton(button, action));
  }

  void triggerAction(String actionId) {
    if (!_authenticated) return;
    if (actionId == '__voice_hold_down') _held.add(-1);
    if (actionId == '__voice_hold_up') _held.remove(-1);
    _reqSeq += 1;
    _sendRaw(
      encodeJsonFrame(MsgType.actionTrigger, {
        'id': actionId,
        'req_id': _reqSeq,
      }),
    );
  }

  void sendText(String text) {
    if (!_authenticated || text.isEmpty) return;
    _sendRaw(encodeJsonFrame(MsgType.keyText, {'text': text}));
  }
}

class _Link {
  final String name;
  final Socket? socket;
  final decoder = FrameStreamDecoder();
  Timer? timer;
  (String, int)? endpoint;
  bool legacy = false;
  bool ready = false;
  late String route = name;
  int wins = 0;
  int? previous;
  double jitter = 0;
  double? score;
  double get rank => name == 'USB'
      ? -1
      : name == 'BLE'
      ? 10001
      : (score ?? 10000) + jitter;
  int? lastPong;
  Records? inbound, outbound;
  Future<void> receiving = Future.value(), sending = Future.value();
  ConfigSyncModel? config;
  Timer? timeout;
  String? host;
  String os = '';
  int? pending;
  _Link(this.name, this.socket);
  void close() {
    timer?.cancel();
    timeout?.cancel();
    socket?.destroy();
  }
}
