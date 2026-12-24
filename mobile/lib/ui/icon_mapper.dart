import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// Looks up a built-in Lucide icon by name (case-insensitive). Returns null if not found.
IconData? mapLazyDeckIconOrNull(String name) {
  switch (name.trim().toLowerCase()) {
    // Voice & Audio
    case 'mic':
    case 'voice':
      return LucideIcons.mic;
    case 'mic-off':
      return LucideIcons.micOff;
    case 'waveform':
    case 'audio-lines':
      return LucideIcons.audioLines;
    case 'music':
      return LucideIcons.music;
    case 'headphones':
      return LucideIcons.headphones;
    case 'speaker':
      return LucideIcons.speaker;
    case 'play':
      return LucideIcons.play;
    case 'pause':
      return LucideIcons.pause;
    case 'skip-forward':
    case 'next':
      return LucideIcons.skipForward;
    case 'skip-back':
    case 'prev':
      return LucideIcons.skipBack;
    case 'volume-2':
    case 'vol-up':
      return LucideIcons.volume2;
    case 'volume-1':
    case 'vol-down':
      return LucideIcons.volume1;
    case 'volume-x':
    case 'mute':
      return LucideIcons.volumeX;

    // Window & Workspace
    case 'grid':
    case 'mission-control':
      return LucideIcons.layoutDashboard;
    case 'layout-grid':
      return LucideIcons.layoutGrid;
    case 'columns':
    case 'columns-2':
      return LucideIcons.columns2;
    case 'maximize':
    case 'fullscreen':
      return LucideIcons.maximize2;
    case 'minimize':
    case 'minimize-2':
      return LucideIcons.minimize2;
    case 'monitor':
    case 'desktop':
      return LucideIcons.monitor;
    case 'tv':
      return LucideIcons.tv;
    case 'cast':
      return LucideIcons.cast;
    case 'layers':
      return LucideIcons.layers;
    case 'panel-left':
    case 'sidebar':
      return LucideIcons.panelLeft;
    case 'panel-right':
      return LucideIcons.panelRight;
    case 'sidebar-close':
      return LucideIcons.sidebarClose;
    case 'move':
      return LucideIcons.move;
    case 'zoom-in':
      return LucideIcons.zoomIn;
    case 'zoom-out':
      return LucideIcons.zoomOut;

    // Dev, AI & Terminal
    case 'command':
    case 'cmd':
      return LucideIcons.command;
    case 'octagon-x':
    case 'stop':
    case 'interrupt':
      return LucideIcons.octagonX;
    case 'file-search':
    case 'quick-open':
      return LucideIcons.fileSearch;
    case 'square-terminal':
    case 'palette':
      return LucideIcons.squareTerminal;
    case 'terminal':
      return LucideIcons.terminal;
    case 'bug':
    case 'debug':
      return LucideIcons.bug;
    case 'github':
    case 'git':
      return LucideIcons.gitBranch;
    case 'code':
      return LucideIcons.code;
    case 'file-code':
      return LucideIcons.fileCode;
    case 'file-text':
      return LucideIcons.fileText;
    case 'sparkles':
    case 'ai':
      return LucideIcons.sparkles;
    case 'bot':
    case 'agent':
      return LucideIcons.bot;
    case 'brain':
      return LucideIcons.brain;
    case 'cpu':
      return LucideIcons.cpu;
    case 'database':
    case 'db':
      return LucideIcons.database;
    case 'server':
      return LucideIcons.server;
    case 'cloud':
      return LucideIcons.cloud;
    case 'wrench':
      return LucideIcons.wrench;
    case 'hammer':
    case 'build':
      return LucideIcons.hammer;
    case 'rocket':
    case 'deploy':
      return LucideIcons.rocket;
    case 'flame':
      return LucideIcons.flame;

    // Selection, Clipboard & Editing
    case 'text-select':
    case 'select-all':
      return LucideIcons.textSelect;
    case 'box-select':
      return LucideIcons.boxSelect;
    case 'square-dashed':
      return LucideIcons.squareDashed;
    case 'check-square':
      return LucideIcons.squareCheckBig;
    case 'check-check':
      return LucideIcons.checkCheck;
    case 'list-checks':
      return LucideIcons.listChecks;
    case 'check':
      return LucideIcons.check;
    case 'copy':
      return LucideIcons.copy;
    case 'clipboard':
    case 'paste':
      return LucideIcons.clipboard;
    case 'scissors':
    case 'cut':
      return LucideIcons.scissors;
    case 'save':
      return LucideIcons.save;
    case 'undo':
    case 'rotate-ccw':
      return LucideIcons.undo2;
    case 'redo':
    case 'rotate-cw':
      return LucideIcons.redo2;
    case 'trash':
    case 'trash-2':
      return LucideIcons.trash2;
    case 'archive':
      return LucideIcons.archive;
    case 'plus':
      return LucideIcons.plus;
    case 'x':
    case 'close':
      return LucideIcons.x;
    case 'ban':
      return LucideIcons.ban;
    case 'filter':
      return LucideIcons.filter;
    case 'sort-asc':
      return LucideIcons.sortAsc;

    // Navigation & Browser
    case 'globe':
    case 'web':
      return LucideIcons.globe;
    case 'compass':
      return LucideIcons.compass;
    case 'book-open':
    case 'docs':
      return LucideIcons.bookOpen;
    case 'bookmark':
      return LucideIcons.bookmark;
    case 'link':
      return LucideIcons.link;
    case 'external-link':
      return LucideIcons.externalLink;
    case 'home':
      return LucideIcons.home;
    case 'search':
      return LucideIcons.search;
    case 'refresh':
      return LucideIcons.refreshCw;
    case 'arrow-left':
      return LucideIcons.arrowLeft;
    case 'arrow-right':
      return LucideIcons.arrowRight;
    case 'arrow-up':
      return LucideIcons.arrowUp;
    case 'arrow-down':
      return LucideIcons.arrowDown;
    case 'chevron-left':
      return LucideIcons.chevronLeft;
    case 'chevron-right':
      return LucideIcons.chevronRight;
    case 'chevron-up':
      return LucideIcons.chevronUp;
    case 'chevron-down':
      return LucideIcons.chevronDown;
    case 'corner-down-left':
    case 'enter':
      return LucideIcons.cornerDownLeft;

    // Files, Media & Communication
    case 'folder':
      return LucideIcons.folder;
    case 'folder-open':
      return LucideIcons.folderOpen;
    case 'camera':
    case 'screenshot':
      return LucideIcons.camera;
    case 'image':
      return LucideIcons.image;
    case 'video':
      return LucideIcons.video;
    case 'download':
      return LucideIcons.download;
    case 'upload':
      return LucideIcons.upload;
    case 'share':
    case 'share-2':
      return LucideIcons.share2;
    case 'mail':
      return LucideIcons.mail;
    case 'message':
    case 'message-square':
    case 'chat':
      return LucideIcons.messageSquare;
    case 'send':
      return LucideIcons.send;
    case 'bell':
      return LucideIcons.bell;

    // Productivity, System & Security
    case 'calendar':
      return LucideIcons.calendar;
    case 'clock':
      return LucideIcons.clock;
    case 'timer':
      return LucideIcons.timer;
    case 'alarm':
    case 'alarm-clock':
      return LucideIcons.alarmClock;
    case 'star':
      return LucideIcons.star;
    case 'heart':
      return LucideIcons.heart;
    case 'flag':
      return LucideIcons.flag;
    case 'tag':
      return LucideIcons.tag;
    case 'hash':
      return LucideIcons.hash;
    case 'map-pin':
      return LucideIcons.mapPin;
    case 'languages':
    case 'translate':
      return LucideIcons.languages;
    case 'printer':
      return LucideIcons.printer;
    case 'calculator':
      return LucideIcons.calculator;
    case 'user':
      return LucideIcons.user;
    case 'users':
      return LucideIcons.users;
    case 'eye':
      return LucideIcons.eye;
    case 'eye-off':
    case 'hide':
      return LucideIcons.eyeOff;
    case 'sun':
    case 'brightness':
      return LucideIcons.sun;
    case 'moon':
      return LucideIcons.moon;
    case 'lock':
      return LucideIcons.lock;
    case 'unlock':
      return LucideIcons.unlock;
    case 'key':
      return LucideIcons.key;
    case 'shield':
      return LucideIcons.shield;
    case 'wifi':
      return LucideIcons.wifi;
    case 'bluetooth':
      return LucideIcons.bluetooth;
    case 'power':
    case 'quit':
      return LucideIcons.power;
    case 'keyboard':
      return LucideIcons.keyboard;
    case 'sliders':
    case 'sliders-horizontal':
      return LucideIcons.slidersHorizontal;
    case 'settings':
      return LucideIcons.settings;
    case 'info':
      return LucideIcons.info;
    case 'zap':
      return LucideIcons.zap;
    default:
      return null;
  }
}

IconData mapLazyDeckIcon(String name) => mapLazyDeckIconOrNull(name) ?? LucideIcons.zap;

bool _looksLikeCustomGlyphOrEmoji(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return false;
  // Any non-ASCII rune (emoji including ZWJ sequences, CJK, Mac symbols like ⌘) or short 1-3 char badge
  final hasNonAscii = s.runes.any((r) => r > 0x7F);
  if (hasNonAscii) return s.runes.length <= 16;
  return s.length <= 3 && !s.contains('-') && !s.contains('_');
}

/// Renders either a built-in Lucide icon or a custom Emoji / short glyph directly
/// from config.yaml's `icon` field (e.g. `icon: "🚀"`, `icon: "🤖"`, `icon: "AI"`).
Widget buildLazyDeckIcon(String name, {required double size, Color? color}) {
  final trimmed = name.trim();
  final isUpperAsciiBadge = trimmed.isNotEmpty &&
      trimmed.length <= 3 &&
      trimmed == trimmed.toUpperCase() &&
      trimmed != trimmed.toLowerCase() &&
      trimmed.runes.every((r) => r <= 0x7F) &&
      !trimmed.contains('-') &&
      !trimmed.contains('_');
  final builtIn = isUpperAsciiBadge ? null : mapLazyDeckIconOrNull(trimmed);
  if (builtIn != null) {
    return Icon(builtIn, size: size, color: color);
  }
  if (_looksLikeCustomGlyphOrEmoji(trimmed)) {
    final isAsciiBadge = trimmed.runes.every((r) => r <= 0x7F);
    return SizedBox(
      height: size,
      child: Center(
        widthFactor: 1.0,
        child: Text(
          trimmed,
          maxLines: 1,
          style: TextStyle(
            fontSize: isAsciiBadge ? size * 0.72 : size * 0.92,
            height: 1.0,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ),
    );
  }
  return Icon(LucideIcons.zap, size: size, color: color);
}
