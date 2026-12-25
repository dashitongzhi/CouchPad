import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../protocol/models.dart';
import '../transport/lazydeck_client.dart';
import '../utils/bento_grid.dart';
import 'theme.dart';

enum VoiceInputSource { macMic, phoneMic }

enum VoiceTriggerMode { tapToggle, holdToggle, holdKey }

class LazyDeckController extends ChangeNotifier {
  static const MethodChannel _speechMethod = MethodChannel(
    'com.kral.lazydeck/speech',
  );
  static const EventChannel _speechEvents = EventChannel(
    'com.kral.lazydeck/speech_events',
  );

  static const _kHost = 'cp_host';
  static const _kLanPort = 'cp_lan_port';
  static const _kUsbPort = 'cp_usb_port';
  static const _kToken = 'cp_token';
  static const _kHostName = 'cp_host_name';
  static const _kTargetOs = 'cp_target_os';
  static const _kMode = 'cp_mode';
  static const _kSensitivity = 'cp_sensitivity';
  static const _kNaturalScroll = 'cp_natural_scroll';
  static const _kDeckSplitRatio = 'cp_deck_split_ratio';
  static const _kFinish = 'cp_finish_v1';
  static const _kVoiceSource = 'cp_voice_source_v1';
  static const _kVoiceTriggerMode = 'cp_voice_trigger_mode_v1';
  static const _kMacAudioInput = 'cp_mac_audio_input_v1';
  static const _kDeckTiles = 'cp_deck_tiles_v4';
  static const _kDeckPreset = 'cp_deck_preset_v1';
  static const _kDeckTab = 'cp_selected_tab_v1';
  static const _kSavedDevices = 'cp_saved_devices_v1';
  static const _kImeHeight = 'cp_ime_height_v1';

  late final LazyDeckClient _client;

  String host = '';
  int lanPort = 19420;
  int usbPort = 19421;
  String token = '';
  String hostName = 'MacBook';
  String targetOs = 'macos'; // macos (active) | windows (reserved)
  ConnectionMode mode = ConnectionMode.auto;

  double sensitivity = 1.4;
  bool naturalScroll = true;
  bool _hasCustomSensitivity = false;
  bool _hasCustomNaturalScroll = false;
  int _lastConfigVersion = 0;
  double deckSplitRatio =
      0.54; // 0.30..0.72 draggable split between keyboard & trackpad
  double measuredImeHeight = 346.0;
  LazyDeckFinish finish = LazyDeckFinish.spaceBlack;
  VoiceInputSource voiceSource = VoiceInputSource.macMic;
  VoiceTriggerMode voiceTriggerMode = VoiceTriggerMode.tapToggle;
  DateTime? _voiceHoldStartedAt;
  String selectedMacAudioInput =
      'system'; // 'system' or exact desktop audio device label/id
  List<String> macAudioInputs = const [];
  List<AudioInputDeviceModel> audioInputDevices = const [];
  bool isPhoneVoiceRecording = false;
  bool isMacVoiceActive = false;
  bool get isVoiceActive => isPhoneVoiceRecording || isMacVoiceActive;
  String phoneVoicePreview = '';
  StreamSubscription<dynamic>? _speechSub;

  ConnectionStatus status = ConnectionStatus.disconnected;
  final _updateNotified = <String>{};
  String activeChannel = '';
  String get activeChannelLabel => statusDetail.contains('未加密')
      ? '旧版·未加密'
      : switch (activeChannel) {
          'USB' => 'USB',
          'AWDL' => 'AWDL 直连',
          'Bonjour' => 'Bonjour',
          'VPN' => '组网 IP',
          'LAN' => '局域网',
          'BLE' => '蓝牙',
          _ => activeChannel,
        };
  String statusDetail = '未配对';
  final ValueNotifier<int?> rttNotifier = ValueNotifier<int?>(null);
  int? get rttMs => rttNotifier.value;
  set rttMs(int? value) => rttNotifier.value = value;

  List<ActionGroupModel> groups = const [];
  List<DeckTile> deckTiles = const [];
  DeckPreset activePreset = DeckPreset.daily;
  int selectedDeckTab = 0;
  List<PairingInfo> savedDevices = const [];

  String? lastToastMessage;
  bool lastToastIsError = false;
  int toastSeq = 0;

  LazyDeckController() {
    _client = LazyDeckClient(
      onStatusChanged: (s, ch, detail) {
        if (activeChannel != ch) rttMs = null;
        status = s;
        activeChannel = ch;
        statusDetail = detail ?? '';
        if (s == ConnectionStatus.connected &&
            statusDetail.contains('未加密') &&
            _updateNotified.add(token)) {
          _emitToast('已连接 $hostName，建议更新电脑端以启用加密');
        }
        if (s != ConnectionStatus.connected) {
          rttMs = null;
          isMacVoiceActive = false;
        }
        notifyListeners();
      },
      onConfigSync: (cfg) {
        groups = cfg.groups;
        macAudioInputs = cfg.audioInputs;
        audioInputDevices = cfg.audioInputDevices;
        final isLiveUpdate =
            _lastConfigVersion > 0 && cfg.version > _lastConfigVersion;
        _lastConfigVersion = cfg.version;
        if (isLiveUpdate || !_hasCustomSensitivity) {
          sensitivity = cfg.defaultSensitivity.clamp(0.5, 3.0);
          if (isLiveUpdate) {
            _hasCustomSensitivity = false;
            SharedPreferences.getInstance().then(
              (p) => p.remove(_kSensitivity),
            );
          }
        }
        if (isLiveUpdate || !_hasCustomNaturalScroll) {
          naturalScroll = cfg.naturalScroll;
          if (isLiveUpdate) {
            _hasCustomNaturalScroll = false;
            SharedPreferences.getInstance().then(
              (p) => p.remove(_kNaturalScroll),
            );
          }
        }
        deckTiles = BentoGridEngine.reconcile(
          deckTiles,
          allActions.map((a) => a.id).toList(growable: false),
          preset: activePreset,
        );
        notifyListeners();
      },
      onRttUpdated: (rtt) {
        if (rttNotifier.value != rtt) {
          rttNotifier.value = rtt;
        }
      },
      onActionResult: (ok, msg) {
        if (msg.isNotEmpty) {
          _emitToast(msg, isError: !ok);
        }
      },
      onResolved: (addresses, port) async {
        final paired = token;
        host = addresses;
        lanPort = port;
        notifyListeners();
        final prefs = await SharedPreferences.getInstance();
        if (paired != token || host != addresses) return;
        await Future.wait([
          prefs.setString(_kHost, host),
          prefs.setInt(_kLanPort, lanPort),
        ]);
        if (paired == token) await _upsertCurrentDevice();
      },
      onHostIdentified: (detectedHost, detectedOs) {
        // Only fill hostName automatically if the user has not set a custom name
        if (hostName.trim().isEmpty || hostName == 'MacBook') {
          hostName = detectedHost.replaceAll('.local', '');
        }
        if (detectedOs.isNotEmpty) {
          targetOs = detectedOs;
        }
        _upsertCurrentDevice();
        notifyListeners();
      },
    );
  }

  bool get isConnected => status == ConnectionStatus.connected;
  bool get isMac => targetOs.toLowerCase().contains('mac');

  List<ActionItemModel> get allActions =>
      groups.expand((g) => g.items).toList(growable: false);

  Map<String, ActionItemModel> get actionById => {
    for (final a in allActions) a.id: a,
  };

  Future<void> updateDeckTiles(List<DeckTile> nextTiles) async {
    deckTiles = List<DeckTile>.unmodifiable(nextTiles);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kDeckTiles,
      jsonEncode(deckTiles.map((e) => e.toJson()).toList()),
    );
  }

  Future<bool> addTileToDeck(String actionId) async {
    if (deckTiles.any((t) => t.actionId == actionId)) return false;
    final slot = BentoGridEngine.findFirstFreeSlot(deckTiles, w: 1, h: 1);
    if (slot == null) {
      _emitToast('4×3 格子已满（最多 12 格），请先缩小或移除其他键帽', isError: true);
      return false;
    }
    final next = [
      ...deckTiles,
      DeckTile(actionId: actionId, x: slot.$1, y: slot.$2, w: 1, h: 1),
    ];
    await updateDeckTiles(next);
    return true;
  }

  Future<void> removeTileFromDeck(String actionId) async {
    final next = deckTiles
        .where((t) => t.actionId != actionId)
        .toList(growable: false);
    await updateDeckTiles(next);
  }

  Future<void> applyPreset(DeckPreset preset) async {
    activePreset = preset;
    final next = BentoGridEngine.buildPresetLayout(
      preset,
      allActions.map((a) => a.id).toList(growable: false),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDeckPreset, preset.name);
    await updateDeckTiles(next);
    _emitToast('已切换「${preset.label}」标准模板');
  }

  /// Replace a single key slot in the standard template (smartly swaps if `newActionId` is already placed).
  Future<void> replaceDeckTileAction(
    String oldActionId,
    String newActionId,
  ) async {
    if (oldActionId == newActionId) return;
    final oldIdx = deckTiles.indexWhere((t) => t.actionId == oldActionId);
    if (oldIdx < 0) return;
    final existingIdx = deckTiles.indexWhere((t) => t.actionId == newActionId);
    final next = List<DeckTile>.from(deckTiles);
    final targetTile = next[oldIdx];
    if (existingIdx >= 0) {
      final otherTile = next[existingIdx];
      next[oldIdx] = DeckTile(
        actionId: newActionId,
        x: targetTile.x,
        y: targetTile.y,
        w: targetTile.w,
        h: targetTile.h,
      );
      next[existingIdx] = DeckTile(
        actionId: oldActionId,
        x: otherTile.x,
        y: otherTile.y,
        w: otherTile.w,
        h: otherTile.h,
      );
    } else {
      next[oldIdx] = DeckTile(
        actionId: newActionId,
        x: targetTile.x,
        y: targetTile.y,
        w: targetTile.w,
        h: targetTile.h,
      );
    }
    await updateDeckTiles(next);
  }

  Future<void> resetDeckToDefault() async {
    await applyPreset(DeckPreset.daily);
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    host = prefs.getString(_kHost) ?? '';
    lanPort = prefs.getInt(_kLanPort) ?? 19420;
    usbPort = prefs.getInt(_kUsbPort) ?? 19421;
    token = prefs.getString(_kToken) ?? '';
    hostName = prefs.getString(_kHostName) ?? 'MacBook';
    targetOs = prefs.getString(_kTargetOs) ?? 'macos';
    final modeIdx = prefs.getInt(_kMode) ?? 0;
    mode = ConnectionMode
        .values[modeIdx.clamp(0, ConnectionMode.values.length - 1)];
    _hasCustomSensitivity = prefs.containsKey(_kSensitivity);
    _hasCustomNaturalScroll = prefs.containsKey(_kNaturalScroll);
    sensitivity = prefs.getDouble(_kSensitivity) ?? 1.4;
    naturalScroll = prefs.getBool(_kNaturalScroll) ?? true;
    deckSplitRatio = (prefs.getDouble(_kDeckSplitRatio) ?? 0.54).clamp(
      0.30,
      0.72,
    );
    measuredImeHeight = (prefs.getDouble(_kImeHeight) ?? 346.0).clamp(
      240.0,
      460.0,
    );
    final finishName = prefs.getString(_kFinish) ?? 'system';
    finish = switch (finishName) {
      'silver' => LazyDeckFinish.silver,
      'spaceBlack' => LazyDeckFinish.spaceBlack,
      _ => LazyDeckFinish.system,
    };
    LazyDeckColors.applyFinish(finish);
    final vs = prefs.getString(_kVoiceSource) ?? 'macMic';
    voiceSource = vs == 'phoneMic'
        ? VoiceInputSource.phoneMic
        : VoiceInputSource.macMic;
    final vtm = prefs.getString(_kVoiceTriggerMode) ?? 'tapToggle';
    voiceTriggerMode = switch (vtm) {
      'holdToggle' => VoiceTriggerMode.holdToggle,
      'holdKey' || 'holdToSpeak' => VoiceTriggerMode.holdKey,
      _ => VoiceTriggerMode.tapToggle,
    };
    selectedMacAudioInput = prefs.getString(_kMacAudioInput) ?? 'system';

    if (Platform.isIOS) {
      _speechSub = _speechEvents.receiveBroadcastStream().listen((dynamic ev) {
        if (ev is! Map) return;
        final type = ev['type'] as String? ?? '';
        if (type == 'partial') {
          phoneVoicePreview = ev['text'] as String? ?? '';
          notifyListeners();
        } else if (type == 'stopped') {
          final wasRecording = isPhoneVoiceRecording;
          final cancelled = ev['cancelled'] == true;
          final finalText = ((ev['text'] as String?) ?? phoneVoicePreview)
              .trim();
          isPhoneVoiceRecording = false;
          phoneVoicePreview = '';
          notifyListeners();
          // Preserve spoken text when iOS finishes an utterance automatically
          if (wasRecording && !cancelled && finalText.isNotEmpty) {
            _client.sendText(finalText);
            _emitToast('已发送：$finalText');
          }
        }
      }, onError: (_) {});
    }

    selectedDeckTab = (prefs.getInt(_kDeckTab) ?? 0).clamp(0, 64);
    final presetName = prefs.getString(_kDeckPreset);
    if (presetName != null) {
      for (final p in DeckPreset.values) {
        if (p.name == presetName) {
          activePreset = p;
          break;
        }
      }
    }

    final rawTiles = prefs.getString(_kDeckTiles);
    if (rawTiles != null && rawTiles.isNotEmpty) {
      try {
        deckTiles = (jsonDecode(rawTiles) as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(DeckTile.fromJson)
            .where((t) => t.actionId.isNotEmpty)
            .toList(growable: false);
      } catch (_) {}
    }

    final rawDevices = prefs.getString(_kSavedDevices);
    if (rawDevices != null && rawDevices.isNotEmpty) {
      try {
        final list = (jsonDecode(rawDevices) as List<dynamic>)
            .whereType<Map<String, dynamic>>()
            .map(PairingInfo.fromJson)
            .where((d) => d.token.isNotEmpty)
            .toList();
        savedDevices = list;
      } catch (_) {}
    }

    notifyListeners();

    await _client.configureAndStart(
      host: host,
      hostName: hostName,
      targetOs: targetOs,
      lanPort: lanPort,
      usbPort: usbPort,
      token: token,
      mode: mode,
    );
  }

  Future<void> _upsertCurrentDevice() async {
    if (token.isEmpty) return;
    final entry = PairingInfo(
      host: host,
      port: lanPort,
      usbPort: usbPort,
      token: token,
      name: hostName.isEmpty ? 'MacBook' : hostName,
      os: targetOs,
    );
    final updated = <PairingInfo>[
      entry,
      ...savedDevices.where((d) => d.token != token),
    ];
    savedDevices = updated;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHostName, hostName);
    await prefs.setString(_kTargetOs, targetOs);
    await prefs.setString(
      _kSavedDevices,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> selectSavedDevice(PairingInfo device) async {
    hostName = device.name.isEmpty ? 'MacBook' : device.name;
    targetOs = device.os;
    await updateConnectionSettings(
      host: device.host,
      lanPort: device.port,
      usbPort: device.usbPort,
      token: device.token,
      mode: mode,
    );
    _emitToast('已切换到 $hostName');
  }

  Future<void> removeSavedDevice(String targetToken) async {
    savedDevices = savedDevices
        .where((d) => d.token != targetToken)
        .toList(growable: false);
    final prefs = await SharedPreferences.getInstance();
    if (token == targetToken) {
      await _client.stop();
      token = '';
      host = '';
      hostName = '';
      status = ConnectionStatus.disconnected;
      statusDetail = '请先扫码配对';
      activeChannel = '';
      rttMs = null;
      groups = const [];
      macAudioInputs = const [];
      audioInputDevices = const [];
      for (final key in [_kHost, _kHostName, _kToken]) {
        await prefs.remove(key);
      }
    }
    await prefs.setString(
      _kSavedDevices,
      jsonEncode(savedDevices.map((e) => e.toJson()).toList()),
    );
    notifyListeners();
  }

  Future<void> setTargetOs(String os) async {
    targetOs = os;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTargetOs, os);
    await _upsertCurrentDevice();
    notifyListeners();
  }

  Future<void> applyPairing(PairingInfo info) async {
    if (info.name.isNotEmpty) {
      hostName = info.name.replaceAll('.local', '');
    }
    if (info.os.isNotEmpty) {
      targetOs = info.os;
    }
    await updateConnectionSettings(
      host: info.host,
      lanPort: info.port,
      usbPort: info.usbPort,
      token: info.token,
      mode: mode,
    );
    _emitToast('已记住 $hostName，后续自动直连');
  }

  Future<void> setConnectionMode(ConnectionMode next) async {
    if (mode == next) return;
    mode = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kMode, mode.index);
    notifyListeners();
    if (token.isNotEmpty) {
      await _client.configureAndStart(
        host: host,
        hostName: hostName,
        targetOs: targetOs,
        lanPort: lanPort,
        usbPort: usbPort,
        token: token,
        mode: mode,
      );
    }
  }

  Future<void> updateConnectionSettings({
    String? customName,
    required String host,
    required int lanPort,
    required int usbPort,
    required String token,
    required ConnectionMode mode,
  }) async {
    if (customName != null && customName.trim().isNotEmpty) {
      hostName = customName.trim();
    }
    if (this.token != token.trim()) {
      groups = const [];
      macAudioInputs = const [];
      audioInputDevices = const [];
      _lastConfigVersion = 0;
      isMacVoiceActive = false;
      status = ConnectionStatus.connecting;
      rttMs = null;
      await _client.stop();
    }
    this.host = host.trim();
    this.lanPort = lanPort;
    this.usbPort = usbPort;
    this.token = token.trim();
    this.mode = mode;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHost, this.host);
    await prefs.setInt(_kLanPort, this.lanPort);
    await prefs.setInt(_kUsbPort, this.usbPort);
    await prefs.setString(_kToken, this.token);
    await prefs.setInt(_kMode, this.mode.index);
    await _upsertCurrentDevice();
    notifyListeners();

    await _client.configureAndStart(
      host: this.host,
      hostName: hostName,
      targetOs: targetOs,
      lanPort: this.lanPort,
      usbPort: this.usbPort,
      token: this.token,
      mode: this.mode,
    );
  }

  Future<void> updateTouchpadSettings({
    double? sensitivity,
    bool? naturalScroll,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (sensitivity != null) {
      _hasCustomSensitivity = true;
      this.sensitivity = sensitivity;
      await prefs.setDouble(_kSensitivity, sensitivity);
    }
    if (naturalScroll != null) {
      _hasCustomNaturalScroll = true;
      this.naturalScroll = naturalScroll;
      await prefs.setBool(_kNaturalScroll, naturalScroll);
    }
    notifyListeners();
  }

  Future<void> setFinish(LazyDeckFinish next) async {
    if (finish == next) return;
    finish = next;
    LazyDeckColors.applyFinish(next);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    final raw = switch (next) {
      LazyDeckFinish.system => 'system',
      LazyDeckFinish.silver => 'silver',
      LazyDeckFinish.spaceBlack => 'spaceBlack',
    };
    await prefs.setString(_kFinish, raw);
  }

  void onPlatformBrightnessChanged() {
    if (finish == LazyDeckFinish.system) {
      LazyDeckColors.applyFinish(LazyDeckFinish.system);
      notifyListeners();
    }
  }

  Future<void> updateMeasuredImeHeight(double height) async {
    final clamped = height.clamp(240.0, 460.0);
    if ((clamped - measuredImeHeight).abs() < 1.0) return;
    measuredImeHeight = clamped;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kImeHeight, clamped);
  }

  Future<void> setSelectedDeckTab(int index) async {
    final next = index.clamp(0, 16);
    if (selectedDeckTab == next) return;
    selectedDeckTab = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kDeckTab, next);
  }

  Future<void> saveDeckSplitRatio(double ratio) async {
    deckSplitRatio = ratio.clamp(0.30, 0.72);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_kDeckSplitRatio, deckSplitRatio);
  }

  void setDeckSplitRatioLive(double ratio) {
    final next = ratio.clamp(0.30, 0.72);
    if ((next - deckSplitRatio).abs() > 0.001) {
      deckSplitRatio = next;
      notifyListeners();
    }
  }

  Future<void> onAppResumed() async {
    await _client.reconnectNow();
  }

  void sendMouseMove(int dx, int dy) => _client.sendMouseMove(dx, dy);
  void sendMouseScroll(int dx, int dy) => _client.sendMouseScroll(dx, dy);
  void sendMouseButton(int button, int action) =>
      _client.sendMouseButton(button, action);
  Future<void> setVoiceSettings({
    VoiceInputSource? source,
    VoiceTriggerMode? triggerMode,
    String? macAudioInput,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (source != null) {
      voiceSource = source;
      isMacVoiceActive = false;
      await prefs.setString(
        _kVoiceSource,
        source == VoiceInputSource.phoneMic ? 'phoneMic' : 'macMic',
      );
    }
    if (triggerMode != null) {
      voiceTriggerMode = triggerMode;
      isMacVoiceActive = false;
      final rawMode = switch (triggerMode) {
        VoiceTriggerMode.tapToggle => 'tapToggle',
        VoiceTriggerMode.holdToggle => 'holdToggle',
        VoiceTriggerMode.holdKey => 'holdKey',
      };
      await prefs.setString(_kVoiceTriggerMode, rawMode);
    }
    if (macAudioInput != null) {
      selectedMacAudioInput = macAudioInput;
      await prefs.setString(_kMacAudioInput, macAudioInput);
      if (isConnected && macAudioInput != 'system') {
        _client.triggerAction('__set_audio_input:$macAudioInput');
      }
    }
    notifyListeners();
  }

  bool _phoneVoiceStarting = false;
  bool _phoneVoicePendingStop = false;

  Future<void> _togglePhoneMicVoice() async {
    if (!Platform.isIOS) {
      _emitToast('手机麦克风原生转写当前支持 iOS', isError: true);
      return;
    }
    if (isPhoneVoiceRecording) {
      isPhoneVoiceRecording = false;
      _phoneVoicePendingStop = false;
      final previewFallback = phoneVoicePreview;
      phoneVoicePreview = '';
      notifyListeners();
      final text = await _speechMethod.invokeMethod<String>('stop') ?? '';
      final trimmed = (text.trim().isNotEmpty ? text : previewFallback).trim();
      if (trimmed.isNotEmpty && trimmed != '正在聆听…再点一次发送') {
        sendText(trimmed);
        _emitToast('已发送：$trimmed');
      }
    } else {
      if (_phoneVoiceStarting) return;
      _phoneVoiceStarting = true;
      _phoneVoicePendingStop = false;
      bool ok = false;
      try {
        ok = await _speechMethod.invokeMethod<bool>('start', 'zh-CN') ?? false;
      } finally {
        _phoneVoiceStarting = false;
      }
      if (!ok) {
        _phoneVoicePendingStop = false;
        _emitToast('请在 iOS 设置中授予麦克风与语音识别权限', isError: true);
        return;
      }
      if (_phoneVoicePendingStop) {
        _phoneVoicePendingStop = false;
        final text = await _speechMethod.invokeMethod<String>('stop') ?? '';
        final trimmed = text.trim();
        if (trimmed.isNotEmpty && trimmed != '正在聆听…再点一次发送') {
          sendText(trimmed);
          _emitToast('已发送：$trimmed');
        }
        return;
      }
      isPhoneVoiceRecording = true;
      phoneVoicePreview = '正在聆听…再点一次发送';
      notifyListeners();
    }
  }

  void beginVoiceHold() {
    _voiceHoldStartedAt = DateTime.now();
    if (voiceSource == VoiceInputSource.phoneMic) {
      _phoneVoicePendingStop = false;
      if (!isPhoneVoiceRecording && !_phoneVoiceStarting) {
        _togglePhoneMicVoice();
      }
      return;
    }
    if (selectedMacAudioInput.isNotEmpty && selectedMacAudioInput != 'system') {
      _client.triggerAction('__set_audio_input:$selectedMacAudioInput');
    }
    if (voiceTriggerMode == VoiceTriggerMode.holdToggle) {
      _client.triggerAction('voice_input');
    } else {
      _client.triggerAction('__voice_hold_down');
    }
    isMacVoiceActive = true;
    notifyListeners();
  }

  void endVoiceHold() {
    final heldMs = _voiceHoldStartedAt == null
        ? 9999
        : DateTime.now().difference(_voiceHoldStartedAt!).inMilliseconds;
    _voiceHoldStartedAt = null;
    if (voiceSource == VoiceInputSource.phoneMic) {
      if (isPhoneVoiceRecording) {
        _togglePhoneMicVoice();
      } else if (_phoneVoiceStarting) {
        _phoneVoicePendingStop = true;
      }
      return;
    }
    if (voiceTriggerMode == VoiceTriggerMode.holdToggle) {
      // Only send the stop tap if user actually held to speak (>=200ms); avoids double-firing on accidental tap
      if (heldMs >= 200) {
        _client.triggerAction('voice_input');
      }
    } else {
      _client.triggerAction('__voice_hold_up');
    }
    if (isMacVoiceActive) {
      isMacVoiceActive = false;
      notifyListeners();
    }
  }

  void triggerAction(String id) {
    if (id == 'voice_input') {
      if (voiceSource == VoiceInputSource.phoneMic) {
        _togglePhoneMicVoice();
        return;
      }
      // Mac mic tap-toggle mode: desktop dictation is controlled by a stateless OS/IME
      // hotkey and can auto-stop on silence, Esc/Return, or host changes, so never keep
      // a guessed local toggle boolean that can invert against the real desktop state.
      if (selectedMacAudioInput.isNotEmpty &&
          selectedMacAudioInput != 'system') {
        _client.triggerAction('__set_audio_input:$selectedMacAudioInput');
      }
      _client.triggerAction(id);
      if (isMacVoiceActive) {
        isMacVoiceActive = false;
        notifyListeners();
      }
      return;
    }
    _client.triggerAction(id);
  }

  Future<void> cancelPhoneMicVoice() async {
    if (!isPhoneVoiceRecording) return;
    isPhoneVoiceRecording = false;
    phoneVoicePreview = '';
    notifyListeners();
    if (Platform.isIOS) {
      try {
        await _speechMethod.invokeMethod<String>('cancel');
      } catch (_) {}
    }
    _emitToast('已取消语音输入');
  }

  Future<void> sendClipboardToMac() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.isEmpty) {
      _emitToast('iPhone 剪贴板为空', isError: true);
      return;
    }
    if (!isConnected) {
      _emitToast('尚未连接 Mac', isError: true);
      return;
    }
    sendText(text);
    final preview = text.length > 18 ? '${text.substring(0, 18)}…' : text;
    _emitToast('已粘贴到 Mac：$preview');
  }

  static const int _maxTextChunkUtf8Bytes = 48000;

  void sendText(String text, {bool submitReturn = false}) {
    if (text.isNotEmpty) {
      if (utf8.encode(text).length <= _maxTextChunkUtf8Bytes) {
        _client.sendText(text);
      } else {
        final buf = StringBuffer();
        var chunkBytes = 0;
        for (final rune in text.runes) {
          final ch = String.fromCharCode(rune);
          final chBytes = utf8.encode(ch).length;
          if (chunkBytes + chBytes > _maxTextChunkUtf8Bytes && buf.isNotEmpty) {
            _client.sendText(buf.toString());
            buf.clear();
            chunkBytes = 0;
          }
          buf.write(ch);
          chunkBytes += chBytes;
        }
        if (buf.isNotEmpty) {
          _client.sendText(buf.toString());
        }
      }
    }
    if (submitReturn) {
      Future<void>.delayed(const Duration(milliseconds: 35), () {
        _client.triggerAction('__key_return');
      });
    }
  }

  void _emitToast(String msg, {bool isError = false}) {
    lastToastMessage = msg;
    lastToastIsError = isError;
    toastSeq += 1;
    notifyListeners();
  }

  @override
  void dispose() {
    _speechSub?.cancel();
    rttNotifier.dispose();
    _client.dispose();
    super.dispose();
  }
}
