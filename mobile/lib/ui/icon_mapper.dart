import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

IconData mapCouchIcon(String name) {
  switch (name.trim().toLowerCase()) {
    case 'mic':
    case 'voice':
      return LucideIcons.mic;
    case 'github':
    case 'git':
      return LucideIcons.gitBranch;
    case 'globe':
    case 'web':
      return LucideIcons.globe;
    case 'book-open':
    case 'docs':
      return LucideIcons.bookOpen;
    case 'layers':
      return LucideIcons.layers;
    case 'arrow-left':
      return LucideIcons.arrowLeft;
    case 'arrow-right':
      return LucideIcons.arrowRight;
    case 'x':
    case 'close':
      return LucideIcons.x;
    case 'copy':
      return LucideIcons.copy;
    case 'clipboard':
    case 'paste':
      return LucideIcons.clipboard;
    case 'terminal':
      return LucideIcons.terminal;
    case 'play':
      return LucideIcons.play;
    case 'pause':
      return LucideIcons.pause;
    case 'volume-2':
    case 'vol-up':
      return LucideIcons.volume2;
    case 'volume-1':
    case 'vol-down':
      return LucideIcons.volume1;
    case 'volume-x':
    case 'mute':
      return LucideIcons.volumeX;
    case 'lock':
      return LucideIcons.lock;
    case 'code':
      return LucideIcons.code;
    case 'folder':
      return LucideIcons.folder;
    case 'search':
      return LucideIcons.search;
    case 'refresh':
      return LucideIcons.refreshCw;
    case 'settings':
      return LucideIcons.settings;
    default:
      return LucideIcons.zap;
  }
}
