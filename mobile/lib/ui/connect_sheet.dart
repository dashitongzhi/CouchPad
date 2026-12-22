import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lc;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../app/state.dart';
import '../app/theme.dart';
import '../protocol/models.dart';
import '../transport/lazydeck_client.dart';

class ConnectSheet extends StatefulWidget {
  final LazyDeckController controller;

  const ConnectSheet({super.key, required this.controller});

  @override
  State<ConnectSheet> createState() => _ConnectSheetState();
}

class _ConnectSheetState extends State<ConnectSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _hostCtrl;
  late final TextEditingController _lanPortCtrl;
  late final TextEditingController _usbPortCtrl;
  late final TextEditingController _tokenCtrl;
  late ConnectionMode _mode;
  late double _sensitivity;
  late bool _naturalScroll;
  String? _error;
  double _headerDragOffset = 0;

  @override
  void initState() {
    super.initState();
    final c = widget.controller;
    _nameCtrl = TextEditingController(text: c.hostName);
    _hostCtrl = TextEditingController(text: c.host);
    _lanPortCtrl = TextEditingController(text: c.lanPort.toString());
    _usbPortCtrl = TextEditingController(text: c.usbPort.toString());
    _tokenCtrl = TextEditingController(text: c.token);
    _mode = c.mode;
    _sensitivity = c.sensitivity;
    _naturalScroll = c.naturalScroll;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _hostCtrl.dispose();
    _lanPortCtrl.dispose();
    _usbPortCtrl.dispose();
    _tokenCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanQr() async {
    final result = await Navigator.of(context).push<PairingInfo>(
      MaterialPageRoute(builder: (_) => const _QrScannerPage()),
    );
    if (result != null && mounted) {
      if (result.name.isNotEmpty) {
        _nameCtrl.text = result.name.replaceAll('.local', '');
      }
      _hostCtrl.text = result.host;
      _lanPortCtrl.text = result.port.toString();
      _usbPortCtrl.text = result.usbPort.toString();
      _tokenCtrl.text = result.token;
      await widget.controller.applyPairing(result);
      if (mounted) Navigator.of(context).pop();
    }
  }

  Future<void> _save() async {
    final lanPort = int.tryParse(_lanPortCtrl.text.trim()) ?? 19420;
    final usbPort = int.tryParse(_usbPortCtrl.text.trim()) ?? 19421;
    if ([lanPort, usbPort].any((port) => port < 1 || port > 65535) ||
        int.tryParse(_lanPortCtrl.text.trim()) == null ||
        int.tryParse(_usbPortCtrl.text.trim()) == null ||
        (_mode == ConnectionMode.lanOnly && _hostCtrl.text.trim().isEmpty) ||
        _tokenCtrl.text.trim().isEmpty) {
      setState(() => _error = '请填写配对 Token、有效端口 (1–65535)，仅局域网模式需填写电脑地址');
      return;
    }
    final sensChanged =
        (_sensitivity - widget.controller.sensitivity).abs() > 0.001;
    final scrollChanged = _naturalScroll != widget.controller.naturalScroll;
    if (sensChanged || scrollChanged) {
      await widget.controller.updateTouchpadSettings(
        sensitivity: sensChanged ? _sensitivity : null,
        naturalScroll: scrollChanged ? _naturalScroll : null,
      );
    }
    await widget.controller.updateConnectionSettings(
      customName: _nameCtrl.text.trim(),
      host: _hostCtrl.text.trim(),
      lanPort: lanPort,
      usbPort: usbPort,
      token: _tokenCtrl.text.trim(),
      mode: _mode,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final saved = widget.controller.savedDevices;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      decoration: BoxDecoration(
        color: LazyDeckColors.bgPanel,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: LazyDeckColors.borderStrong)),
      ),
      padding: EdgeInsets.fromLTRB(20, 0, 20, 22 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Fixed draggable header + handle bar so pulling down immediately dismisses the sheet
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (_) => _headerDragOffset = 0,
            onVerticalDragUpdate: (d) {
              if (d.delta.dy > 0) {
                _headerDragOffset += d.delta.dy;
              }
            },
            onVerticalDragEnd: (d) {
              final vel = d.primaryVelocity ?? 0;
              if (_headerDragOffset >= 38 || vel > 280) {
                Navigator.of(context).pop();
              }
              _headerDragOffset = 0;
            },
            child: Padding(
              padding: const EdgeInsets.only(top: 10, bottom: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: LazyDeckColors.borderStrong,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(
                        '设备与触控板',
                        style: TextStyle(
                          color: LazyDeckColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      ShadButton.secondary(
                        size: ShadButtonSize.sm,
                        onPressed: _scanQr,
                        leading: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Icon(
                            lc.LucideIcons.qrCode,
                            size: 14,
                            color: LazyDeckColors.appleBlue,
                          ),
                        ),
                        child: const Text('扫码配对新电脑'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Flexible(
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 4),
                    // Hardware finish switcher (Space Black vs Classic Silver MacBook Pro)
            _sectionTitle('Mac 机身外观'),
            const SizedBox(height: 8),
            Row(
              children: [
                    Row(
                      children: [
                        _finishChip(
                          LazyDeckFinish.system,
                          '跟随',
                          const Color(0xFF6E727A),
                          const Color(0xFFE3E4E5),
                        ),
                        const SizedBox(width: 8),
                        _finishChip(
                          LazyDeckFinish.spaceBlack,
                          '深空黑',
                          const Color(0xFF1E1E24),
                          const Color(0xFF35353E),
                        ),
                        const SizedBox(width: 8),
                        _finishChip(
                          LazyDeckFinish.silver,
                          '经典银',
                          const Color(0xFFE3E4E5),
                          const Color(0xFF2C2C2E),
                        ),
                      ],
                    ),
              ],
            ),
            const SizedBox(height: 14),
            // Dual-mode voice input source (Mac mic with CoreAudio device picker vs iPhone mic)
            _sectionTitle('语音输入来源（自动兼容当前输入法）'),
            const SizedBox(height: 8),
            Row(
              children: [
                _voiceSourceChip(
                  VoiceInputSource.macMic,
                  widget.controller.isMac ? 'Mac 麦克风' : '电脑麦克风',
                ),
                const SizedBox(width: 8),
                _voiceSourceChip(VoiceInputSource.phoneMic, 'iPhone 麦克风'),
              ],
            ),
            const SizedBox(height: 10),
            _sectionTitle('语音触发方式'),
            const SizedBox(height: 8),
            Row(
              children: [
                _voiceTriggerChip(VoiceTriggerMode.tapToggle, '点击开关'),
                const SizedBox(width: 6),
                _voiceTriggerChip(VoiceTriggerMode.holdToggle, '长按开关'),
                const SizedBox(width: 6),
                _voiceTriggerChip(VoiceTriggerMode.holdKey, '长按按住'),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              switch (widget.controller.voiceTriggerMode) {
                VoiceTriggerMode.tapToggle => '点一下开始录音，再点一下结束并上屏。',
                VoiceTriggerMode.holdToggle =>
                  '适配电脑单击型快捷键：按下发一次启动，松手再发一次结束。',
                VoiceTriggerMode.holdKey =>
                  '适配电脑按住说话型快捷键：按住期间保持按键按下，松手释放。',
              },
              style: TextStyle(color: LazyDeckColors.textSecondary, fontSize: 11.5),
            ),
            if (widget.controller.voiceSource == VoiceInputSource.macMic &&
                widget.controller.macAudioInputs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  _audioDeviceChip(
                    'system',
                    widget.controller.isMac ? '跟随 Mac 系统默认' : '跟随电脑系统默认',
                  ),
                  ...widget.controller.macAudioInputs.map(
                    (dev) => _audioDeviceChip(dev, dev),
                  ),
                ],
              ),
            ],
            if (saved.isNotEmpty) ...[
              const SizedBox(height: 16),
              _sectionTitle('已记住的 Mac（插线或近场自动直连）'),
              const SizedBox(height: 8),
              ...saved.map((d) {
                final isCurrent = d.token == widget.controller.token;
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? LazyDeckColors.appleBlue.withValues(alpha: 0.12)
                        : LazyDeckColors.bgCanvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isCurrent
                          ? LazyDeckColors.appleBlue.withValues(alpha: 0.55)
                          : LazyDeckColors.borderSubtle,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        lc.LucideIcons.laptop,
                        size: 16,
                        color: LazyDeckColors.textPrimary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: GestureDetector(
                          onTap: () async {
                            await widget.controller.selectSavedDevice(d);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          behavior: HitTestBehavior.opaque,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.name.isEmpty ? 'MacBook' : d.name,
                                style: TextStyle(
                                  color: LazyDeckColors.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${d.host}:${d.port} · USB ${d.usbPort}',
                                style: TextStyle(
                                  color: LazyDeckColors.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (isCurrent)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Icon(
                            lc.LucideIcons.check,
                            size: 15,
                            color: LazyDeckColors.appleBlue,
                          ),
                        ),
                      IconButton(
                        onPressed: () async {
                          await widget.controller.removeSavedDevice(d.token);
                          if (_tokenCtrl.text.trim() == d.token) {
                            _tokenCtrl.clear();
                            _hostCtrl.clear();
                            _nameCtrl.clear();
                          }
                          if (mounted) setState(() {});
                        },
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: 28,
                          height: 28,
                        ),
                        icon: Icon(
                          lc.LucideIcons.trash2,
                          size: 14,
                          color: LazyDeckColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
            const SizedBox(height: 12),
            _sectionTitle('连接通道'),
            const SizedBox(height: 8),
            Row(
              children: [
                _modeChip(ConnectionMode.auto, '自动'),
                const SizedBox(width: 6),
                _modeChip(ConnectionMode.usbOnly, '仅 USB'),
                const SizedBox(width: 6),
                _modeChip(ConnectionMode.lanOnly, '仅局域网'),
                const SizedBox(width: 6),
                _modeChip(ConnectionMode.bleOnly, '仅蓝牙'),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              switch (_mode) {
                ConnectionMode.bleOnly =>
                  '需在 Mac 控制中心开启「蓝牙备用通道 (BLE)」后使用。',
                ConnectionMode.auto || ConnectionMode.autoBle =>
                  '优先 USB 有线，其次局域网无线直连。',
                ConnectionMode.usbOnly => '使用数据线连接 Mac，首次插线请在 iPhone 上点击信任此电脑。',
                ConnectionMode.lanOnly => '直连 Mac 局域网（支持普通 Wi-Fi 或 Tailscale）。',
              },
              style: TextStyle(color: LazyDeckColors.textSecondary, fontSize: 12),
            ),
            ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final c = widget.controller;
                return Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.isConnected
                            ? '${c.hostName} · ${c.activeChannelLabel} 已连接'
                            : c.statusDetail,
                        style: TextStyle(
                          color: LazyDeckColors.textPrimary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    if (!c.isConnected && c.token.isNotEmpty)
                      TextButton(
                        onPressed: c.onAppResumed,
                        child: const Text('立即重试'),
                      ),
                  ],
                );
              },
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: LazyDeckColors.appleRed)),
            _labeledInput(_nameCtrl, '电脑自定义名称', '例如：我的 MacBook Pro'),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: _labeledInput(_hostCtrl, '电脑 IP', '192.168.0.102'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 1,
                  child: _labeledInput(
                    _lanPortCtrl,
                    'LAN 端口',
                    '19420',
                    isNumber: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: _labeledInput(_tokenCtrl, '配对 Token', '扫码一次自动记住'),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 1,
                  child: _labeledInput(
                    _usbPortCtrl,
                    'USB 端口',
                    '19421',
                    isNumber: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _sectionTitle('触控板手感'),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '灵敏度',
                  style: TextStyle(
                    color: LazyDeckColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ShadSlider(
                    initialValue: _sensitivity,
                    min: 0.6,
                    max: 3.0,
                    onChanged: (v) {
                      setState(() => _sensitivity = v);
                      widget.controller.updateTouchpadSettings(sensitivity: v);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 38,
                  child: Text(
                    '${_sensitivity.toStringAsFixed(1)}x',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: LazyDeckColors.textPrimary,
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Text(
                  widget.controller.isMac ? 'Mac 自然滚动方向' : '自然滚动方向',
                  style: TextStyle(
                    color: LazyDeckColors.textSecondary,
                    fontSize: 13,
                  ),
                ),
                const Spacer(),
                ShadSwitch(
                  value: _naturalScroll,
                  onChanged: (v) {
                    setState(() => _naturalScroll = v);
                    widget.controller.updateTouchpadSettings(naturalScroll: v);
                  },
                ),
              ],
            ),
            const SizedBox(height: 18),
            ShadButton(
              onPressed: _save,
              width: double.infinity,
              child: const Text('保存并连接'),
            ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _finishChip(
    LazyDeckFinish finish,
    String label,
    Color bodyColor,
    Color keyColor,
  ) {
    final active = widget.controller.finish == finish;
    return Expanded(
      child: GestureDetector(
        onTap: () async {
          await widget.controller.setFinish(finish);
          if (mounted) setState(() {});
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: active
                ? LazyDeckColors.appleBlue.withValues(alpha: 0.14)
                : LazyDeckColors.bgCanvas.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? LazyDeckColors.appleBlue.withValues(alpha: 0.75)
                  : LazyDeckColors.borderSubtle,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [bodyColor, keyColor],
                  ),
                  border: Border.all(
                    color: LazyDeckColors.borderStrong,
                    width: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: active
                      ? LazyDeckColors.appleBlue
                      : LazyDeckColors.textPrimary,
                  fontSize: 12,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _voiceTriggerChip(VoiceTriggerMode triggerMode, String label) {
    final active = widget.controller.voiceTriggerMode == triggerMode;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          widget.controller.setVoiceSettings(triggerMode: triggerMode);
          setState(() {});
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? LazyDeckColors.appleBlue.withValues(alpha: 0.16)
                : LazyDeckColors.bgCanvas,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? LazyDeckColors.appleBlue.withValues(alpha: 0.75)
                  : LazyDeckColors.borderSubtle,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? LazyDeckColors.appleBlue : LazyDeckColors.textSecondary,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _voiceSourceChip(VoiceInputSource src, String text) {
    final active = widget.controller.voiceSource == src;
    return Expanded(
      child: GestureDetector(
        onTap: () async {
          await widget.controller.setVoiceSettings(source: src);
          if (mounted) setState(() {});
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? LazyDeckColors.appleBlue.withValues(alpha: 0.14)
                : LazyDeckColors.bgCanvas.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? LazyDeckColors.appleBlue.withValues(alpha: 0.75)
                  : LazyDeckColors.borderSubtle,
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              color: active ? LazyDeckColors.appleBlue : LazyDeckColors.textPrimary,
              fontSize: 12,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _audioDeviceChip(String value, String label) {
    final active = widget.controller.selectedMacAudioInput == value;
    return GestureDetector(
      onTap: () async {
        await widget.controller.setVoiceSettings(macAudioInput: value);
        if (mounted) setState(() {});
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? LazyDeckColors.orange.withValues(alpha: 0.16)
              : LazyDeckColors.bgCanvas.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active
                ? LazyDeckColors.orange.withValues(alpha: 0.75)
                : LazyDeckColors.borderSubtle,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? LazyDeckColors.orange : LazyDeckColors.textSecondary,
            fontSize: 11,
            fontWeight: active ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _modeChip(ConnectionMode m, String text) {
    final active =
        _mode == m || (m == ConnectionMode.auto && _mode == ConnectionMode.autoBle);
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() => _mode = m);
          widget.controller.setConnectionMode(m);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? LazyDeckColors.appleBlue.withValues(alpha: 0.16)
                : LazyDeckColors.bgCanvas,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: active
                  ? LazyDeckColors.appleBlue.withValues(alpha: 0.7)
                  : LazyDeckColors.borderSubtle,
            ),
          ),
          child: Text(
            text,
            style: TextStyle(
              color: active ? LazyDeckColors.appleBlue : LazyDeckColors.textSecondary,
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: TextStyle(
        color: LazyDeckColors.textMuted,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.3,
      ),
    );
  }

  Widget _labeledInput(
    TextEditingController ctrl,
    String label,
    String hint, {
    bool isNumber = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: LazyDeckColors.textSecondary,
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 5),
        ShadInput(
          controller: ctrl,
          obscureText: ctrl == _tokenCtrl,
          placeholder: Text(hint),
          keyboardType: isNumber ? TextInputType.number : TextInputType.text,
        ),
      ],
    );
  }
}

class _QrScannerPage extends StatefulWidget {
  const _QrScannerPage();

  @override
  State<_QrScannerPage> createState() => _QrScannerPageState();
}

class _QrScannerPageState extends State<_QrScannerPage> {
  bool _handled = false;

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.isEmpty) continue;
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        final info = PairingInfo.fromJson(map);
        if (info.token.isNotEmpty) {
          _handled = true;
          Navigator.of(context).pop(info);
          return;
        }
      } catch (_) {}
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: LazyDeckColors.textPrimary,
        title: const Text('扫描电脑端配对二维码', style: TextStyle(fontSize: 15)),
      ),
      body: MobileScanner(onDetect: _onDetect),
    );
  }
}
