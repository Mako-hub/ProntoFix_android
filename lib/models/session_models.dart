import 'dart:typed_data';
import '../core/protocol_utils.dart';

enum SessionMode { home, host, viewer }

class AppPreferences {
  const AppPreferences({
    this.language = 'auto',
    this.qualityMode = 'ultra',
    this.audioEnabled = true,
    this.serverUrl = defaultSignalingServerUrl,
  });

  final String language;
  final String qualityMode;
  final bool audioEnabled;
  final String serverUrl;

  AppPreferences copyWith({
    String? language,
    String? qualityMode,
    bool? audioEnabled,
    String? serverUrl,
  }) {
    return AppPreferences(
      language: language ?? this.language,
      qualityMode: qualityMode ?? this.qualityMode,
      audioEnabled: audioEnabled ?? this.audioEnabled,
      serverUrl: serverUrl ?? this.serverUrl,
    );
  }

  Map<String, dynamic> toJson() => {
        'language': language,
        'qualityMode': qualityMode,
        'audioEnabled': audioEnabled,
        'serverUrl': serverUrl,
      };

  static AppPreferences fromJson(Map<String, dynamic> map) {
    final lang = map['language'];
    final quality = map['qualityMode'];
    final audio = map['audioEnabled'];
    final rawServer = map['serverUrl'];
    final normalizedServer = rawServer is String
        ? normalizeServerUrl(rawServer)
        : defaultSignalingServerUrl;

    return AppPreferences(
      language: (lang is String && ['auto', 'es', 'en', 'de', 'it'].contains(lang))
          ? lang
          : 'auto',
      qualityMode: (quality is String && ['ultra', 'balanced', 'fast'].contains(quality))
          ? quality
          : 'ultra',
      audioEnabled: audio is bool ? audio : true,
      serverUrl: normalizedServer.isEmpty ? defaultSignalingServerUrl : normalizedServer,
    );
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.sender,
    required this.text,
    required this.timestamp,
  });

  final String id;
  final String sender; // 'me' or 'peer'
  final String text;
  final int timestamp;
}

class FileTransferItem {
  const FileTransferItem({
    required this.id,
    required this.name,
    required this.mime,
    required this.size,
    required this.direction,
    required this.status,
    this.sent = 0,
    this.received = 0,
    this.bytes,
    this.savedPath,
  });

  final String id;
  final String name;
  final String mime;
  final int size;
  final String direction; // 'sent' or 'received'
  final String status; // 'sending', 'receiving', 'complete', 'error'
  final int sent;
  final int received;
  final Uint8List? bytes;
  final String? savedPath;

  double get progress {
    if (size <= 0) return 0;
    final done = direction == 'sent' ? sent : received;
    return (done / size).clamp(0.0, 1.0);
  }

  FileTransferItem copyWith({
    String? status,
    int? sent,
    int? received,
    Uint8List? bytes,
    String? savedPath,
  }) {
    return FileTransferItem(
      id: id,
      name: name,
      mime: mime,
      size: size,
      direction: direction,
      status: status ?? this.status,
      sent: sent ?? this.sent,
      received: received ?? this.received,
      bytes: bytes ?? this.bytes,
      savedPath: savedPath ?? this.savedPath,
    );
  }
}
