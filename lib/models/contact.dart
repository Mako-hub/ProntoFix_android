import 'dart:convert';
import '../core/protocol_utils.dart';

const int maxContacts = 500;
const int maxRecents = 20;
const int maxTrash = 100;
const Set<String> validOperatingSystems = {'windows', 'linux', 'macos', 'android'};

String normalizeOs(Object? value) {
  if (value is! String) return '';
  final clean = value.trim().toLowerCase();
  return validOperatingSystems.contains(clean) ? clean : '';
}

String formatDeviceId(String? id) {
  final clean = (id ?? '').replaceAll(RegExp(r'\D'), '');
  if (clean.length != 9) return id ?? '';
  return '${clean.substring(0, 3)} ${clean.substring(3, 6)} ${clean.substring(6, 9)}';
}

class Contact {
  const Contact({
    required this.id,
    required this.alias,
    this.deviceName = '',
    this.os = '',
    this.tags = const [],
    this.note = '',
    this.favorite = false,
    this.lastConnected,
    required this.createdAt,
    this.deletedAt,
  });

  final String id;
  final String alias;
  final String deviceName;
  final String os;
  final List<String> tags;
  final String note;
  final bool favorite;
  final int? lastConnected;
  final int createdAt;
  final int? deletedAt;

  Contact copyWith({
    String? id,
    String? alias,
    String? deviceName,
    String? os,
    List<String>? tags,
    String? note,
    bool? favorite,
    int? lastConnected,
    bool clearLastConnected = false,
    int? createdAt,
    int? deletedAt,
    bool clearDeletedAt = false,
  }) {
    return Contact(
      id: id ?? this.id,
      alias: alias ?? this.alias,
      deviceName: deviceName ?? this.deviceName,
      os: os ?? this.os,
      tags: tags ?? this.tags,
      note: note ?? this.note,
      favorite: favorite ?? this.favorite,
      lastConnected: clearLastConnected ? null : (lastConnected ?? this.lastConnected),
      createdAt: createdAt ?? this.createdAt,
      deletedAt: clearDeletedAt ? null : (deletedAt ?? this.deletedAt),
    );
  }

  Map<String, dynamic> toJson({bool includeDeletedAt = true}) => {
        'id': id,
        'alias': alias,
        'deviceName': deviceName,
        'os': os,
        'tags': tags,
        'note': note,
        'favorite': favorite,
        'lastConnected': lastConnected,
        'createdAt': createdAt,
        if (includeDeletedAt) 'deletedAt': deletedAt,
      };

  static Contact? sanitize(Object? raw) {
    if (raw is! Map) return null;
    final rawId = raw['id'];
    final id = rawId is String ? rawId.replaceAll(RegExp(r'\s+'), '').trim() : '';
    if (!roomIdRegex.hasMatch(id)) return null;

    final rawAlias = raw['alias'];
    final alias = rawAlias is String ? _truncate(rawAlias.trim(), 50) : '';
    if (alias.isEmpty) return null;

    final tagSet = <String>{};
    final rawTags = raw['tags'];
    if (rawTags is List) {
      for (final item in rawTags) {
        if (item is String) {
          final clean = _truncate(item.trim(), 20);
          if (clean.isNotEmpty) tagSet.add(clean);
        }
        if (tagSet.length >= 5) break;
      }
    } else if (rawTags is String) {
      for (final part in rawTags.split(',')) {
        final clean = _truncate(part.trim(), 20);
        if (clean.isNotEmpty) tagSet.add(clean);
        if (tagSet.length >= 5) break;
      }
    }

    final note = raw['note'] is String ? _truncate((raw['note'] as String).trim(), 140) : '';
    final deviceName = raw['deviceName'] is String
        ? _truncate((raw['deviceName'] as String).trim(), 60)
        : '';
    final os = normalizeOs(raw['os']);
    final favorite = raw['favorite'] == true;
    final lastConnected = _finiteIntOrNull(raw['lastConnected']);
    final createdAt = _finiteIntOrNull(raw['createdAt']) ??
        DateTime.now().millisecondsSinceEpoch;
    final deletedAt = _finiteIntOrNull(raw['deletedAt']);

    return Contact(
      id: id,
      alias: alias,
      deviceName: deviceName,
      os: os,
      tags: tagSet.toList(growable: false),
      note: note,
      favorite: favorite,
      lastConnected: lastConnected,
      createdAt: createdAt,
      deletedAt: deletedAt,
    );
  }
}

class RecentEntry {
  const RecentEntry({
    required this.id,
    this.os = '',
    required this.lastConnected,
  });

  final String id;
  final String os;
  final int lastConnected;

  Map<String, dynamic> toJson() => {
        'id': id,
        'os': os,
        'lastConnected': lastConnected,
      };

  static RecentEntry? sanitize(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || !roomIdRegex.hasMatch(id)) return null;
    return RecentEntry(
      id: id,
      os: normalizeOs(raw['os']),
      lastConnected: _finiteIntOrNull(raw['lastConnected']) ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class OnlineStatus {
  const OnlineStatus({
    required this.online,
    this.os = '',
    this.requiresPassword = false,
  });

  final bool online;
  final String os;
  final bool requiresPassword;

  factory OnlineStatus.fromMap(Map<dynamic, dynamic> map) {
    return OnlineStatus(
      online: map['online'] == true,
      os: normalizeOs(map['os']),
      requiresPassword: map['requiresPassword'] == true,
    );
  }
}

class ImportedContactsResult {
  const ImportedContactsResult({
    required this.contacts,
    required this.total,
    required this.invalid,
  });

  final List<Contact> contacts;
  final int total;
  final int invalid;
}

String exportContactsPayload(List<Contact> contacts) {
  final payload = {
    'app': 'ProntoFix',
    'version': 2,
    'exportedAt': DateTime.now().toUtc().toIso8601String(),
    'contacts': contacts.map((c) => c.toJson(includeDeletedAt: false)).toList(),
  };
  return const JsonEncoder.withIndent('  ').convert(payload);
}

ImportedContactsResult parseImportedContactsDetailed(String jsonText) {
  if (jsonText.length > 512 * 1024) {
    throw const FormatException('Invalid file size');
  }
  final dynamic parsed = jsonDecode(jsonText);
  List<dynamic>? list;
  if (parsed is List) {
    list = parsed;
  } else if (parsed is Map) {
    final app = parsed['app'];
    if (app != null && app != 'ProntoFix') {
      throw const FormatException('Invalid application');
    }
    final version = parsed['version'];
    if (version != null && (version is! int || version < 1 || version > 2)) {
      throw const FormatException('Unsupported version');
    }
    if (parsed['contacts'] is List) {
      list = parsed['contacts'] as List<dynamic>;
    }
  }
  if (list == null) {
    throw const FormatException('Invalid contacts format');
  }

  final valid = <Contact>[];
  final seen = <String>{};
  var invalid = 0;
  for (final item in list) {
    final clean = Contact.sanitize(item);
    if (clean != null && seen.add(clean.id)) {
      valid.add(clean);
    } else {
      invalid += 1;
    }
  }
  return ImportedContactsResult(
    contacts: valid,
    total: list.length,
    invalid: invalid,
  );
}

String _truncate(String value, int maxLen) =>
    value.length <= maxLen ? value : value.substring(0, maxLen);

int? _finiteIntOrNull(Object? value) {
  if (value is int) return value;
  if (value is double && value.isFinite) return value.toInt();
  return null;
}
