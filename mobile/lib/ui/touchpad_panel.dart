import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/theme.dart';
import '../protocol/frame.dart';
import '../utils/accel.dart';

enum _PadMode {
  idle,
  oneFinger,
  oneMove,
  dragMaybe,
  dragging,
  twoFinger,
  twoScroll,
  twoPinch,
  threeFinger,
  threeTriggered,
  fourFinger,
  fourTriggered,
}

/// Space Black MacBook Force Touch Trackpad:
/// - Clean CNC-chamfered matte glass surface (no cluttered permanent text)
/// - Transient floating HUD pill when multi-finger Mac gestures trigger
/// - Complete macOS multi-touch gesture set + graded Taptic feedback:
///   1-finger move / tap (instant Left Click) / double-tap / double-tap+hold drag
///   2-finger tap (Right Click) / 2-finger smooth inertial scroll / 2-finger pinch zoom
///   3-finger swipe up (Mission Control) / down (App Exposé) / left & right (Switch Space)
///   4-finger spread (Show Desktop)
class TouchpadPanel extends StatefulWidget {
  final double sensitivity;
  final bool naturalScroll;
  final bool isConnected;
  final void Function(int dx, int dy) onMove;
  final void Function(int dx, int dy) onScroll;
  final void Function(int button, int action) onButton;
  final void Function(String gestureActionId) onGestureAction;

  const TouchpadPanel({
    super.key,
    required this.sensitivity,
    required this.naturalScroll,
    required this.isConnected,
    required this.onMove,
    required this.onScroll,
    required this.onButton,
    required this.onGestureAction,
  });

  @override
  State<TouchpadPanel> createState() => _TouchpadPanelState();
}

class _TouchpadPanelState extends State<TouchpadPanel> {
  static const int _tapMaxMs = 240;
  static const int _twoTapMaxMs = 240;
  static const int _twoTapChordWindowMs = 120;
  static const double _twoTapMaxSpan = 200.0;
  static const double _palmEdgeHorizontal = 10.0;
  static const double _palmEdgeBottom = 12.0;
  static const double _oneMoveStartDist = 4.0;
  static const double _oneTapMaxDist = 9.0;
  static const double _twoTapMaxDist = 10.0;
  static const double _twoScrollStartDist = 5.0;
  static const int _twoScrollGraceMs = 55;
  static const double _pinchThreshold = 34.0;
  static const int _doubleTapWindowMs = 260;
  static const double _dragStartDist = 5.0;
  static const double _threeSwipeThreshold = 16.0;
  static const double _threeHorizontalThreshold = 14.0;
  static const double _fourSpreadThreshold = 30.0;

  final PointerAccelerator _accel = PointerAccelerator();
  final Map<int, Offset> _pointers = {};
  final Map<int, Offset> _pointerStarts = {};
  final Set<int> _ignoredPalmPointers = {};
  Size _padSize = Size.zero;

  _PadMode _mode = _PadMode.idle;
  int _maxFingersInCycle = 0;
  double _maxDistInCycle = 0;
  bool _twoTapEligible = false;
  DateTime _cycleStartTime = DateTime.now();
  DateTime? _lastSingleTapUpTime;

  static const int _minEmitIntervalUs = 8000; // 125Hz immediate event-driven pacing
  final Stopwatch _emitClock = Stopwatch()..start();
  int _lastEmitUs = -_minEmitIntervalUs;
  int _lastScrollEmitUs = 0;

  Timer? _coalesceTimer;
  Timer? _inertiaTimer;
  Timer? _hudTimer;
  Timer? _longPressDragTimer;
  String? _hudLabel;
  static const int _longPressDragMs = 520;

  double _pendingMoveX = 0;
  double _pendingMoveY = 0;
  double _pendingScrollX = 0;
  double _pendingScrollY = 0;
  double _scrollRemX = 0;
  double _scrollRemY = 0;

  // Inertial scroll
  double _inertiaVx = 0;
  double _inertiaVy = 0;
  double _lastScrollSampleX = 0;
  double _lastScrollSampleY = 0;

  // 2-finger pinch tracking
  double _initialPinchSpan = 0;
  double _lastPinchStepSpan = 0;

  // 3-finger swipe & 4-finger spread tracking
  double _threeAccumX = 0;
  double _threeAccumY = 0;
  double _initialFourSpread = 0;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didUpdateWidget(covariant TouchpadPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isConnected && !widget.isConnected) {
      _cancelLongPressDrag();
      _coalesceTimer?.cancel();
      _coalesceTimer = null;
      _stopInertia();
      if (_mode == _PadMode.dragging) {
        widget.onButton(MouseButtonKind.left, MouseButtonAction.up);
      }
      _pointers.clear();
      _pointerStarts.clear();
      _ignoredPalmPointers.clear();
      _pendingMoveX = _pendingMoveY = _pendingScrollX = _pendingScrollY = 0;
      _lastScrollSampleX = _lastScrollSampleY = 0;
      _setMode(_PadMode.idle);
    }
  }

  @override
  void dispose() {
    _coalesceTimer?.cancel();
    _inertiaTimer?.cancel();
    _hudTimer?.cancel();
    _longPressDragTimer?.cancel();
    if (_mode == _PadMode.dragging) {
      widget.onButton(MouseButtonKind.left, MouseButtonAction.up);
    }
    super.dispose();
  }

  void _stopInertia() {
    _inertiaTimer?.cancel();
    _inertiaTimer = null;
    _inertiaVx = 0;
    _inertiaVy = 0;
  }

  void _startInertia() {
    _inertiaTimer?.cancel();
    _inertiaTimer = Timer.periodic(
      const Duration(milliseconds: 16),
      (_) {
        if (!mounted || _pointers.isNotEmpty) {
          _stopInertia();
          return;
        }
        if (_inertiaVx.abs() <= 0.35 && _inertiaVy.abs() <= 0.35) {
          _stopInertia();
          return;
        }
        _emitScroll(_inertiaVx, _inertiaVy);
        _inertiaVx *= 0.84;
        _inertiaVy *= 0.84;
        if (_inertiaVx.abs() <= 0.35) _inertiaVx = 0;
        if (_inertiaVy.abs() <= 0.35) _inertiaVy = 0;
        if (_inertiaVx == 0 && _inertiaVy == 0) {
          _stopInertia();
        }
      },
    );
  }

  void _scheduleFlush() {
    final elapsed = _emitClock.elapsedMicroseconds - _lastEmitUs;
    if (elapsed >= _minEmitIntervalUs) {
      _coalesceTimer?.cancel();
      _coalesceTimer = null;
      _flushPending();
    } else {
      _coalesceTimer ??= Timer(
        Duration(microseconds: _minEmitIntervalUs - elapsed),
        () {
          _coalesceTimer = null;
          _flushPending();
        },
      );
    }
  }

  void _flushPending() {
    var emitted = false;
    if (_pendingMoveX != 0 || _pendingMoveY != 0) {
      final (dx, dy) = _accel.transform(
        _pendingMoveX,
        _pendingMoveY,
        widget.sensitivity,
      );
      _pendingMoveX = 0;
      _pendingMoveY = 0;
      if (dx != 0 || dy != 0) {
        widget.onMove(dx, dy);
        emitted = true;
      }
    }

    if (_pendingScrollX != 0 || _pendingScrollY != 0) {
      _lastScrollSampleX = _pendingScrollX;
      _lastScrollSampleY = _pendingScrollY;
      _lastScrollEmitUs = _emitClock.elapsedMicroseconds;
      _emitScroll(_pendingScrollX, _pendingScrollY);
      _pendingScrollX = 0;
      _pendingScrollY = 0;
      emitted = true;
    }

    if (emitted) {
      _lastEmitUs = _emitClock.elapsedMicroseconds;
    }
  }

  void _cancelLongPressDrag() {
    _longPressDragTimer?.cancel();
    _longPressDragTimer = null;
  }

  void _showHud(String label) {
    _hudTimer?.cancel();
    if (mounted) {
      setState(() => _hudLabel = label);
    }
    _hudTimer = Timer(const Duration(milliseconds: 850), () {
      if (mounted && _mode != _PadMode.dragging) {
        setState(() => _hudLabel = null);
      }
    });
  }

  void _onTick() {
    _coalesceTimer?.cancel();
    _coalesceTimer = null;
    _flushPending();
  }

  void _emitScroll(double rawDx, double rawDy) {
    final sign = widget.naturalScroll ? 1.0 : -1.0;
    final sx = rawDx * 2.2 * sign + _scrollRemX;
    final sy = rawDy * 2.2 * sign + _scrollRemY;
    final outX = sx.truncate();
    final outY = sy.truncate();
    _scrollRemX = sx - outX;
    _scrollRemY = sy - outY;
    if (outX != 0 || outY != 0) {
      widget.onScroll(outX, outY);
    }
  }

  double _currentTwoFingerSpan() {
    if (_pointers.length < 2) return 0;
    final pts = _pointers.values.toList(growable: false);
    return (pts[0] - pts[1]).distance;
  }

  double _currentMultiSpread() {
    if (_pointers.isEmpty) return 0;
    double cx = 0, cy = 0;
    for (final p in _pointers.values) {
      cx += p.dx;
      cy += p.dy;
    }
    cx /= _pointers.length;
    cy /= _pointers.length;
    final center = Offset(cx, cy);
    double sum = 0;
    for (final p in _pointers.values) {
      sum += (p - center).distance;
    }
    return sum / _pointers.length;
  }

  void _setMode(_PadMode next) {
    final wasDrag = _mode == _PadMode.dragging;
    final nowDrag = next == _PadMode.dragging;
    _mode = next;
    if (wasDrag != nowDrag && mounted) {
      setState(() {
        if (nowDrag) {
          _hudLabel = '拖拽锁定';
        } else if (_hudLabel == '拖拽锁定') {
          _hudLabel = null;
        }
      });
    }
  }

  bool _isPalmEdgeTouch(Offset pos) {
    if (_padSize == Size.zero) return false;
    final nearLeft = pos.dx < _palmEdgeHorizontal;
    final nearRight = pos.dx > _padSize.width - _palmEdgeHorizontal;
    final nearBottom = pos.dy > _padSize.height - _palmEdgeBottom;
    return nearLeft || nearRight || nearBottom;
  }

  void _onPointerDown(PointerDownEvent e) {
    if (!widget.isConnected) return;
    // Palm rejection: only ignore extreme-edge accidental grip on the first touch,
    // never drop the 2nd/3rd/4th finger of an active multi-finger gesture.
    if (_pointers.isEmpty && _isPalmEdgeTouch(e.localPosition)) {
      _ignoredPalmPointers.add(e.pointer);
      return;
    }

    _stopInertia();

    _pointers[e.pointer] = e.localPosition;
    _pointerStarts[e.pointer] = e.localPosition;

    final count = _pointers.length;
    if (count > _maxFingersInCycle) {
      _maxFingersInCycle = count;
    }

    if (count == 1) {
      _accel.reset();
      _cycleStartTime = DateTime.now();
      _maxDistInCycle = 0;
      _twoTapEligible = false;
      _lastScrollSampleX = 0;
      _lastScrollSampleY = 0;

      final sinceLastTap = _lastSingleTapUpTime == null
          ? 9999
          : DateTime.now().difference(_lastSingleTapUpTime!).inMilliseconds;
      // Keep single/double taps cleanly separated from drag: double-tap sends doubleClick
      // if stationary, or cleanly moves the cursor if dragged; only an intentional
      // stationary long-press (520ms) enters drag lock, avoiding accidental file drags.
      if (sinceLastTap <= _doubleTapWindowMs) {
        _cancelLongPressDrag();
        _setMode(_PadMode.dragMaybe);
      } else {
        _setMode(_PadMode.oneFinger);
        _cancelLongPressDrag();
        _longPressDragTimer = Timer(
          const Duration(milliseconds: _longPressDragMs),
          () {
            if (!mounted) return;
            if (_pointers.length == 1 &&
                _mode == _PadMode.oneFinger &&
                _maxDistInCycle < _oneMoveStartDist) {
              HapticFeedback.mediumImpact();
              widget.onButton(MouseButtonKind.left, MouseButtonAction.down);
              _setMode(_PadMode.dragging);
            }
          },
        );
      }
    } else if (count == 2) {
      _cancelLongPressDrag();
      final wasMovingOrDragging =
          _mode == _PadMode.oneMove || _mode == _PadMode.dragging;
      if (_mode == _PadMode.dragging) {
        widget.onButton(MouseButtonKind.left, MouseButtonAction.up);
      }
      _scrollRemX = 0;
      _scrollRemY = 0;
      _lastScrollSampleX = 0;
      _lastScrollSampleY = 0;
      _initialPinchSpan = _currentTwoFingerSpan();
      _lastPinchStepSpan = _initialPinchSpan;

      final chordDeltaMs = DateTime.now()
          .difference(_cycleStartTime)
          .inMilliseconds;
      // Right-click requires simultaneous 2-finger landing (<120ms), reasonable finger spacing,
      // and not interrupting an active 1-finger cursor drag/move.
      _twoTapEligible =
          !wasMovingOrDragging &&
          chordDeltaMs <= _twoTapChordWindowMs &&
          _initialPinchSpan <= _twoTapMaxSpan;

      _setMode(_PadMode.twoFinger);
    } else if (count == 3) {
      _twoTapEligible = false;
      if (_mode == _PadMode.dragging) {
        widget.onButton(MouseButtonKind.left, MouseButtonAction.up);
      }
      _threeAccumX = 0;
      _threeAccumY = 0;
      _setMode(_PadMode.threeFinger);
    } else if (count >= 4) {
      _twoTapEligible = false;
      _initialFourSpread = _currentMultiSpread();
      _setMode(_PadMode.fourFinger);
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (_ignoredPalmPointers.contains(e.pointer)) return;
    final prev = _pointers[e.pointer];
    if (prev == null) return;
    _pointers[e.pointer] = e.localPosition;

    final delta = e.localPosition - prev;
    final start = _pointerStarts[e.pointer] ?? e.localPosition;
    final dist = (e.localPosition - start).distance;
    if (dist > _maxDistInCycle) {
      _maxDistInCycle = dist;
    }

    final count = _pointers.length;

    if (count == 1) {
      switch (_mode) {
        case _PadMode.oneFinger:
          if (dist >= _oneMoveStartDist) {
            _cancelLongPressDrag();
            _setMode(_PadMode.oneMove);
            _pendingMoveX += delta.dx;
            _pendingMoveY += delta.dy;
            _onTick();
          }
          break;
        case _PadMode.oneMove:
          _pendingMoveX += delta.dx;
          _pendingMoveY += delta.dy;
          _scheduleFlush();
          break;
        case _PadMode.dragMaybe:
          if (dist >= _dragStartDist) {
            // Moving after a quick tap cleanly moves the cursor instead of accidentally dragging files
            _setMode(_PadMode.oneMove);
            _pendingMoveX += delta.dx;
            _pendingMoveY += delta.dy;
            _onTick();
          }
          break;
        case _PadMode.dragging:
          _pendingMoveX += delta.dx;
          _pendingMoveY += delta.dy;
          _scheduleFlush();
          break;
        default:
          break;
      }
    } else if (_mode == _PadMode.threeFinger ||
        _mode == _PadMode.threeTriggered) {
      // Once in 3-finger mode, keep tracking even if 1 finger lifts slightly early mid-swipe
      if (_mode == _PadMode.threeFinger && count >= 2) {
        _threeAccumX += delta.dx / count;
        _threeAccumY += delta.dy / count;

        final horizHit =
            _threeAccumX.abs() >= _threeHorizontalThreshold &&
            _threeAccumX.abs() >= _threeAccumY.abs() * 0.85;
        final vertHit =
            _threeAccumY.abs() >= _threeSwipeThreshold &&
            _threeAccumY.abs() > _threeAccumX.abs();

        if (horizHit || vertHit) {
          _setMode(_PadMode.threeTriggered);
          if (vertHit) {
            if (_threeAccumY < 0) {
              widget.onGestureAction('__gesture_mission_control');
              _showHud('调度中心');
            } else {
              widget.onGestureAction('__gesture_app_expose');
              _showHud('应用窗口');
            }
          } else {
            if (_threeAccumX < 0) {
              widget.onGestureAction('__gesture_space_right');
              _showHud('下一桌面 →');
            } else {
              widget.onGestureAction('__gesture_space_left');
              _showHud('← 上一桌面');
            }
          }
        }
      }
    } else if (count == 2) {
      final span = _currentTwoFingerSpan();
      final spanDelta = span - _initialPinchSpan;
      final elapsedTwo = DateTime.now()
          .difference(_cycleStartTime)
          .inMilliseconds;

      if (_mode == _PadMode.twoFinger) {
        if (spanDelta.abs() >= _pinchThreshold) {
          _setMode(_PadMode.twoPinch);
          _lastPinchStepSpan = _initialPinchSpan;
        } else if ((elapsedTwo >= _twoScrollGraceMs &&
                _maxDistInCycle >= _twoScrollStartDist) ||
            _maxDistInCycle >= 14.0) {
          // 55ms grace period prevents accidental scroll before the 3rd finger lands
          _setMode(_PadMode.twoScroll);
        }
      }

      if (_mode == _PadMode.twoPinch) {
        final step = span - _lastPinchStepSpan;
        if (step >= 28.0) {
          _lastPinchStepSpan = span;
          HapticFeedback.selectionClick();
          widget.onGestureAction('__gesture_zoom_in');
          _showHud('放大');
        } else if (step <= -28.0) {
          _lastPinchStepSpan = span;
          HapticFeedback.selectionClick();
          widget.onGestureAction('__gesture_zoom_out');
          _showHud('缩小');
        }
      } else if (_mode == _PadMode.twoScroll) {
        _pendingScrollX += delta.dx * 0.5;
        _pendingScrollY += delta.dy * 0.5;
        _scheduleFlush();
      }
    } else if (count >= 4 && _mode == _PadMode.fourFinger) {
      final spreadDelta = _currentMultiSpread() - _initialFourSpread;
      if (spreadDelta >= _fourSpreadThreshold) {
        _setMode(_PadMode.fourTriggered);
        HapticFeedback.heavyImpact();
        widget.onGestureAction('__gesture_show_desktop');
        _showHud('显示桌面');
      } else if (spreadDelta <= -_fourSpreadThreshold) {
        _setMode(_PadMode.fourTriggered);
        HapticFeedback.heavyImpact();
        widget.onGestureAction('__gesture_spotlight');
        _showHud('聚焦搜索');
      }
    }
  }

  void _onPointerUpOrCancel(PointerEvent e) {
    if (_ignoredPalmPointers.remove(e.pointer)) return;
    if (!_pointers.containsKey(e.pointer)) return;
    if (e is PointerCancelEvent) {
      _cancelLongPressDrag();
      if (_mode == _PadMode.dragging) {
        widget.onButton(MouseButtonKind.left, MouseButtonAction.up);
      }
      _lastSingleTapUpTime = null;
      _pointerStarts.clear();
      _pointers.clear();
      _maxFingersInCycle = 0;
      _pendingMoveX = _pendingMoveY = _pendingScrollX = _pendingScrollY = 0;
      _coalesceTimer?.cancel();
      _coalesceTimer = null;
      _stopInertia();
      _setMode(_PadMode.idle);
      return;
    }
    _pointerStarts.remove(e.pointer);
    _pointers.remove(e.pointer);

    if (_pointers.isNotEmpty) {
      return;
    }

    // Deliver the final delta before a drag release, even between ticks.
    _onTick();
    final elapsed = DateTime.now().difference(_cycleStartTime).inMilliseconds;

    switch (_mode) {
      case _PadMode.oneFinger:
        if (_maxFingersInCycle == 1 &&
            elapsed <= _tapMaxMs &&
            _maxDistInCycle <= _oneTapMaxDist) {
          HapticFeedback.lightImpact();
          widget.onButton(MouseButtonKind.left, MouseButtonAction.click);
          _lastSingleTapUpTime = DateTime.now();
        }
        break;

      case _PadMode.dragMaybe:
        if (_maxFingersInCycle == 1 &&
            elapsed <= _tapMaxMs &&
            _maxDistInCycle <= _oneTapMaxDist) {
          HapticFeedback.lightImpact();
          widget.onButton(MouseButtonKind.left, MouseButtonAction.doubleClick);
          _lastSingleTapUpTime = null;
        }
        break;

      case _PadMode.dragging:
        HapticFeedback.lightImpact();
        widget.onButton(MouseButtonKind.left, MouseButtonAction.up);
        _lastSingleTapUpTime = null;
        break;

      case _PadMode.twoFinger:
        if (_twoTapEligible &&
            _maxFingersInCycle == 2 &&
            elapsed <= _twoTapMaxMs &&
            _maxDistInCycle <= _twoTapMaxDist) {
          HapticFeedback.mediumImpact();
          widget.onButton(MouseButtonKind.right, MouseButtonAction.click);
          _lastSingleTapUpTime = null;
        }
        break;

      case _PadMode.twoScroll:
        final staleScroll =
            _emitClock.elapsedMicroseconds - _lastScrollEmitUs > 65000;
        if (!staleScroll &&
            (_lastScrollSampleX.abs() > 1.2 ||
                _lastScrollSampleY.abs() > 1.2)) {
          _inertiaVx = _lastScrollSampleX.clamp(-24.0, 24.0);
          _inertiaVy = _lastScrollSampleY.clamp(-24.0, 24.0);
          _startInertia();
        }
        break;

      case _PadMode.threeFinger:
        // 3-finger simultaneous tap -> macOS Look Up (Cmd+Ctrl+D)
        if (_maxFingersInCycle == 3 &&
            elapsed <= _twoTapMaxMs &&
            _maxDistInCycle <= _twoTapMaxDist) {
          HapticFeedback.mediumImpact();
          widget.onGestureAction('__gesture_lookup');
          _showHud('查询');
        }
        break;

      default:
        break;
    }

    _maxFingersInCycle = 0;
    _maxDistInCycle = 0;
    _twoTapEligible = false;
    _cancelLongPressDrag();
    _setMode(_PadMode.idle);
  }

  @override
  Widget build(BuildContext context) {
    final isDragging = _mode == _PadMode.dragging;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    const margin = 14.0;
    // Symmetrical Apple concentric corner radius (all 4 corners = 55 - 14 = 41pt on modern iPhone)
    final double cornerRadius = bottomInset >= 20 ? 41.0 : 20.0;
    final squircleShape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(cornerRadius),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        _padSize = constraints.biggest;
        return Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUpOrCancel,
          onPointerCancel: _onPointerUpOrCancel,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(margin, 0, margin, margin),
            child: Stack(
              children: [
                Positioned.fill(
                  child: RepaintBoundary(
                    child: ClipPath(
                      clipper: ShapeBorderClipper(shape: squircleShape),
                      child: CustomPaint(
                        foregroundPainter: _MacTrackpadChamferPainter(
                          shape: squircleShape,
                          isSilver:
                              LazyDeckColors.current.brightness ==
                              Brightness.light,
                          isDragging: isDragging,
                          dragColor: LazyDeckColors.orange,
                        ),
                        child: Container(
                          width: double.infinity,
                          height: double.infinity,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                LazyDeckColors.trackpadGlassTop,
                                LazyDeckColors.trackpadGlassBottom,
                              ],
                            ),
                          ),
                          child: Stack(
                            children: [
                              // Sub-micron chemically etched Force Touch glass: zero fake grain, dual optical sheen
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: const Alignment(-0.84, -1.0),
                                      end: const Alignment(0.84, 1.0),
                                      stops: const [0.0, 0.38, 0.72, 1.0],
                                      colors: [
                                        Colors.white.withValues(
                                          alpha:
                                              LazyDeckColors.glassSheenOpacity,
                                        ),
                                        Colors.white.withValues(
                                          alpha:
                                              LazyDeckColors
                                                      .current
                                                      .brightness ==
                                                  Brightness.light
                                              ? 0.08
                                              : 0.018,
                                        ),
                                        Colors.transparent,
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              // Broad top-left velvet glass diffuse highlight
                              Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: RadialGradient(
                                      center: const Alignment(-0.64, -0.90),
                                      radius: 1.1,
                                      colors: [
                                        Colors.white.withValues(
                                          alpha:
                                              LazyDeckColors
                                                      .current
                                                      .brightness ==
                                                  Brightness.light
                                              ? 0.10
                                              : 0.03,
                                        ),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              // Subtle 6pt recessed top inner lip shadow
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 8,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.black.withValues(
                                          alpha:
                                              LazyDeckColors.glassRecessOpacity,
                                        ),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (!widget.isConnected)
                                Center(
                                  child: Text(
                                    '未连接电脑',
                                    style: TextStyle(
                                      color: LazyDeckColors.textMuted,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // Transient macOS-style HUD pill on multi-finger gestures (outside glass RepaintBoundary)
                Positioned(
                  top: 14,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: AnimatedOpacity(
                      opacity: _hudLabel != null ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 150),
                      child: _hudLabel == null
                          ? const SizedBox.shrink()
                          : Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: LazyDeckColors.hudPillBg,
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: LazyDeckColors.borderStrong,
                                ),
                              ),
                              child: Text(
                                _hudLabel!,
                                style: TextStyle(
                                  color: LazyDeckColors.textPrimary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Paints the authentic MacBook CNC-milled Force Touch trackpad rim along an
/// Apple-style continuous squircle path (concentric with the iPhone display corners).
class _MacTrackpadChamferPainter extends CustomPainter {
  final ShapeBorder shape;
  final bool isSilver;
  final bool isDragging;
  final Color dragColor;

  const _MacTrackpadChamferPainter({
    required this.shape,
    required this.isSilver,
    required this.isDragging,
    required this.dragColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(0.75);
    final path = shape.getOuterPath(rect);

    if (isDragging) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = dragColor.withValues(alpha: 0.85);
      canvas.drawPath(path, paint);
      return;
    }

    final gradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0.0, 0.50, 0.86, 1.0],
      colors: isSilver
          ? const [
              Color(0x38000000), // 0.22 crisp micro CNC top lip on silver
              Color(0x19000000), // 0.099 subtle milled side wall
              Color(0x00FFFFFF), // clean transition
              Color(0x66FFFFFF), // 0.40 refined bottom light-catching chamfer
            ]
          : const [
              Color(0x52000000), // 0.32 subtle CNC top lip on space black
              Color(0x25000000), // 0.144 dark anodized side wall
              Color(0x00FFFFFF), // clean transition
              Color(0x12FFFFFF), // 0.07 quiet specular bottom chamfer
            ],
    );

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.15
      ..shader = gradient.createShader(rect);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _MacTrackpadChamferPainter oldDelegate) {
    return oldDelegate.isSilver != isSilver ||
        oldDelegate.isDragging != isDragging ||
        oldDelegate.shape != shape;
  }
}
