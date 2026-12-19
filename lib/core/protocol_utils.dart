import 'dart:math';

const String defaultSignalingServerUrl = String.fromEnvironment(
  'PRONTOFIX_SIGNALING_URL',
  defaultValue: 'https://prontofix.onrender.com',
);

final RegExp roomIdRegex = RegExp(r'^\d{9}$');

String normalizeServerUrl(String? raw) {
  final trimmed = (raw ?? '').trim();
  if (trimmed.isEmpty) return '';
  try {
    final withScheme = RegExp(r'^https?://', caseSensitive: false).hasMatch(trimmed)
        ? trimmed
        : 'https://$trimmed';
    final uri = Uri.parse(withScheme);
    if ((uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return '';
    }
    return uri.origin;
  } catch (_) {
    return '';
  }
}

bool isLocalOrigin(String origin) {
  try {
    final host = Uri.parse(origin).host.toLowerCase();
    return host == 'localhost' || host == '127.0.0.1' || host == '::1';
  } catch (_) {
    return true;
  }
}

String generateRandomDeviceId([Random? random]) {
  final rng = random ?? Random.secure();
  return (100000000 + rng.nextInt(900000000)).toString();
}

/// Maps a local tap position inside a letterboxed `BoxFit.contain` video stage
/// to normalized desktop coordinates `[0.0, 1.0]`. Returns `null` if outside
/// the rendered video frame.
({double x, double y})? computeVideoNormalizedCoords({
  required double localX,
  required double localY,
  required double boxWidth,
  required double boxHeight,
  required double videoWidth,
  required double videoHeight,
}) {
  if (boxWidth <= 0 || boxHeight <= 0 || videoWidth <= 0 || videoHeight <= 0) {
    return null;
  }
  final videoRatio = videoWidth / videoHeight;
  final boxRatio = boxWidth / boxHeight;

  final double renderWidth;
  final double renderHeight;
  final double offsetX;
  final double offsetY;

  if (boxRatio > videoRatio) {
    renderHeight = boxHeight;
    renderWidth = renderHeight * videoRatio;
    offsetX = (boxWidth - renderWidth) / 2;
    offsetY = 0;
  } else {
    renderWidth = boxWidth;
    renderHeight = renderWidth / videoRatio;
    offsetX = 0;
    offsetY = (boxHeight - renderHeight) / 2;
  }

  final x = (localX - offsetX) / renderWidth;
  final y = (localY - offsetY) / renderHeight;
  if (x < 0 || x > 1 || y < 0 || y > 1) return null;

  return (
    x: x.clamp(0.0, 1.0),
    y: y.clamp(0.0, 1.0),
  );
}

/// Parses a deep-link URI formatted as:
/// `prontofix://connect/<9-digit-id>?ticket=<ref>` or `prontofix://connect?id=<9-digit-id>&ticket=<ref>`
/// Returns `(roomId, ticket)` or `null` if invalid.
({String roomId, String ticket})? parseProntoFixUri(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final uri = Uri.parse(raw.trim());
    if (uri.scheme.toLowerCase() != 'prontofix') return null;
    if (uri.host.toLowerCase() != 'connect') return null;

    final pathSegment =
        uri.pathSegments.isNotEmpty ? uri.pathSegments.first : '';
    final rawId =
        pathSegment.isNotEmpty ? pathSegment : (uri.queryParameters['id'] ?? '');
    final digits = rawId.replaceAll(RegExp(r'\D'), '');
    if (digits.length != 9) return null;

    final rawTicket = (uri.queryParameters['ticket'] ?? '').trim();
    final safeTicket =
        RegExp(r'^[A-Za-z0-9_\-]{1,32}$').hasMatch(rawTicket) ? rawTicket : '';

    return (roomId: digits, ticket: safeTicket);
  } catch (_) {
    return null;
  }
}
