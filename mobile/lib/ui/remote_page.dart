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

  void _toggleEditMode() {
    setState(() => _editMode = !_editMode);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CouchColors.bgCanvas,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [CouchColors.chassisTop, CouchColors.chassisBottom],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) {
              return Column(
                children: [
                  CouchStatusBar(
                    controller: widget.controller,
                    onOpenSettings: _openSettings,
                    onOpenEditor: _toggleEditMode,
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
      ),
    );
  }
}
