import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lc;

import '../app/state.dart';
import '../app/theme.dart';
import '../transport/lazydeck_client.dart';

class LazyDeckStatusBar extends StatelessWidget {
  final LazyDeckController controller;
  final bool editMode;
  final bool keyboardActive;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenEditor;
  final VoidCallback onOpenTextInput;

  const LazyDeckStatusBar({
    super.key,
    required this.controller,
    this.editMode = false,
    this.keyboardActive = false,
    required this.onOpenSettings,
    required this.onOpenEditor,
    required this.onOpenTextInput,
  });

  @override
  Widget build(BuildContext context) {
    final dotColor = switch (controller.status) {
      ConnectionStatus.connected => LazyDeckColors.appleGreen,
      ConnectionStatus.listening => LazyDeckColors.appleAmber,
      ConnectionStatus.connecting ||
      ConnectionStatus.authenticating => LazyDeckColors.appleBlue,
      ConnectionStatus.disconnected => LazyDeckColors.appleRed,
    };

    final osGlyph = controller.isMac ? '⌘' : '⊞';
    final displayHost = controller.hostName.isEmpty
        ? 'MacBook'
        : controller.hostName;

    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            // Device & connection pill (tap to switch saved Mac or pair)
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onOpenSettings();
                  },
                  behavior: HitTestBehavior.opaque,
                  child: Container(
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: LazyDeckColors.statusPillBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: LazyDeckColors.borderSubtle),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6.5,
                          height: 6.5,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: dotColor.withValues(alpha: 0.6),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 7),
                        Flexible(
                          child: Text(
                            '$osGlyph $displayHost',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: LazyDeckColors.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        ValueListenableBuilder<int?>(
                          valueListenable: controller.rttNotifier,
                          builder: (_, rtt, _) {
                            final subtitle = switch (controller.status) {
                              ConnectionStatus.connected =>
                                rtt != null
                                    ? '${controller.activeChannelLabel} · $rtt ms'
                                    : controller.activeChannelLabel,
                              ConnectionStatus.listening =>
                                controller.statusDetail.contains('唤醒')
                                    ? '唤醒重连中'
                                    : '等待连接',
                              ConnectionStatus.connecting ||
                              ConnectionStatus.authenticating => '连接中',
                              ConnectionStatus.disconnected =>
                                controller.token.isEmpty ? '扫码配对' : '未连接',
                            };
                            return Text(
                              subtitle,
                              style: TextStyle(
                                color: LazyDeckColors.textSecondary,
                                fontSize: 11,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            if (controller.isConnected) ...[
              _HeaderIconButton(
                icon: lc.LucideIcons.keyboard,
                tooltip: '实时无线键盘',
                active: keyboardActive,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onOpenTextInput();
                },
              ),
              const SizedBox(width: 6),
            ],
            if (controller.groups.isNotEmpty) ...[
              _HeaderIconButton(
                icon: lc.LucideIcons.layoutGrid,
                tooltip: '编排快捷键',
                active: editMode,
                onTap: () {
                  HapticFeedback.selectionClick();
                  onOpenEditor();
                },
              ),
              const SizedBox(width: 6),
            ],
            _HeaderIconButton(
              icon: lc.LucideIcons.slidersHorizontal,
              tooltip: '设备与设置',
              onTap: () {
                HapticFeedback.selectionClick();
                onOpenSettings();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: active
                  ? LazyDeckColors.appleBlue.withValues(alpha: 0.18)
                  : LazyDeckColors.statusPillBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: active
                    ? LazyDeckColors.appleBlue.withValues(alpha: 0.75)
                    : LazyDeckColors.borderSubtle,
              ),
            ),
            child: Icon(
              icon,
              size: 14.5,
              color: active ? LazyDeckColors.appleBlue : LazyDeckColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}
