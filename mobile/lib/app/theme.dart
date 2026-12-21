import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

enum LazyDeckFinish { system, spaceBlack, silver }

LazyDeckFinish resolveLazyDeckFinish(LazyDeckFinish finish) {
  if (finish != LazyDeckFinish.system) return finish;
  final b = WidgetsBinding.instance.platformDispatcher.platformBrightness;
  return b == Brightness.light ? LazyDeckFinish.silver : LazyDeckFinish.spaceBlack;
}

/// Hardware finish color palette (Space Black & Classic Silver MacBook Pro).
class LazyDeckPalette {
  final Brightness brightness;
  final Color bgCanvas;
  final Color chassisTop;
  final Color chassisBottom;
  final Color bgPanel;

  final Color keycapWell;
  final Color keycapTop;
  final Color keycapBottom;
  final Color keycapHeroTop;
  final Color keycapHeroBottom;
  final Color keycapRimTop;
  final Color keycapPressed;
  final Color keycapHighlight;

  final Color trackpadGlassTop;
  final Color trackpadGlassBottom;
  final Color trackpadGlass;
  final Color trackpadChamfer;
  final double glassSheenOpacity;
  final double glassRecessOpacity;

  final Color borderSubtle;
  final Color borderStrong;
  final Color borderOnKeycap;

  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color onKeycap;

  final Color statusPillBg;
  final Color hudPillBg;
  final Color tabActiveBg;
  final Color toolbarChipBg;
  final Color editSlotBg;
  final Color editSlotBorder;
  final Color removeBadgeBg;
  final Color splitHandleColor;

  final Color appleBlue;
  final Color appleGreen;
  final Color appleAmber;
  final Color appleRed;
  final Color orange;

  const LazyDeckPalette({
    required this.brightness,
    required this.bgCanvas,
    required this.chassisTop,
    required this.chassisBottom,
    required this.bgPanel,
    required this.keycapWell,
    required this.keycapTop,
    required this.keycapBottom,
    required this.keycapHeroTop,
    required this.keycapHeroBottom,
    required this.keycapRimTop,
    required this.keycapPressed,
    required this.keycapHighlight,
    required this.trackpadGlassTop,
    required this.trackpadGlassBottom,
    required this.trackpadGlass,
    required this.trackpadChamfer,
    required this.glassSheenOpacity,
    required this.glassRecessOpacity,
    required this.borderSubtle,
    required this.borderStrong,
    required this.borderOnKeycap,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.onKeycap,
    required this.statusPillBg,
    required this.hudPillBg,
    required this.tabActiveBg,
    required this.toolbarChipBg,
    required this.editSlotBg,
    required this.editSlotBorder,
    required this.removeBadgeBg,
    required this.splitHandleColor,
    required this.appleBlue,
    required this.appleGreen,
    required this.appleAmber,
    required this.appleRed,
    required this.orange,
  });

  static const LazyDeckPalette spaceBlack = LazyDeckPalette(
    brightness: Brightness.dark,
    bgCanvas: Color(0xFF1C1E20),
    chassisTop: Color(0xFF242628),
    chassisBottom: Color(0xFF1C1E20),
    bgPanel: Color(0xFF1B1C1F),
    keycapWell: Color(0xFF0B0B0D),
    keycapTop: Color(0xFF1A1B1D),
    keycapBottom: Color(0xFF161718),
    keycapHeroTop: Color(0xFF1E1F22),
    keycapHeroBottom: Color(0xFF191A1C),
    keycapRimTop: Color(0x1AFFFFFF),
    keycapPressed: Color(0xFF111213),
    keycapHighlight: Color(0x1AFFFFFF),
    trackpadGlassTop: Color(0xFF222426),
    trackpadGlassBottom: Color(0xFF1E2022),
    trackpadGlass: Color(0xFF202224),
    trackpadChamfer: Color(0x12FFFFFF),
    glassSheenOpacity: 0.045,
    glassRecessOpacity: 0.20,
    borderSubtle: Color(0x17FFFFFF),
    borderStrong: Color(0x26FFFFFF),
    borderOnKeycap: Color(0x12FFFFFF),
    textPrimary: Color(0xFFE8E9EC),
    textSecondary: Color(0xFF9A9CA1),
    textMuted: Color(0xFF6E7075),
    onKeycap: Color(0xFFE6E7EA),
    statusPillBg: Color(0xFF1B1C1F),
    hudPillBg: Color(0xD8242629),
    tabActiveBg: Color(0xFF2A2C2F),
    toolbarChipBg: Color(0xFF232528),
    editSlotBg: Color(0xFF0A0A0C),
    editSlotBorder: Color(0x1AFFFFFF),
    removeBadgeBg: Color(0xFF2A2C2F),
    splitHandleColor: Color(0x40FFFFFF),
    appleBlue: Color(0xFF0A84FF),
    appleGreen: Color(0xFF30D158),
    appleAmber: Color(0xFFFF9F0A),
    appleRed: Color(0xFFFF453A),
    orange: Color(0xFFFF6933),
  );

  static const LazyDeckPalette silver = LazyDeckPalette(
    brightness: Brightness.light,
    bgCanvas: Color(0xFFCBCED1),
    chassisTop: Color(0xFFDDE0E2),
    chassisBottom: Color(0xFFCBCED1),
    bgPanel: Color(0xFFE9EBED),
    keycapWell: Color(0xFF17181A),
    keycapTop: Color(0xFF1E1F21),
    keycapBottom: Color(0xFF191A1C),
    keycapHeroTop: Color(0xFF232427),
    keycapHeroBottom: Color(0xFF1D1E20),
    keycapRimTop: Color(0x24FFFFFF),
    keycapPressed: Color(0xFF131416),
    keycapHighlight: Color(0x24FFFFFF),
    trackpadGlassTop: Color(0xFFD6D9DC),
    trackpadGlassBottom: Color(0xFFCDD0D3),
    trackpadGlass: Color(0xFFD2D5D8),
    trackpadChamfer: Color(0x38000000),
    glassSheenOpacity: 0.22,
    glassRecessOpacity: 0.10,
    borderSubtle: Color(0x1A000000),
    borderStrong: Color(0x2E000000),
    borderOnKeycap: Color(0x1AFFFFFF),
    textPrimary: Color(0xFF1D1D1F),
    textSecondary: Color(0xFF6E6E73),
    textMuted: Color(0xFF8A8A8F),
    onKeycap: Color(0xFFECEEF0),
    statusPillBg: Color(0xFFF0F1F3),
    hudPillBg: Color(0xE6FFFFFF),
    tabActiveBg: Color(0xFFE2E4E7),
    toolbarChipBg: Color(0xFFE4E6E8),
    editSlotBg: Color(0xFF101113),
    editSlotBorder: Color(0x1EFFFFFF),
    removeBadgeBg: Color(0xFF27282B),
    splitHandleColor: Color(0x33000000),
    appleBlue: Color(0xFF007AFF),
    appleGreen: Color(0xFF34C759),
    appleAmber: Color(0xFFFF9500),
    appleRed: Color(0xFFFF3B30),
    orange: Color(0xFFFF6933),
  );
}

class LazyDeckColors {
  static LazyDeckPalette current = LazyDeckPalette.spaceBlack;

  static void applyFinish(LazyDeckFinish finish) {
    final resolved = resolveLazyDeckFinish(finish);
    current = resolved == LazyDeckFinish.silver
        ? LazyDeckPalette.silver
        : LazyDeckPalette.spaceBlack;
  }

  static Color get bgCanvas => current.bgCanvas;
  static Color get chassisTop => current.chassisTop;
  static Color get chassisBottom => current.chassisBottom;
  static Color get bgPanel => current.bgPanel;

  static Color get keycapWell => current.keycapWell;
  static Color get keycapTop => current.keycapTop;
  static Color get keycapBottom => current.keycapBottom;
  static Color get keycapHeroTop => current.keycapHeroTop;
  static Color get keycapHeroBottom => current.keycapHeroBottom;
  static Color get keycapRimTop => current.keycapRimTop;
  static Color get keycapPressed => current.keycapPressed;
  static Color get keycapHighlight => current.keycapHighlight;

  static Color get trackpadGlassTop => current.trackpadGlassTop;
  static Color get trackpadGlassBottom => current.trackpadGlassBottom;
  static Color get trackpadGlass => current.trackpadGlass;
  static Color get trackpadChamfer => current.trackpadChamfer;
  static double get glassSheenOpacity => current.glassSheenOpacity;
  static double get glassRecessOpacity => current.glassRecessOpacity;

  static Color get borderSubtle => current.borderSubtle;
  static Color get borderStrong => current.borderStrong;
  static Color get borderOnKeycap => current.borderOnKeycap;

  static Color get textPrimary => current.textPrimary;
  static Color get textSecondary => current.textSecondary;
  static Color get textMuted => current.textMuted;
  static Color get onKeycap => current.onKeycap;

  static Color get statusPillBg => current.statusPillBg;
  static Color get hudPillBg => current.hudPillBg;
  static Color get tabActiveBg => current.tabActiveBg;
  static Color get toolbarChipBg => current.toolbarChipBg;
  static Color get editSlotBg => current.editSlotBg;
  static Color get editSlotBorder => current.editSlotBorder;
  static Color get removeBadgeBg => current.removeBadgeBg;
  static Color get splitHandleColor => current.splitHandleColor;

  static Color get appleBlue => current.appleBlue;
  static Color get appleGreen => current.appleGreen;
  static Color get appleAmber => current.appleAmber;
  static Color get appleRed => current.appleRed;
  static Color get orange => current.orange;
}

ShadThemeData buildLazyDeckShadTheme(LazyDeckFinish finish) {
  final resolved = resolveLazyDeckFinish(finish);
  final p = resolved == LazyDeckFinish.silver
      ? LazyDeckPalette.silver
      : LazyDeckPalette.spaceBlack;

  if (resolved == LazyDeckFinish.silver) {
    return ShadThemeData(
      brightness: Brightness.light,
      colorScheme: ShadZincColorScheme.light(
        background: p.bgCanvas,
        card: p.bgPanel,
        foreground: p.textPrimary,
        cardForeground: p.textPrimary,
        primary: p.appleBlue,
        primaryForeground: const Color(0xFFFFFFFF),
        secondary: const Color(0xFFE1E2E4),
        secondaryForeground: p.textPrimary,
        border: const Color(0xFFD2D2D7),
        ring: p.appleBlue,
      ),
      radius: BorderRadius.circular(10),
    );
  }

  return ShadThemeData(
    brightness: Brightness.dark,
    colorScheme: ShadZincColorScheme.dark(
      background: p.bgCanvas,
      card: p.bgPanel,
      primary: p.appleBlue,
      primaryForeground: const Color(0xFFFFFFFF),
      secondary: const Color(0xFF222226),
      secondaryForeground: p.textPrimary,
      border: const Color(0xFF2C2C30),
      ring: p.appleBlue,
    ),
    radius: BorderRadius.circular(10),
  );
}
