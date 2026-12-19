import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart' as lc;

import '../app/state.dart';
import '../app/theme.dart';
import '../transport/couchpad_client.dart';

class CouchStatusBar extends StatelessWidget {
  final CouchPadController controller;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenEditor;

  const CouchStatusBar({
    super.key,
    required this.controller,
    required this.onOpenSettings,
    required this.onOpenEditor,
  });

  @override
  Widget build(BuildContext context) {
    final (dotColor, subtitle) = switch (controller.status) {
      ConnectionStatus.connected => (
          CouchColors.appleGreen,
          controller.rttMs != null
              ? '${controller.activeChannel} · ${controller.rttMs} ms'
              : controller.activeChannel,
        ),
      ConnectionStatus.listening => (CouchColors.appleAmber, '等待连接'),
      ConnectionStatus.connecting ||
      ConnectionStatus.authenticating =>
        (CouchColors.appleBlue, '连接中'),
      ConnectionStatus.disconnected => (CouchColors.appleRed, '未连接'),
    };

    final osGlyph = controller.isMac ? '⌘' : '⊞';
    final displayHost =
        controller.hostName.isEmpty ? 'MacBook' : controller.hostName;

    return SizedBox(
      height: 40,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            // Device & connection pill (tap to switch saved Mac or pair)
            GestureDetector(
              onTap: () {
                HapticFeedback.selectionClick();
                onOpenSettings();
              },
              behavior: HitTestBehavior.opaque,
              child: Container(
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: CouchColors.statusPillBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: CouchColors.borderSubtle),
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
                    Text(
                      '$osGlyph $displayHost',
                      style: TextStyle(
                        color: CouchColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.1,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: CouchColors.textSecondary,
                        fontSize: 11,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const Spacer(),
            if (controller.groups.isNotEmpty) ...[
              _HeaderIconButton(
                icon: lc.LucideIcons.layoutGrid,
                tooltip: '编排快捷键',
                onTap: () {
                  HapticFeedback.selectionClick();
                  onOpenEditor();
                },
              ),
              const SizedBox(width: 8),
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
  final VoidCallback onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: CouchColors.statusPillBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: CouchColors.borderSubtle),
          ),
          child: Icon(icon, size: 14.5, color: CouchColors.textSecondary),
        ),
      ),
    );
  }
}
