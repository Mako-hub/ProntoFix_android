import 'package:flutter_test/flutter_test.dart';
import 'package:prontofix_android/models/contact.dart';

void main() {
  group('Contacts compatibility with ProntoFix Desktop v2 JSON', () {
    test('formatDeviceId groups 9-digit codes cleanly', () {
      expect(formatDeviceId('482910384'), '482 910 384');
      expect(formatDeviceId('482 910 384'), '482 910 384');
      expect(formatDeviceId('1234'), '1234');
    });

    test('sanitize strips invalid entries and deduplicates tags', () {
      expect(Contact.sanitize({'id': '123', 'alias': 'Bad'}), isNull);
      expect(Contact.sanitize({'id': '482910384', 'alias': '   '}), isNull);

      final clean = Contact.sanitize({
        'id': '482 910 384',
        'alias': '  PC Oficina  ',
        'deviceName': 'mako@cachyos',
        'os': 'LINUX',
        'tags': 'Oficina, Clientes, Oficina, Linux, A, B, C',
        'note': 'Equipo principal',
        'favorite': true,
      });

      expect(clean, isNotNull);
      expect(clean!.id, '482910384');
      expect(clean.alias, 'PC Oficina');
      expect(clean.os, 'linux');
      expect(clean.tags.length, 5);
      expect(clean.tags, containsAll(['Oficina', 'Clientes', 'Linux']));
      expect(clean.favorite, isTrue);
    });

    test('exportContactsPayload and parseImportedContactsDetailed round-trip', () {
      final list = [
        Contact(
          id: '482910384',
          alias: 'Workstation',
          deviceName: 'desktop-win',
          os: 'windows',
          tags: const ['Office'],
          note: 'Main PC',
          favorite: true,
          createdAt: 1700000000000,
        ),
        Contact(
          id: '918273645',
          alias: 'Pixel Phone',
          os: 'android',
          tags: const ['Mobile'],
          createdAt: 1700000001000,
        ),
      ];

      final exported = exportContactsPayload(list);
      expect(exported, contains('"app": "ProntoFix"'));
      expect(exported, contains('"version": 2'));

      final parsed = parseImportedContactsDetailed(exported);
      expect(parsed.total, 2);
      expect(parsed.invalid, 0);
      expect(parsed.contacts.length, 2);
      expect(parsed.contacts[0].id, '482910384');
      expect(parsed.contacts[1].os, 'android');
    });

    test('parseImportedContactsDetailed rejects foreign app payloads', () {
      expect(
        () => parseImportedContactsDetailed('{"app":"OtherApp","version":2,"contacts":[]}'),
        throwsFormatException,
      );
    });
  });
}
