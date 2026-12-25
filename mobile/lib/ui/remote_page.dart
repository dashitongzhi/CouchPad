import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app/state.dart';
import '../app/theme.dart';
import 'connect_sheet.dart';
import 'deck_panel.dart';
import 'status_bar.dart';
import 'touchpad_panel.dart';
import 'virtual_keyboard_panel.dart';

class RemotePage extends StatefulWidget {
  final LazyDeckController controller;

  const RemotePage({super.key, required this.controller});

  @override
  State<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends State<RemotePage> with WidgetsBindingObserver {
  static const _kbdSentinel = '\u200B';
  static const _nativeKbdMethod = MethodChannel('com.kral.lazydeck/keyboard');
  static const _nativeKbdEvents = EventChannel(
    'com.kral.lazydeck/keyboard_events',
  );
  StreamSubscription<dynamic>? _nativeKbdSub;
  int _lastToastSeq = 0;
  bool _editMode = false;
  bool _draggingSplit = false;
  bool _keyboardOverlayOpen = false;
  VirtualKeyboardTab _keyboardTab = VirtualKeyboardTab.ime;
  bool _kbdInternalUpdate = false;
  late final TextEditingController _liveKbdCtrl;
  final FocusNode _liveKbdFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    widget.controller.addListener(_onControllerUpdate);
    _liveKbdCtrl = TextEditingController(text: _kbdSentinel);
    _liveKbdCtrl.selection = const TextSelection.collapsed(offset: 1);
    _liveKbdCtrl.addListener(_onLiveKeyboardChanged);
    _liveKbdFocus.addListener(_onLiveKeyboardFocusChanged);
    if (Platform.isIOS) {
      _nativeKbdSub = _nativeKbdEvents.receiveBroadcastStream().listen((
        dynamic ev,
      ) {
        if (ev is! Map) return;
        switch (ev['type']) {
          case 'text':
            final text = ev['text'] as String? ?? '';
            if (text.isNotEmpty) {
              widget.controller.sendText(text, submitReturn: false);
            }
          case 'key':
            final id = ev['id'] as String? ?? '';
            if (id.isNotEmpty) {
              widget.controller.triggerAction(id);
            }
          case 'state':
            final open = ev['open'] == true;
            if (mounted && _keyboardOverlayOpen != open) {
              setState(() => _keyboardOverlayOpen = open);
            }
        }
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _nativeKbdSub?.cancel();
    widget.controller.removeListener(_onControllerUpdate);
    WidgetsBinding.instance.removeObserver(this);
    _liveKbdCtrl.removeListener(_onLiveKeyboardChanged);
    _liveKbdFocus.removeListener(_onLiveKeyboardFocusChanged);
    _liveKbdCtrl.dispose();
    _liveKbdFocus.dispose();
    WakelockPlus.disable();
    super.dispose();
  }

  void _onLiveKeyboardFocusChanged() {
    // When user dismisses the native iOS keyboard while in IME tab, keep state clean
    if (mounted &&
        !_liveKbdFocus.hasFocus &&
        _keyboardOverlayOpen &&
        _keyboardTab == VirtualKeyboardTab.ime) {
      setState(() => _keyboardOverlayOpen = false);
    }
  }

  void _resetLiveKeyboardSentinel() {
    _kbdInternalUpdate = true;
    _liveKbdCtrl.value = const TextEditingValue(
      text: _kbdSentinel,
      selection: TextSelection.collapsed(offset: 1),
    );
    _kbdInternalUpdate = false;
  }

  void _onLiveKeyboardChanged() {
    if (_kbdInternalUpdate) return;
    final val = _liveKbdCtrl.value;
    if (val.composing.isValid && !val.composing.isCollapsed) {
      return;
    }
    final raw = val.text;
    if (raw.isEmpty) {
      widget.controller.triggerAction('__key_backspace');
      _resetLiveKeyboardSentinel();
      return;
    }
    final clean = raw.replaceAll(_kbdSentinel, '');
    if (clean.isEmpty) return;

    if (clean.contains('\n')) {
      final parts = clean.split('\n');
      for (int i = 0; i < parts.length; i++) {
        if (parts[i].isNotEmpty) {
          widget.controller.sendText(parts[i], submitReturn: false);
        }
        if (i < parts.length - 1) {
          widget.controller.triggerAction('__key_return');
        }
      }
    } else {
      widget.controller.sendText(clean, submitReturn: false);
    }
    _resetLiveKeyboardSentinel();
  }

  @override
  void didChangePlatformBrightness() {
    widget.controller.onPlatformBrightnessChanged();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      WakelockPlus.enable();
      widget.controller.onAppResumed();
    }
  }

  void _onControllerUpdate() {
    if (!mounted) return;
    if (!widget.controller.isConnected && _keyboardOverlayOpen) {
      _closeVirtualKeyboard();
    }
    if (widget.controller.toastSeq != _lastToastSeq &&
        widget.controller.lastToastMessage != null) {
      _lastToastSeq = widget.controller.toastSeq;
      ShadToaster.of(context).show(
        ShadToast(
          title: Text(widget.controller.lastToastMessage!),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ConnectSheet(controller: widget.controller),
    );
  }

  void _openTextInputSheet() {
    if (Platform.isIOS) {
      _nativeKbdMethod.invokeMethod<bool>('toggle').catchError((_) => false);
      return;
    }
    if (_keyboardOverlayOpen) {
      _closeVirtualKeyboard();
    } else {
      // Always default to mobile IME keyboard first so height calibrates naturally
      setState(() {
        _keyboardTab = VirtualKeyboardTab.ime;
        _keyboardOverlayOpen = true;
      });
      _resetLiveKeyboardSentinel();
      _liveKbdFocus.requestFocus();
    }
  }

  void _selectVirtualKeyboardTab(VirtualKeyboardTab tab) {
    if (_keyboardTab == tab && _keyboardOverlayOpen) return;
    setState(() {
      _keyboardTab = tab;
      _keyboardOverlayOpen = true;
    });
    if (tab == VirtualKeyboardTab.ime) {
      _resetLiveKeyboardSentinel();
      _liveKbdFocus.requestFocus();
    } else {
      _liveKbdFocus.unfocus();
    }
  }

  void _closeVirtualKeyboard() {
    _liveKbdFocus.unfocus();
    if (_keyboardOverlayOpen) {
      setState(() => _keyboardOverlayOpen = false);
    }
  }

  void _toggleEditMode() {
    setState(() => _editMode = !_editMode);
  }

  @override
  Widget build(BuildContext context) {
    final isSilver = LazyDeckColors.current.brightness == Brightness.light;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: LazyDeckColors.bgCanvas,
      body: Stack(
        children: [
          // Zero-footprint invisible live keyboard bridge: overlays native iOS keyboard
          // on top without shifting or compressing the layout above.
          Positioned(
            left: -200,
            top: -200,
            width: 1,
            height: 1,
            child: Opacity(
              opacity: 0,
              child: TextField(
                controller: _liveKbdCtrl,
                focusNode: _liveKbdFocus,
                keyboardAppearance: MediaQuery.platformBrightnessOf(context),
                autocorrect: true,
                enableSuggestions: true,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  widget.controller.triggerAction('__key_return');
                  _liveKbdFocus.requestFocus();
                },
              ),
            ),
          ),
          // Real MacBook Pro anodized aluminum: rasterize static 4-layer metallic background once
          Positioned.fill(
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.48, 1.0],
                        colors: isSilver
                            ? const [
                                Color(0xFFDDE0E2),
                                Color(0xFFD5D7DA),
                                Color(0xFFCBCED1),
                              ]
                            : const [
                                Color(0xFF242628),
                                Color(0xFF202224),
                                Color(0xFF1C1E20),
                              ],
                      ),
                    ),
                  ),
                  // Broad diffuse overhead metallic sheen
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.56, -0.88),
                        radius: 1.35,
                        stops: const [0.0, 0.45, 1.0],
                        colors: [
                          Colors.white.withValues(alpha: isSilver ? 0.30 : 0.05),
                          Colors.white.withValues(alpha: isSilver ? 0.10 : 0.018),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  // Subtle anodized seal clearcoat band
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.24, 0.46, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.white.withValues(alpha: isSilver ? 0.10 : 0.028),
                          Colors.transparent,
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  // Gentle lower-deck natural luminance rolloff
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.55, 1.0],
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: isSilver ? 0.06 : 0.10),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              return Column(
                children: [
                  LazyDeckStatusBar(
                    controller: widget.controller,
                    editMode: _editMode,
                    keyboardActive: _keyboardOverlayOpen,
                    onOpenSettings: _openSettings,
                    onOpenEditor: _toggleEditMode,
                    onOpenTextInput: _openTextInputSheet,
                  ),
                  if (widget.controller.isPhoneVoiceRecording)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 2),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: LazyDeckColors.orange.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: LazyDeckColors.orange.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: LazyDeckColors.orange,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  widget.controller.triggerAction(
                                    'voice_input',
                                  );
                                },
                                child: Text(
                                  widget.controller.phoneVoicePreview.isEmpty
                                      ? '正在用 iPhone 麦克风聆听…'
                                      : widget.controller.phoneVoicePreview,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: LazyDeckColors.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                widget.controller.cancelPhoneMicVoice();
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Text(
                                  '取消',
                                  style: TextStyle(
                                    color: LazyDeckColors.textSecondary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.lightImpact();
                                widget.controller.triggerAction('voice_input');
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: LazyDeckColors.orange,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Text(
                                  '发送',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const handleHeight = 22.0;
                        final rawUsable = (constraints.maxHeight - handleHeight);
                        final usable = rawUsable.clamp(0.0, 2000.0);
                        final ratio = widget.controller.deckSplitRatio;
                        final deckH = usable * ratio;
                        final padH = usable - deckH;

                        return Column(
                          children: [
                            // Upper — Adaptive 4x3 Space Black Magic Keyboard
                            SizedBox(
                              height: deckH,
                              child: RepaintBoundary(
                                child: DeckPanel(
                                  controller: widget.controller,
                                  editMode: _editMode,
                                  onToggleEditMode: _toggleEditMode,
                                  onOpenConnect: _openSettings,
                                ),
                              ),
                            ),
                            // Draggable split handle (drag up/down to resize, double-tap to reset)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onVerticalDragStart: (_) {
                                HapticFeedback.selectionClick();
                                setState(() => _draggingSplit = true);
                              },
                              onVerticalDragUpdate: (details) {
                                final deltaRatio = details.delta.dy / usable;
                                widget.controller.setDeckSplitRatioLive(
                                  widget.controller.deckSplitRatio + deltaRatio,
                                );
                              },
                              onVerticalDragEnd: (_) {
                                setState(() => _draggingSplit = false);
                                widget.controller.saveDeckSplitRatio(
                                  widget.controller.deckSplitRatio,
                                );
                              },
                              onVerticalDragCancel: () {
                                setState(() => _draggingSplit = false);
                                widget.controller.saveDeckSplitRatio(
                                  widget.controller.deckSplitRatio,
                                );
                              },
                              onDoubleTap: () {
                                HapticFeedback.lightImpact();
                                widget.controller.saveDeckSplitRatio(0.54);
                              },
                              child: Container(
                                height: handleHeight,
                                width: double.infinity,
                                alignment: Alignment.center,
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 120),
                                  width: _draggingSplit ? 52 : 38,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: _draggingSplit
                                        ? LazyDeckColors.appleBlue
                                        : LazyDeckColors.splitHandleColor,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                            // Lower — Edge-to-edge full-bleed Force Touch glass trackpad
                            SizedBox(
                              height: padH,
                              child: RepaintBoundary(
                                child: TouchpadPanel(
                                  sensitivity: widget.controller.sensitivity,
                                  naturalScroll: widget.controller.naturalScroll,
                                  isConnected: widget.controller.isConnected,
                                  onMove: widget.controller.sendMouseMove,
                                  onScroll: widget.controller.sendMouseScroll,
                                  onButton: widget.controller.sendMouseButton,
                                  onGestureAction:
                                      widget.controller.triggerAction,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (!Platform.isIOS && _keyboardOverlayOpen)
          VirtualKeyboardOverlay(
            activeTab: _keyboardTab,
            imeHeight: widget.controller.measuredImeHeight,
            onImeHeightMeasured: widget.controller.updateMeasuredImeHeight,
            onSelectTab: _selectVirtualKeyboardTab,
            onClose: _closeVirtualKeyboard,
            onTriggerKey: widget.controller.triggerAction,
          ),
        ],
      ),
    );
  }
}
