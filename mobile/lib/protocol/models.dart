class ActionItemModel {
  final String id;
  final String label;
  final String icon;
  final String accent;

  const ActionItemModel({
    required this.id,
    required this.label,
    required this.icon,
    required this.accent,
  });

  factory ActionItemModel.fromJson(Map<String, dynamic> json) {
    return ActionItemModel(
      id: json['id'] as String? ?? '',
      label: json['label'] as String? ?? '',
      icon: json['icon'] as String? ?? 'zap',
      accent: json['accent'] as String? ?? 'cyan',
    );
  }
}

class ActionGroupModel {
  final String id;
  final String name;
  final List<ActionItemModel> items;

  const ActionGroupModel({
    required this.id,
    required this.name,
    required this.items,
  });

  factory ActionGroupModel.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>? ?? const []);
    return ActionGroupModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(ActionItemModel.fromJson)
          .toList(growable: false),
    );
  }
}

class AudioInputDeviceModel {
  final String id;
  final String name;
  final bool isDefault;
  final bool available;
  final String state;

  const AudioInputDeviceModel({
    required this.id,
    required this.name,
    this.isDefault = false,
    this.available = false,
    this.state = 'unknown',
  });

  factory AudioInputDeviceModel.fromJson(Map<String, dynamic> json) {
    return AudioInputDeviceModel(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      isDefault: json['is_default'] as bool? ?? false,
      available: json['available'] as bool? ?? false,
      state: json['state'] as String? ?? 'unknown',
    );
  }
}

class ConfigSyncModel {
  final int version;
  final double defaultSensitivity;
  final bool naturalScroll;
  final List<ActionGroupModel> groups;
  final List<String> audioInputs;
  final List<AudioInputDeviceModel> audioInputDevices;

  const ConfigSyncModel({
    required this.version,
    required this.defaultSensitivity,
    required this.naturalScroll,
    required this.groups,
    this.audioInputs = const [],
    this.audioInputDevices = const [],
  });

  factory ConfigSyncModel.fromJson(Map<String, dynamic> json) {
    final rawGroups = (json['groups'] as List<dynamic>? ?? const []);
    final rawAudio = (json['audio_inputs'] as List<dynamic>? ?? const []);
    final rawAudioDevices =
        (json['audio_input_devices'] as List<dynamic>? ?? const []);
    return ConfigSyncModel(
      version: (json['version'] as num?)?.toInt() ?? 1,
      defaultSensitivity:
          (json['default_sensitivity'] as num?)?.toDouble() ?? 1.4,
      naturalScroll: json['natural_scroll'] as bool? ?? true,
      audioInputs: rawAudio.whereType<String>().toList(growable: false),
      audioInputDevices: rawAudioDevices
          .whereType<Map<String, dynamic>>()
          .map(AudioInputDeviceModel.fromJson)
          .toList(growable: false),
      groups: rawGroups
          .whereType<Map<String, dynamic>>()
          .map(ActionGroupModel.fromJson)
          .toList(growable: false),
    );
  }
}

class PairingInfo {
  final String host;
  final int port;
  final int usbPort;
  final String token;
  final String name;
  final String os;

  const PairingInfo({
    required this.host,
    required this.port,
    required this.usbPort,
    required this.token,
    this.name = '',
    this.os = 'macos',
  });

  factory PairingInfo.fromJson(Map<String, dynamic> json) {
    return PairingInfo(
      host: (json['host'] as String? ?? '').trim(),
      port: (json['port'] as num?)?.toInt() ?? 19420,
      usbPort: (json['usbPort'] as num?)?.toInt() ?? 19421,
      token: (json['token'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      os: (json['os'] as String? ?? 'macos').trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'host': host,
        'port': port,
        'usbPort': usbPort,
        'token': token,
        'name': name,
        'os': os,
      };
}
