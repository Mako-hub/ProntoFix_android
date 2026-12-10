import 'package:flutter_test/flutter_test.dart';
import 'package:prontofix_android/core/protocol_utils.dart';
import 'package:prontofix_android/core/translations.dart';

void main() {
  group('Protocol utilities', () {
    test('normalizeServerUrl adds https scheme and strips path', () {
      expect(
        normalizeServerUrl('prontofix.onrender.com/some/path'),
        'https://prontofix.onrender.com',
      );
      expect(
        normalizeServerUrl('http://192.168.1.50:3000/'),
        'http://192.168.1.50:3000',
      );
      expect(normalizeServerUrl('   '), '');
    });

    test('isLocalOrigin detects loopback hosts', () {
      expect(isLocalOrigin('http://localhost:3000'), isTrue);
      expect(isLocalOrigin('http://127.0.0.1:3000'), isTrue);
      expect(isLocalOrigin('https://prontofix.onrender.com'), isFalse);
    });

    test('computeVideoNormalizedCoords accounts for letterboxing', () {
      // 16:9 video inside 1000x1000 square box -> rendered 1000x562.5 centered vertically
      // offsetY = (1000 - 562.5) / 2 = 218.75
      final outsideTop = computeVideoNormalizedCoords(
        localX: 500,
        localY: 100,
        boxWidth: 1000,
        boxHeight: 1000,
        videoWidth: 1920,
        videoHeight: 1080,
      );
      expect(outsideTop, isNull);

      final center = computeVideoNormalizedCoords(
        localX: 500,
        localY: 500,
        boxWidth: 1000,
        boxHeight: 1000,
        videoWidth: 1920,
        videoHeight: 1080,
      );
      expect(center, isNotNull);
      expect(center!.x, closeTo(0.5, 0.001));
      expect(center.y, closeTo(0.5, 0.001));
    });

    test('translations cover ES, EN, DE, IT', () {
      for (final lang in AppTranslations.supportedLanguages) {
        final dict = AppTranslations.of(lang);
        expect(dict['connectBtn'], isNotEmpty);
        expect(dict['shareBtn'], isNotEmpty);
        expect(dict['settingsTitle'], isNotEmpty);
      }
      expect(AppTranslations.resolveLanguage('auto', 'de_CH'), 'de');
      expect(AppTranslations.resolveLanguage('auto', 'fr_FR'), 'es');
      expect(AppTranslations.resolveLanguage('it', 'en_US'), 'it');
    });
  });
}
