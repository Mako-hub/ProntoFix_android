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
