import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

enum CouchFinish { spaceBlack, silver }

/// Hardware finish color palette (Space Black & Classic Silver MacBook Pro).
class CouchPalette {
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

  const CouchPalette({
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

  static const CouchPalette spaceBlack = CouchPalette(
    brightness: Brightness.dark,
    bgCanvas: Color(0xFF121215),
    chassisTop: Color(0xFF1E1E24),
    chassisBottom: Color(0xFF121215),
    bgPanel: Color(0xFF19191F),
    keycapWell: Color(0xFF09090B),
    keycapTop: Color(0xFF35353E),
    keycapBottom: Color(0xFF222229),
    keycapHeroTop: Color(0xFF3F3F4B),
    keycapHeroBottom: Color(0xFF27272F),
    keycapRimTop: Color(0xFF575763),
    keycapPressed: Color(0xFF1B1B21),
    keycapHighlight: Color(0x38FFFFFF),
    trackpadGlassTop: Color(0xFF2A2A33),
    trackpadGlassBottom: Color(0xFF1C1C23),
    trackpadGlass: Color(0xFF23232B),
    trackpadChamfer: Color(0x26FFFFFF),
    glassSheenOpacity: 0.065,
    glassRecessOpacity: 0.36,
    borderSubtle: Color(0x18FFFFFF),
    borderStrong: Color(0x2EFFFFFF),
    borderOnKeycap: Color(0x18FFFFFF),
    textPrimary: Color(0xFFEBEBF0),
    textSecondary: Color(0xFF98989F),
    textMuted: Color(0xFF63636A),
    onKeycap: Color(0xFFEBEBF0),
    statusPillBg: Color(0xFF1A1A1E),
    hudPillBg: Color(0xD8242429),
    tabActiveBg: Color(0xFF2B2B30),
    toolbarChipBg: Color(0xFF232328),
    editSlotBg: Color(0xFF121216),
    editSlotBorder: Color(0x1EFFFFFF),
    removeBadgeBg: Color(0xFF2C2C32),
    splitHandleColor: Color(0x40FFFFFF),
    appleBlue: Color(0xFF0A84FF),
    appleGreen: Color(0xFF30D158),
    appleAmber: Color(0xFFFF9F0A),
    appleRed: Color(0xFFFF453A),
    orange: Color(0xFFFF6933),
  );

  static const CouchPalette silver = CouchPalette(
    brightness: Brightness.light,
    bgCanvas: Color(0xFFCECFD1),
    chassisTop: Color(0xFFE3E4E5),
    chassisBottom: Color(0xFFCECFD1),
    bgPanel: Color(0xFFE9EAEB),
    keycapWell: Color(0xFF141417),
    keycapTop: Color(0xFF343436),
    keycapBottom: Color(0xFF262628),
    keycapHeroTop: Color(0xFF3D3D40),
    keycapHeroBottom: Color(0xFF2C2C2E),
    keycapRimTop: Color(0xFF4E4E52),
    keycapPressed: Color(0xFF1A1A1C),
    keycapHighlight: Color(0x3DFFFFFF),
    trackpadGlassTop: Color(0xFFD8D9DB),
    trackpadGlassBottom: Color(0xFFC7C9CC),
    trackpadGlass: Color(0xFFD0D1D4),
    trackpadChamfer: Color(0x40000000),
    glassSheenOpacity: 0.42,
    glassRecessOpacity: 0.16,
    borderSubtle: Color(0x1A000000),
    borderStrong: Color(0x33000000),
    borderOnKeycap: Color(0x1FFFFFFF),
    textPrimary: Color(0xFF1D1D1F),
    textSecondary: Color(0xFF6E6E73),
    textMuted: Color(0xFF8A8A8F),
    onKeycap: Color(0xFFF5F5F7),
    statusPillBg: Color(0xFFF2F3F4),
    hudPillBg: Color(0xE6FFFFFF),
    tabActiveBg: Color(0xFFD9DADD),
    toolbarChipBg: Color(0xFFE1E2E4),
    editSlotBg: Color(0xFF1C1C20),
    editSlotBorder: Color(0x22FFFFFF),
    removeBadgeBg: Color(0xFF2A2A2E),
    splitHandleColor: Color(0x33000000),
    appleBlue: Color(0xFF007AFF),
    appleGreen: Color(0xFF34C759),
    appleAmber: Color(0xFFFF9500),
    appleRed: Color(0xFFFF3B30),
    orange: Color(0xFFFF6933),
  );
}

class CouchColors {
  static CouchPalette current = CouchPalette.spaceBlack;

  static void applyFinish(CouchFinish finish) {
    current = finish == CouchFinish.silver
        ? CouchPalette.silver
        : CouchPalette.spaceBlack;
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

ShadThemeData buildCouchShadTheme(CouchFinish finish) {
  final p = finish == CouchFinish.silver
      ? CouchPalette.silver
      : CouchPalette.spaceBlack;

  if (finish == CouchFinish.silver) {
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
