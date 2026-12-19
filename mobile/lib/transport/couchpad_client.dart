import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';

import '../protocol/frame.dart';
import '../protocol/models.dart';

enum ConnectionMode { auto, usbOnly, lanOnly }

enum ConnectionStatus { disconnected, listening, connecting, authenticating, connected }

class CouchPadClient {
  final void Function(ConnectionStatus status, String channel, String? detail)
      onStatusChanged;
  final void Function(ConfigSyncModel config) onConfigSync;
  final void Function(int rttMs) onRttUpdated;
  final void Function(bool ok, String message) onActionResult;
  final void Function(String hostName, String osName)? onHostIdentified;

  CouchPadClient({
    required this.onStatusChanged,
    required this.onConfigSync,
    required this.onRttUpdated,
    required this.onActionResult,
    this.onHostIdentified,
  });

  String _host = '';
  int _lanPort = 19420;
  int _usbPort = 19421;
  String _token = '';
  ConnectionMode _mode = ConnectionMode.auto;

  static const MethodChannel _awdlMethod =
      MethodChannel('com.kral.couchpad/awdl');
  static const EventChannel _awdlEvents =
      EventChannel('com.kral.couchpad/awdl_events');

  ServerSocket? _usbServer;
  Socket? _activeSocket;
  bool _awdlConnected = false;
  StreamSubscription<dynamic>? _awdlSub;
  String _activeChannel = '';
  bool _authenticated = false;
  bool _disposed = false;
  bool _running = false;
  int _reqSeq = 0;

  final FrameStreamDecoder _decoder = FrameStreamDecoder();
  Timer? _lanReconnectTimer;
  Timer? _pingTimer;
  StreamSubscription<Uint8List>? _socketSub;

  bool get isConnected =>
      _authenticated && (_activeSocket != null || _awdlConnected);
  String get activeChannel => _activeChannel;

  Future<void> configureAndStart({
    required String host,
    required int lanPort,
    required int usbPort,
    required String token,
    required ConnectionMode mode,
  }) async {
    _host = host.trim();
    _lanPort = lanPort;
    _usbPort = usbPort;
    _token = token.trim();
    _mode = mode;

    await stop();
    if (_disposed) return;
    _running = true;

    if (_token.isEmpty) {
      onStatusChanged(ConnectionStatus.disconnected, '', '请先扫码或填入 Token');
      return;
    }

    if (_mode == ConnectionMode.auto || _mode == ConnectionMode.usbOnly) {
      await _startUsbServer();
    }
    if (_mode == ConnectionMode.auto && Platform.isIOS) {
      await _startAwdl();
    }
    if ((_mode == ConnectionMode.auto || _mode == ConnectionMode.lanOnly) &&
        _host.isNotEmpty) {
      _scheduleLanConnect(Duration.zero);
    } else if (_mode == ConnectionMode.usbOnly) {
      onStatusChanged(ConnectionStatus.listening, 'USB', '等待插线连接');
    } else if (_host.isEmpty) {
      onStatusChanged(
        ConnectionStatus.listening,
        Platform.isIOS ? 'AWDL/USB' : 'USB',
        '等待 USB 插线或 AWDL 无线发现',
      );
    }
  }

  Future<void> reconnectNow() async {
    if (!_running || _disposed || _token.isEmpty) return;
    if (_activeSocket != null && _authenticated) return;
    if ((_mode == ConnectionMode.auto || _mode == ConnectionMode.usbOnly) &&
        _usbServer == null) {
      await _startUsbServer();
    }
    if ((_mode == ConnectionMode.auto || _mode == ConnectionMode.lanOnly) &&
        _host.isNotEmpty) {
      _scheduleLanConnect(Duration.zero);
    }
  }

  Future<void> stop() async {
    _running = false;
    _lanReconnectTimer?.cancel();
    _lanReconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    await _stopAwdl();
    await _closeActiveSocket();
    await _usbServer?.close();
    _usbServer = null;
  }

  Future<void> _startAwdl() async {
    if (!Platform.isIOS) return;
    try {
      await _awdlSub?.cancel();
      _awdlSub = _awdlEvents.receiveBroadcastStream().listen((dynamic event) {
        if (!_running || _disposed || event is! Map) return;
        final type = event['type'] as String? ?? '';
        if (type == 'connected') {
          // Priority: USB > AWDL > LAN
          if (_activeChannel == 'USB' && _activeSocket != null) return;
          _closeActiveSocket();
          _awdlConnected = true;
          _activeChannel = 'AWDL';
          _authenticated = false;
          _decoder.clear();
          onStatusChanged(ConnectionStatus.authenticating, 'AWDL', '点对点鉴权中');
        } else if (type == 'data' && _awdlConnected && _activeChannel == 'AWDL') {
          final bytes = event['bytes'];
          if (bytes is Uint8List) {
            _decoder.add(bytes, _handleFrame);
          }
        } else if (type == 'disconnected' && _activeChannel == 'AWDL') {
          _awdlConnected = false;
          _onSocketClosed('AWDL');
        }
      }, onError: (_) {});
      await _awdlMethod.invokeMethod<bool>('start');
    } catch (_) {}
  }

  Future<void> _stopAwdl() async {
    _awdlConnected = false;
    await _awdlSub?.cancel();
    _awdlSub = null;
    if (Platform.isIOS) {
      try {
        await _awdlMethod.invokeMethod<bool>('stop');
      } catch (_) {}
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
  }

  Future<void> _startUsbServer() async {
    try {
      await _usbServer?.close();
      _usbServer = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        _usbPort,
        shared: true,
      );
      _usbServer!.listen(
        (socket) {
          if (!_running || _disposed) {
            socket.destroy();
            return;
          }
          // USB (<1ms) takes priority over LAN when plugged in
          _attachSocket(socket, 'USB');
        },
        onError: (_) {},
      );
    } catch (e) {
      onStatusChanged(ConnectionStatus.disconnected, 'USB', 'USB 监听失败: $e');
    }
  }

  void _scheduleLanConnect(Duration delay) {
    _lanReconnectTimer?.cancel();
    if (!_running || _disposed || _host.isEmpty) return;
    if (_mode == ConnectionMode.usbOnly) return;

    _lanReconnectTimer = Timer(delay, () async {
      if (!_running || _disposed) return;
      if (_activeSocket != null && _activeChannel == 'USB') {
        // USB is active; skip LAN reconnect
        return;
      }
      if (_activeSocket != null && _authenticated) return;

      onStatusChanged(ConnectionStatus.connecting, 'LAN', '$_host:$_lanPort');
      try {
        final socket = await Socket.connect(
          _host,
          _lanPort,
          timeout: const Duration(seconds: 3),
        );
        if (!_running || _disposed || (_activeSocket != null && _activeChannel == 'USB')) {
          socket.destroy();
          return;
        }
        await _attachSocket(socket, 'LAN');
      } catch (_) {
        if (!_running || _disposed) return;
        if (_activeSocket == null) {
          onStatusChanged(
            _usbServer != null
                ? ConnectionStatus.listening
                : ConnectionStatus.disconnected,
            _usbServer != null ? 'USB' : 'LAN',
            _usbServer != null ? 'LAN 未连通 · 等待 USB 插线' : '正在重试 $_host:$_lanPort',
          );
          _scheduleLanConnect(const Duration(seconds: 2));
        }
      }
    });
  }

  Future<void> _attachSocket(Socket socket, String channel) async {
    await _closeActiveSocket();
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    _activeSocket = socket;
    _activeChannel = channel;
    _authenticated = false;
    _decoder.clear();

    onStatusChanged(ConnectionStatus.authenticating, channel, '鉴权中');

    _socketSub = socket.listen(
      (Uint8List data) {
        _decoder.add(data, _handleFrame);
      },
      onError: (_) => _onSocketClosed(channel),
      onDone: () => _onSocketClosed(channel),
      cancelOnError: true,
    );
  }

  void _handleFrame(RawFrame frame) {
    switch (frame.msgType) {
      case MsgType.authChallenge:
        try {
          final json = frame.decodeJson();
          final nonce = json['nonce'] as String? ?? '';
          final hostName = (json['host'] as String? ?? '').trim();
          final osName = (json['os'] as String? ?? 'macos').trim();
          if (hostName.isNotEmpty) {
            onHostIdentified?.call(hostName, osName);
          }
          final hmacHex = computeHmacHex(_token, nonce);
          _sendRaw(encodeJsonFrame(MsgType.authResponse, {
            'hmac': hmacHex,
            'client': Platform.isIOS ? 'iPhone' : 'Android',
          }));
        } catch (_) {}
        break;

      case MsgType.authResult:
        try {
          final json = frame.decodeJson();
          final ok = json['ok'] as bool? ?? false;
          if (ok) {
            _authenticated = true;
            onStatusChanged(ConnectionStatus.connected, _activeChannel, '已连接');
            _startPingLoop();
          } else {
            final err = json['error'] as String? ?? '鉴权失败';
            onStatusChanged(ConnectionStatus.disconnected, _activeChannel, 'Token 无效 ($err)');
            _closeActiveSocket();
          }
        } catch (_) {}
        break;

      case MsgType.configSync:
        try {
          final model = ConfigSyncModel.fromJson(frame.decodeJson());
          onConfigSync(model);
        } catch (_) {}
        break;

      case MsgType.ping:
        _sendRaw(encodePong(frame.decodeUint64Le()));
        break;

      case MsgType.pong:
        final sentMs = frame.decodeUint64Le();
        final rtt = (DateTime.now().millisecondsSinceEpoch - sentMs).clamp(0, 9999);
        onRttUpdated(rtt);
        break;

      case MsgType.actionResult:
        try {
          final json = frame.decodeJson();
          final ok = json['ok'] as bool? ?? false;
          final msg = json['message'] as String? ?? '';
          onActionResult(ok, msg);
        } catch (_) {}
        break;
    }
  }

  void _startPingLoop() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_authenticated && _activeSocket != null) {
        _sendRaw(encodePing(DateTime.now().millisecondsSinceEpoch));
      }
    });
    // Trigger an immediate initial ping for instant RTT display
    _sendRaw(encodePing(DateTime.now().millisecondsSinceEpoch));
  }

  Future<void> _closeActiveSocket() async {
    _pingTimer?.cancel();
    _pingTimer = null;
    _authenticated = false;
    await _socketSub?.cancel();
    _socketSub = null;
    try {
      _activeSocket?.destroy();
    } catch (_) {}
    _activeSocket = null;
  }

  void _onSocketClosed(String closedChannel) {
    if (_activeChannel != closedChannel) return;
    _pingTimer?.cancel();
    _pingTimer = null;
    _authenticated = false;
    _activeSocket = null;
    _socketSub = null;

    if (!_running || _disposed) return;

    onStatusChanged(
      _usbServer != null ? ConnectionStatus.listening : ConnectionStatus.disconnected,
      _usbServer != null ? 'USB' : closedChannel,
      '连接已断开，重连中…',
    );

    if ((_mode == ConnectionMode.auto || _mode == ConnectionMode.lanOnly) &&
        _host.isNotEmpty) {
      _scheduleLanConnect(const Duration(milliseconds: 1200));
    }
  }

  void _sendRaw(Uint8List bytes) {
    if (_awdlConnected && _activeChannel == 'AWDL') {
      _awdlMethod.invokeMethod<bool>('send', bytes);
      return;
    }
    final sock = _activeSocket;
    if (sock == null) return;
    try {
      sock.add(bytes);
    } catch (_) {}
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
    _sendRaw(encodeJsonFrame(MsgType.actionTrigger, {
      'id': actionId,
      'req_id': _reqSeq,
    }));
  }

  void sendText(String text) {
    if (!_authenticated || text.isEmpty) return;
    _sendRaw(encodeJsonFrame(MsgType.keyText, {'text': text}));
  }
}
