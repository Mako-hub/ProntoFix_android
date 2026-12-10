import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/contact.dart';
import '../models/session_models.dart';

class StorageService {
  StorageService._();

  static const String _prefsKey = 'prontofix_preferences_v1';
  static const String _contactsKey = 'prontofix_contacts_v1';
  static const String _recentsKey = 'prontofix_recents_v1';
  static const String _trashKey = 'prontofix_contacts_trash_v1';

  static Future<AppPreferences> loadPreferences() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return const AppPreferences();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppPreferences.fromJson(decoded);
      }
    } catch (_) {}
    return const AppPreferences();
  }

  static Future<void> savePreferences(AppPreferences prefs) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_prefsKey, jsonEncode(prefs.toJson()));
    } catch (_) {}
  }

  static Future<List<Contact>> loadContacts() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_contactsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final seen = <String>{};
      final result = <Contact>[];
      for (final item in decoded) {
        final clean = Contact.sanitize(item);
        if (clean != null && seen.add(clean.id)) {
          result.add(clean);
        }
        if (result.length >= maxContacts) break;
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  static Future<List<Contact>> saveContacts(List<Contact> contacts) async {
    final trimmed = contacts.take(maxContacts).toList(growable: false);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _contactsKey,
      jsonEncode(trimmed.map((c) => c.toJson()).toList()),
    );
    return trimmed;
  }

  static Future<List<RecentEntry>> loadRecents() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_recentsKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final unique = <String, RecentEntry>{};
      for (final item in decoded) {
        final clean = RecentEntry.sanitize(item);
        if (clean != null) {
          unique[clean.id] = clean;
        }
        if (unique.length >= maxRecents) break;
      }
      return unique.values.toList(growable: false);
    } catch (_) {
      return [];
    }
  }

  static Future<List<RecentEntry>> saveRecents(List<RecentEntry> recents) async {
    final trimmed = recents.take(maxRecents).toList(growable: false);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _recentsKey,
      jsonEncode(trimmed.map((r) => r.toJson()).toList()),
    );
    return trimmed;
  }

  static Future<List<Contact>> loadTrash() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_trashKey);
      if (raw == null || raw.isEmpty) return [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final unique = <String, Contact>{};
      for (final item in decoded) {
        final clean = Contact.sanitize(item);
        if (clean != null) unique[clean.id] = clean;
        if (unique.length >= maxTrash) break;
      }
      return unique.values.toList(growable: false);
    } catch (_) {
      return [];
    }
  }

  static Future<List<Contact>> saveTrash(List<Contact> items) async {
    final trimmed = items.take(maxTrash).toList(growable: false);
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
      _trashKey,
      jsonEncode(trimmed.map((c) => c.toJson()).toList()),
    );
    return trimmed;
  }
}
