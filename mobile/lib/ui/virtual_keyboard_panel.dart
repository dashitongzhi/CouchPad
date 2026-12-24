import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum VirtualKeyboardTab { ime, computer }

/// UU-Remote inspired bottom-docked dual-mode keyboard overlay:
/// - Top switcher bar: [输入法] | [电脑键盘] | [⊗]
/// - "输入法": triggers native iOS keyboard directly (live input into Mac cursor)
/// - "电脑键盘": 2-page swipeable physical Mac keyboard with [☐ 组合键模式] + [Control / Shift / Option / ⌘]
class VirtualKeyboardOverlay extends StatefulWidget {
  final VirtualKeyboardTab activeTab;
  final double imeHeight;
  final ValueChanged<double> onImeHeightMeasured;
  final ValueChanged<VirtualKeyboardTab> onSelectTab;
  final VoidCallback onClose;
  final ValueChanged<String> onTriggerKey;

  const VirtualKeyboardOverlay({
    super.key,
    required this.activeTab,
    required this.imeHeight,
    required this.onImeHeightMeasured,
    required this.onSelectTab,
    required this.onClose,
    required this.onTriggerKey,
  });

  @override
  State<VirtualKeyboardOverlay> createState() => _VirtualKeyboardOverlayState();
}

class _VirtualKeyboardOverlayState extends State<VirtualKeyboardOverlay> {
  final PageController _pageCtrl = PageController();
  int _pageIndex = 0;
  late double _fixedBodyHeight;
  double _lastRawInset = 0;
  Timer? _imeSettleTimer;

  bool _comboMode = false;
  bool _ctrl = false;
  bool _shift = false;
  bool _option = false;
  bool _cmd = false;

  @override
  void initState() {
    super.initState();
    _fixedBodyHeight = widget.imeHeight;
  }

  @override
  void didUpdateWidget(covariant VirtualKeyboardOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTab != widget.activeTab &&
        widget.activeTab == VirtualKeyboardTab.ime &&
        (_ctrl || _shift || _option || _cmd)) {
      _ctrl = false;
      _shift = false;
      _option = false;
      _cmd = false;
    }
  }

  @override
  void dispose() {
    _imeSettleTimer?.cancel();
    _pageCtrl.dispose();
    super.dispose();
  }

  void _scheduleImeHeightCalibration(double kbdInset) {
    if (widget.activeTab != VirtualKeyboardTab.ime || kbdInset < 180) return;
    if ((kbdInset - _lastRawInset).abs() < 0.5) return;
    _lastRawInset = kbdInset;

    // Expanding to a taller IME updates immediately so the bar never gets covered.
    if (kbdInset > _fixedBodyHeight + 0.5) {
      _fixedBodyHeight = kbdInset;
      widget.onImeHeightMeasured(kbdInset);
    }

    // Shrinking to a shorter IME (e.g. switching mobile IME) waits 220ms to ensure
    // the keyboard animation has settled rather than reacting mid-slide.
    _imeSettleTimer?.cancel();
    _imeSettleTimer = Timer(const Duration(milliseconds: 220), () {
      if (!mounted || widget.activeTab != VirtualKeyboardTab.ime) return;
      final settled = MediaQuery.of(context).viewInsets.bottom;
      if (settled >= 180 && (settled - _fixedBodyHeight).abs() >= 1.0) {
        setState(() => _fixedBodyHeight = settled);
        widget.onImeHeightMeasured(settled);
      }
    });
  }

  void _toggleModifier(String mod) {
    HapticFeedback.selectionClick();
    setState(() {
      switch (mod) {
        case 'ctrl':
          _ctrl = !_ctrl;
        case 'shift':
          _shift = !_shift;
        case 'alt':
          _option = !_option;
        case 'cmd':
          _cmd = !_cmd;
      }
    });
  }

  void _sendKey(String keyCode) {
    HapticFeedback.lightImpact();
    final parts = <String>[];
    if (_ctrl) parts.add('ctrl');
    if (_shift) parts.add('shift');
    if (_option) parts.add('alt');
    if (_cmd) parts.add('cmd');
    parts.add(keyCode);

    widget.onTriggerKey('__hk:${parts.join('+')}');

    // In non-combo mode, auto-release one-shot modifiers after sending the key
    if (!_comboMode && (_ctrl || _shift || _option || _cmd)) {
      setState(() {
        _ctrl = false;
        _shift = false;
        _option = false;
        _cmd = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final kbdInset = MediaQuery.of(context).viewInsets.bottom;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scheduleImeHeightCalibration(kbdInset);
      }
    });

    final isIme = widget.activeTab == VirtualKeyboardTab.ime;
    final safeBottom = bottomPad > 0 ? bottomPad : 8.0;
    // Keep the computer keyboard permanently mounted underneath at the exact IME height:
    // switching IME <-> Computer Keyboard simply covers or reveals the underlying layer
    // without black flashes, height dips, or bottom jumps.
    final bodyHeight = isIme
        ? math.max(kbdInset, _fixedBodyHeight)
        : _fixedBodyHeight;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Material(
        color: const Color(0xFF0A0A0C),
        elevation: 16,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeaderBar(),
            SizedBox(
              height: bodyHeight,
              child: IgnorePointer(
                ignoring: isIme,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(0, 6, 0, safeBottom),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: _buildModifierRow(),
                      ),
                      const SizedBox(height: 5),
                      Expanded(
                        child: PageView(
                          controller: _pageCtrl,
                          onPageChanged: (i) => setState(() => _pageIndex = i),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: _buildMainKeyboardPage(),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              child: _buildFunctionKeyboardPage(),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          _pageIndicator(0),
                          const SizedBox(width: 8),
                          _pageIndicator(1),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeaderBar() {
    final isIme = widget.activeTab == VirtualKeyboardTab.ime;
    final isComp = widget.activeTab == VirtualKeyboardTab.computer;
    return Container(
      height: 44,
      decoration: const BoxDecoration(
        color: Color(0xFF23252A),
        border: Border(
          top: BorderSide(color: Color(0xFF34373F), width: 0.6),
          bottom: BorderSide(color: Color(0xFF141518), width: 0.8),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(
            child: _headerTabButton(
              label: '手机键盘',
              active: isIme,
              onTap: () => widget.onSelectTab(VirtualKeyboardTab.ime),
            ),
          ),
          Expanded(
            child: _headerTabButton(
              label: '电脑键盘',
              active: isComp,
              onTap: () => widget.onSelectTab(VirtualKeyboardTab.computer),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onClose();
            },
            child: Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.only(left: 6),
              decoration: const BoxDecoration(
                color: Color(0xFFD6D8DE),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.close,
                size: 15,
                color: Color(0xFF23252A),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _headerTabButton({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: active ? const Color(0xFF4B8BFF) : const Color(0xFFE6E8EE),
                fontSize: 15,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: 2.2,
              width: active ? 56 : 0,
              decoration: BoxDecoration(
                color: const Color(0xFF4B8BFF),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModifierRow() {
    return SizedBox(
      height: 38,
      child: Row(
        children: [
          Expanded(
            flex: 19,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _comboMode = !_comboMode;
                  if (!_comboMode) {
                    _ctrl = _shift = _option = _cmd = false;
                  }
                });
              },
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: _comboMode
                          ? const Color(0xFF4B8BFF)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: _comboMode
                            ? const Color(0xFF4B8BFF)
                            : const Color(0xFFC8CCD6),
                        width: 1.5,
                      ),
                    ),
                    child: _comboMode
                        ? const Icon(Icons.check, size: 12, color: Colors.white)
                        : null,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '组合键模式',
                    style: TextStyle(
                      color: Color(0xFFEAECEF),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            flex: 10,
            child: _modKey('Control', _ctrl, () => _toggleModifier('ctrl')),
          ),
          const SizedBox(width: 5),
          Expanded(
            flex: 10,
            child: _modKey('Shift', _shift, () => _toggleModifier('shift')),
          ),
          const SizedBox(width: 5),
          Expanded(
            flex: 10,
            child: _modKey('Option', _option, () => _toggleModifier('alt')),
          ),
          const SizedBox(width: 5),
          Expanded(
            flex: 10,
            child: _modKey('⌘', _cmd, () => _toggleModifier('cmd'), fontSize: 17),
          ),
        ],
      ),
    );
  }

  Widget _modKey(
    String label,
    bool active,
    VoidCallback onTap, {
    double fontSize = 13.5,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? const Color(0xFF2D6BFF) : const Color(0xFF23252A),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: active ? const Color(0xFF6699FF) : const Color(0xFF2E3138),
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  /// Page 1: Full QWERTY + Numbers + Symbols + Backspace + Space + Enter (matching UU screenshot 2)
  Widget _buildMainKeyboardPage() {
    return Column(
      children: [
        Expanded(
          child: _keyRow([
            _VKey('-', '-', sub: '_', code: '-'),
            _VKey('=', '=', sub: '+', code: '='),
            _VKey('[  {', '[', code: '['),
            _VKey(']  }', ']', code: ']'),
            _VKey('|  \\', '\\', code: '\\'),
            _VKey(';  :', ';', code: ';'),
            _VKey('"  \'', "'", code: "'"),
            _VKey('<  ,', ',', code: ','),
            _VKey('>  .', '.', code: '.'),
            _VKey('?  /', '/', code: '/'),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            for (final d in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'])
              _VKey(d, d, code: d),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            for (final k in ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P'])
              _VKey(k, k, code: k.toLowerCase()),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            for (final k in ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L'])
              _VKey(k, k, code: k.toLowerCase()),
            const _VKey('⌫', '⌫', code: 'backspace', icon: Icons.arrow_back),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            for (final k in ['Z', 'X', 'C', 'V', 'B', 'N', 'M'])
              _VKey(k, k, code: k.toLowerCase()),
            const _VKey('Space', 'Space', code: 'space', flex: 15),
            const _VKey('Enter', 'Enter', code: 'enter', flex: 15),
          ]),
        ),
      ],
    );
  }

  /// Page 2: Esc / Tab / F1-F12 / Navigation / Arrows (matching UU screenshot 1)
  Widget _buildFunctionKeyboardPage() {
    return Column(
      children: [
        Expanded(
          child: _keyRow([
            const _VKey('Esc', 'Esc', code: 'esc'),
            const _VKey('Tab', 'Tab', code: 'tab'),
            const _VKey('~  `', '`', code: '`'),
            const _VKey('PrtScr', 'PrtScr', code: 'prtscr', fontSize: 13.5),
            const _VKey('ScrLK', 'ScrLK', code: 'scrlk', fontSize: 13.5),
            const _VKey('Pause', 'Pause', code: 'pause', fontSize: 13.5),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            const _VKey('F1', 'F1', code: 'f1'),
            const _VKey('F2', 'F2', code: 'f2'),
            const _VKey('F3', 'F3', code: 'f3'),
            const _VKey('Ins', 'Ins', code: 'ins'),
            const _VKey('Home', 'Home', code: 'home', fontSize: 14),
            const _VKey('PgUp', 'PgUp', code: 'pgup', fontSize: 14),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            const _VKey('F4', 'F4', code: 'f4'),
            const _VKey('F5', 'F5', code: 'f5'),
            const _VKey('F6', 'F6', code: 'f6'),
            const _VKey('Del', 'Del', code: 'del'),
            const _VKey('End', 'End', code: 'end'),
            const _VKey('PgDn', 'PgDn', code: 'pgdn', fontSize: 14),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            const _VKey('F7', 'F7', code: 'f7'),
            const _VKey('F8', 'F8', code: 'f8'),
            const _VKey('F9', 'F9', code: 'f9'),
            const _VKey('Caps', 'Caps', code: 'capslock', fontSize: 14),
            const _VKey('▲', '▲', code: 'up', fontSize: 14),
            const _VKey('', '', code: '', isSpacer: true),
          ]),
        ),
        const SizedBox(height: 5),
        Expanded(
          child: _keyRow([
            const _VKey('F10', 'F10', code: 'f10'),
            const _VKey('F11', 'F11', code: 'f11'),
            const _VKey('F12', 'F12', code: 'f12'),
            const _VKey('◀', '◀', code: 'left', fontSize: 14),
            const _VKey('▼', '▼', code: 'down', fontSize: 14),
            const _VKey('▶', '▶', code: 'right', fontSize: 14),
          ]),
        ),
      ],
    );
  }

  Widget _keyRow(List<_VKey> keys) {
    return Row(
      children: [
        for (int i = 0; i < keys.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            flex: keys[i].flex,
            child: keys[i].isSpacer
                ? const SizedBox.shrink()
                : _PhysicalKeyCap(
                    keySpec: keys[i],
                    onTap: () => _sendKey(keys[i].code),
                  ),
          ),
        ],
      ],
    );
  }

  Widget _pageIndicator(int idx) {
    final active = _pageIndex == idx;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 22,
      height: 3.5,
      decoration: BoxDecoration(
        color: active ? Colors.white : const Color(0xFF555860),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

class _VKey {
  final String label;
  final String primary;
  final String? sub;
  final String code;
  final int flex;
  final double? fontSize;
  final IconData? icon;
  final bool isSpacer;

  const _VKey(
    this.label,
    this.primary, {
    this.sub,
    required this.code,
    this.flex = 10,
    this.fontSize,
    this.icon,
    this.isSpacer = false,
  });
}

class _PhysicalKeyCap extends StatefulWidget {
  final _VKey keySpec;
  final VoidCallback onTap;

  const _PhysicalKeyCap({required this.keySpec, required this.onTap});

  @override
  State<_PhysicalKeyCap> createState() => _PhysicalKeyCapState();
}

class _PhysicalKeyCapState extends State<_PhysicalKeyCap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) {
        setState(() => _pressed = false);
        widget.onTap();
      },
      onTapCancel: () => setState(() => _pressed = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 60),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _pressed ? const Color(0xFF3E424D) : const Color(0xFF23252A),
          borderRadius: BorderRadius.circular(6.5),
          border: Border.all(
            color: _pressed ? const Color(0xFF5C6270) : const Color(0xFF2D3037),
            width: 0.7,
          ),
        ),
        child: widget.keySpec.icon != null
            ? Icon(widget.keySpec.icon, size: 17, color: Colors.white)
            : widget.keySpec.sub != null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        widget.keySpec.sub!,
                        style: const TextStyle(
                          color: Color(0xFFD0D4DC),
                          fontSize: 12,
                          height: 1.0,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        widget.keySpec.primary,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          height: 1.0,
                        ),
                      ),
                    ],
                  )
                : Text(
                    widget.keySpec.label,
                    maxLines: 1,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: widget.keySpec.fontSize ?? 15.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
      ),
    );
  }
}
