import 'package:flutter/services.dart';

class DeviceIdentity {
  const DeviceIdentity({
    required this.deviceId,
    required this.publicKeySpki,
    required this.createdAt,
  });

  final String deviceId;
  final String publicKeySpki;
  final int createdAt;

  static DeviceIdentity? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['deviceId'];
    final pub = raw['publicKeySpki'];
    final created = raw['createdAt'];
    if (id is! String || pub is! String) return null;
    return DeviceIdentity(
      deviceId: id,
      publicKeySpki: pub,
      createdAt: created is int ? created : DateTime.now().millisecondsSinceEpoch,
    );
  }
}

class NativeRemoteInputStatus {
  const NativeRemoteInputStatus({
    required this.available,
    required this.enabled,
    required this.backend,
    this.reason = '',
  });

  final bool available;
  final bool enabled;
  final String backend;
  final String reason;

  static NativeRemoteInputStatus fromMap(Object? raw) {
    if (raw is! Map) {
      return const NativeRemoteInputStatus(
        available: false,
        enabled: false,
        backend: 'unsupported',
      );
    }
    return NativeRemoteInputStatus(
      available: raw['available'] == true,
      enabled: raw['enabled'] == true,
      backend: (raw['backend'] as String?) ?? 'unsupported',
      reason: (raw['reason'] as String?) ?? '',
    );
  }
}

class NativeBridge {
  NativeBridge._();

  static const MethodChannel _channel = MethodChannel('com.prontofix.android/native');
  static const EventChannel _remoteInputEvents =
      EventChannel('com.prontofix.android/remote_input_state');

  static Stream<NativeRemoteInputStatus> get remoteInputStateStream =>
      _remoteInputEvents
          .receiveBroadcastStream()
          .map(NativeRemoteInputStatus.fromMap);

  static Future<bool> isIdentityAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('identity.available') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<DeviceIdentity?> getOrCreateIdentity() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('identity.get');
      return DeviceIdentity.fromMap(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<DeviceIdentity?> regenerateIdentity() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('identity.regenerate');
      return DeviceIdentity.fromMap(raw);
    } catch (_) {
      return null;
    }
  }

  static Future<String?> signAuthChallenge(String nonce) async {
    try {
      return await _channel.invokeMethod<String>('identity.sign', {'nonce': nonce});
    } catch (_) {
      return null;
    }
  }

  static Future<bool> startScreenShareService() async {
    try {
      return await _channel.invokeMethod<bool>('screenShare.startService') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> stopScreenShareService() async {
    try {
      await _channel.invokeMethod<bool>('screenShare.stopService');
    } catch (_) {}
  }

  static Future<NativeRemoteInputStatus> getRemoteInputStatus() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('remoteInput.status');
      return NativeRemoteInputStatus.fromMap(raw);
    } catch (_) {
      return const NativeRemoteInputStatus(
        available: false,
        enabled: false,
        backend: 'unsupported',
      );
    }
  }

  static Future<Map<String, dynamic>> enableRemoteInput() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('remoteInput.enable');
      if (raw is Map) {
        return raw.map((k, v) => MapEntry(k.toString(), v));
      }
      return {'ok': false, 'error': 'UNSUPPORTED'};
    } catch (e) {
      return {'ok': false, 'error': e.toString()};
    }
  }

  static Future<void> disableRemoteInput() async {
    try {
      await _channel.invokeMethod<Object?>('remoteInput.disable');
    } catch (_) {}
  }

  static Future<void> injectRemoteInput(Map<String, dynamic> event) async {
    try {
      await _channel.invokeMethod<bool>('remoteInput.inject', event);
    } catch (_) {}
  }

  static Future<void> openAccessibilitySettings() async {
    try {
      await _channel.invokeMethod<bool>('remoteInput.openAccessibilitySettings');
    } catch (_) {}
  }

  static Future<String?> saveFileToDownloads({
    required String name,
    required String mime,
    required Uint8List bytes,
  }) async {
    try {
      return await _channel.invokeMethod<String>('file.saveToDownloads', {
        'name': name,
        'mime': mime,
        'bytes': bytes,
      });
    } catch (_) {
      return null;
    }
  }

  static Future<Map<String, String>?> consumeInitialDeepLink() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('deepLink.consume');
      if (raw == null) return null;
      return raw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
    } catch (_) {
      return null;
    }
  }

  static void setDeepLinkHandler(void Function(Map<String, String> link) handler) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink' && call.arguments is Map) {
        final raw = call.arguments as Map;
        final map = raw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
        handler(map);
      }
    });
  }
}
