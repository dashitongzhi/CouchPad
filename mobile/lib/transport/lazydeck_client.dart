import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

import '../protocol/frame.dart';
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
  final void Function(String hostName, String osName)? onHostIdentified;

  LazyDeckClient({
    required this.onStatusChanged,
    required this.onConfigSync,
    required this.onRttUpdated,
    required this.onActionResult,
    this.onHostIdentified,
  });

  String _host = '';
  String _hostName = '';
  int _lanPort = 19420;
  int _usbPort = 19421;
  String _token = '';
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
  Timer? _heartbeat;
  Timer? _resumeProbe;
  Future<void> _shutdown = Future.value();
  bool get isConnected => _active != null;
  bool get _authenticated => isConnected;
  String get activeChannel => _active?.name ?? '';
  bool get _auto =>
      _mode == ConnectionMode.auto || _mode == ConnectionMode.autoBle;
  bool get _usb => _auto || _mode == ConnectionMode.usbOnly;
  bool get _lan =>
      (_auto || _mode == ConnectionMode.lanOnly) && _host.isNotEmpty;
  static const _priority = ['BLE', 'LAN', 'AWDL', 'USB'];
  bool _wanted(String name) =>
      _priority.indexOf(name) > _priority.indexOf(activeChannel);
  bool _current(_Link l) => _links[l.name] == l;
  static MethodChannel _method(String name) =>
      MethodChannel('com.kral.lazydeck/${name.toLowerCase()}');

  Future<void> configureAndStart({
    required String host,
    String hostName = '',
    required int lanPort,
    required int usbPort,
    required String token,
    required ConnectionMode mode,
  }) async {
    final pending = stop();
    final epoch = _epoch;
    await pending;
    if (epoch != _epoch || _disposed) return;
    _host = host.trim();
    _hostName = hostName.trim();
    _token = token.trim();
    _lanPort = lanPort;
    _usbPort = usbPort;
    _mode = mode;
    if (_token.isEmpty) {
      onStatusChanged(ConnectionStatus.disconnected, '', '请先扫码配对');
      return;
    }
    onStatusChanged(ConnectionStatus.listening, '', '正在查找 Mac…');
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
    if (_lan && _wanted('LAN')) _dial('LAN');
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
      // Fast 650ms wake-up liveness check: if iOS backgrounding froze the socket,
      // drop it immediately instead of waiting 4-6s for the 2s heartbeat cycle.
      _resumeProbe?.cancel();
      final sent = _clock.elapsedMilliseconds;
      l.pending = sent;
      _write(l, encodePing(sent));
      _resumeProbe = Timer(const Duration(milliseconds: 650), () {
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
      lanPort: _lanPort,
      usbPort: _usbPort,
      token: _token,
      mode: _mode,
    );
  }

  Future<void> stop() {
    _epoch++;
    _token = '';
    _heartbeat?.cancel();
    _resumeProbe?.cancel();
    for (final timer in _retry.values) {
      timer.cancel();
    }
    _retry.clear();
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
    if (!isConnected && (!usb || !_auto)) {
      onStatusChanged(ConnectionStatus.connecting, name, '正在连接 $name');
    }
    try {
      final socket = await Socket.connect(
        usb ? '127.0.0.1' : _host,
        usb ? _usbPort : _lanPort,
        timeout: const Duration(milliseconds: 1800),
      );
      if (epoch != _epoch || !_wanted(name)) {
        socket.destroy();
        return;
      }
      _attach(name, socket);
    } catch (_) {
      if (epoch == _epoch && _wanted(name)) {
        if (!isConnected && (!usb || !_auto)) {
          onStatusChanged(
            ConnectionStatus.listening,
            name,
            usb ? '等待 adb reverse' : '局域网未连通，正在重试',
          );
        }
        _later(name);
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
              if (l == null && _wanted(name)) _attach(name, null);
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
      l.decoder.add(data, (frame) {
        if (!_current(l)) return;
        if (l != _active) {
          final json = frame.decodeJson();
          if (frame.msgType == MsgType.authChallenge && l.host == null) {
            final nonce = json['nonce'] as String;
            if (nonce.isEmpty) throw const FormatException();
            l.host = json['host'] as String? ?? '';
            l.os = json['os'] as String? ?? 'macos';
            _write(
              l,
              encodeJsonFrame(MsgType.authResponse, {
                'hmac': computeHmacHex(_token, nonce),
                'client': Platform.isIOS ? 'iPhone' : 'Android',
              }),
            );
          } else if (frame.msgType == MsgType.authResult &&
              l.host != null &&
              json['ok'] == true) {
            _promote(l);
          } else {
            _lost(l, '配对失败，请核对电脑或重新扫码');
          }
          return;
        }
        if (l == _active) {
          _resumeProbe?.cancel();
        }
        switch (frame.msgType) {
          case MsgType.configSync:
            onConfigSync(ConfigSyncModel.fromJson(frame.decodeJson()));
          case MsgType.ping:
            _write(l, encodePong(frame.decodeUint64Le()));
          case MsgType.pong:
            final sent = frame.decodeUint64Le();
            if (sent == l.pending) {
              l.pending = null;
              onRttUpdated((_clock.elapsedMilliseconds - sent).clamp(0, 9999));
            }
          case MsgType.actionResult:
            final json = frame.decodeJson();
            onActionResult(
              json['ok'] == true,
              json['message'] as String? ?? '',
            );
        }
      });
    } catch (_) {
      _lost(l, '连接数据异常，正在重试');
    }
  }

  void _promote(_Link l) {
    if (!_wanted(l.name)) {
      _lost(l);
      return;
    }
    l.timeout?.cancel();
    _active = l;
    for (final other in _links.values.toList()) {
      if (other != l && !_wanted(other.name)) _discard(other);
    }
    for (final name in _native.keys.toList()) {
      if (name != l.name && !_wanted(name)) _pauseNative(name);
    }
    if (l.host!.isNotEmpty) onHostIdentified?.call(l.host!, l.os);
    onStatusChanged(ConnectionStatus.connected, l.name, '已连接');
    _heartbeat?.cancel();
    _heartbeat = Timer.periodic(const Duration(seconds: 2), (_) => _ping(l));
    _ping(l);
  }

  void _ping(_Link l) {
    if (l != _active) return;
    final now = _clock.elapsedMilliseconds;
    if (l.pending != null) {
      if (now - l.pending! >= 4000) _lost(l);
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
      _heartbeat?.cancel();
      _resumeProbe?.cancel();
      _active = null;
    }
    _discard(l);
    if (!isConnected) {
      onStatusChanged(
        ConnectionStatus.listening,
        l.name,
        reason ?? '连接已断开，正在重连',
      );
    }
    if (l.name == 'LAN' || (l.name == 'USB' && Platform.isAndroid)) {
      final delayMs = fastRetry ? 80 : (reason == null ? 300 : 3000);
      _later(l.name, delayMs);
    }
    _discover();
  }

  Future<void> _write(_Link l, Uint8List bytes) async {
    try {
      if (l.socket != null) {
        l.socket!.add(bytes);
      } else if (await _method(l.name).invokeMethod<bool>('send', bytes) ==
          false) {
        _lost(l);
      }
    } catch (_) {
      _lost(l);
    }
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
    _sendRaw(encodeMouseButton(button, action));
  }

  void triggerAction(String actionId) {
    if (!_authenticated) return;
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
  Timer? timeout;
  String? host;
  String os = '';
  int? pending;
  _Link(this.name, this.socket);
  void close() {
    timeout?.cancel();
    socket?.destroy();
  }
}
