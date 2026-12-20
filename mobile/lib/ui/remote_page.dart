import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lc;
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../app/state.dart';
import '../app/theme.dart';
import 'connect_sheet.dart';
import 'deck_panel.dart';
import 'status_bar.dart';
import 'touchpad_panel.dart';

class RemotePage extends StatefulWidget {
  final CouchPadController controller;

  const RemotePage({super.key, required this.controller});

  @override
  State<RemotePage> createState() => _RemotePageState();
}

class _RemotePageState extends State<RemotePage> with WidgetsBindingObserver {
  int _lastToastSeq = 0;
  bool _editMode = false;
  bool _draggingSplit = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WakelockPlus.enable();
    widget.controller.addListener(_onControllerUpdate);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerUpdate);
    WidgetsBinding.instance.removeObserver(this);
    WakelockPlus.disable();
    super.dispose();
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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.16),
      builder: (_) => _QuickTextSheet(controller: widget.controller),
    );
  }

  void _toggleEditMode() {
    setState(() => _editMode = !_editMode);
  }

  @override
  Widget build(BuildContext context) {
    final isSilver = CouchColors.current.brightness == Brightness.light;
    return Scaffold(
      backgroundColor: CouchColors.bgCanvas,
      body: Stack(
        children: [
          // Real MacBook Pro anodized aluminum: zero fake grain, 4-layer optical luminance layering
          Positioned.fill(
            child: DecoratedBox(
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
          ),
          // Broad diffuse overhead metallic sheen
          Positioned.fill(
            child: DecoratedBox(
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
          ),
          // Subtle anodized seal clearcoat band
          Positioned.fill(
            child: DecoratedBox(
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
          ),
          // Gentle lower-deck natural luminance rolloff
          Positioned.fill(
            child: DecoratedBox(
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
          ),
          SafeArea(
            bottom: false,
            child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              return Column(
                children: [
                  CouchStatusBar(
                    controller: widget.controller,
                    editMode: _editMode,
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
                          color: CouchColors.orange.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: CouchColors.orange.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: CouchColors.orange,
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
                                    color: CouchColors.textPrimary,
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
                                    color: CouchColors.textSecondary,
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
                                  color: CouchColors.orange,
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
                        final usable = (constraints.maxHeight - handleHeight)
                            .clamp(220.0, 2000.0);
                        final ratio = widget.controller.deckSplitRatio;
                        final deckH = usable * ratio;
                        final padH = usable - deckH;

                        return Column(
                          children: [
                            // Upper — Adaptive 4x3 Space Black Magic Keyboard
                            SizedBox(
                              height: deckH,
                              child: DeckPanel(
                                controller: widget.controller,
                                editMode: _editMode,
                                onToggleEditMode: _toggleEditMode,
                                onOpenConnect: _openSettings,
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
                                        ? CouchColors.appleBlue
                                        : CouchColors.splitHandleColor,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                            // Lower — Edge-to-edge full-bleed Force Touch glass trackpad
                            SizedBox(
                              height: padH,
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
        ],
      ),
    );
  }
}

class _QuickTextSheet extends StatefulWidget {
  final CouchPadController controller;

  const _QuickTextSheet({required this.controller});

  @override
  State<_QuickTextSheet> createState() => _QuickTextSheetState();
}

class _QuickTextSheetState extends State<_QuickTextSheet> {
  static const _sentinel = '\u200B';
  late final TextEditingController _textCtrl;
  final FocusNode _focusNode = FocusNode();
  bool _internalUpdate = false;
  String _lastSentPreview = '';

  @override
  void initState() {
    super.initState();
    _textCtrl = TextEditingController(text: _sentinel);
    _textCtrl.selection = const TextSelection.collapsed(offset: 1);
    _textCtrl.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _textCtrl.removeListener(_onTextChanged);
    _textCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _resetSentinel() {
    _internalUpdate = true;
    _textCtrl.value = const TextEditingValue(
      text: _sentinel,
      selection: TextSelection.collapsed(offset: 1),
    );
    _internalUpdate = false;
  }

  void _onTextChanged() {
    if (_internalUpdate) return;
    final val = _textCtrl.value;
    // Wait until IME composing finishes (e.g. Chinese pinyin candidate selection)
    if (val.composing.isValid && !val.composing.isCollapsed) {
      return;
    }

    final raw = val.text;
    if (raw.isEmpty) {
      // Backspace deleted the sentinel -> forward live backspace to Mac
      widget.controller.triggerAction('__key_backspace');
      _resetSentinel();
      return;
    }

    final clean = raw.replaceAll(_sentinel, '');
    if (clean.isEmpty) return;

    // Split newlines so Enter keys execute as real Return events on Mac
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

    if (mounted) {
      setState(() {
        final next = '$_lastSentPreview$clean';
        _lastSentPreview = next.length > 26
            ? next.substring(next.length - 26)
            : next;
      });
    }
    _resetSentinel();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: CouchColors.bgPanel,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border(top: BorderSide(color: CouchColors.borderStrong)),
        ),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Row(
          children: [
            Icon(
              lc.LucideIcons.keyboard,
              size: 15,
              color: CouchColors.appleGreen,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _textCtrl,
                focusNode: _focusNode,
                autofocus: true,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) {
                  widget.controller.triggerAction('__key_return');
                  _focusNode.requestFocus();
                },
                style: TextStyle(
                  color: CouchColors.textPrimary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: _lastSentPreview.isEmpty
                      ? '实时直输到 Mac 光标处（打字即上屏）'
                      : '已输入：$_lastSentPreview',
                  hintStyle: TextStyle(
                    color: CouchColors.textMuted,
                    fontSize: 12.5,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 6),
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () async {
                HapticFeedback.selectionClick();
                await widget.controller.sendClipboardToMac();
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: CouchColors.toolbarChipBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: CouchColors.borderSubtle),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      lc.LucideIcons.clipboard,
                      size: 12.5,
                      color: CouchColors.appleBlue,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '粘贴',
                      style: TextStyle(
                        color: CouchColors.appleBlue,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => Navigator.of(context).pop(),
              child: Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: CouchColors.toolbarChipBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: CouchColors.borderSubtle),
                ),
                child: Icon(
                  lc.LucideIcons.x,
                  size: 14,
                  color: CouchColors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
