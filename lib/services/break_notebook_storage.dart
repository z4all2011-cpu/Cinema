import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/break_game_models.dart';

/// تخزين محلي دائم لمدخلات "دفترنا" باستخدام SharedPreferences.
class BreakNotebookStorage {
  static const String storageKey = 'cinema_party_break_notebook_v1';
  static const int maxEntries = 200;

  final Future<SharedPreferences> Function() _prefsProvider;

  BreakNotebookStorage({Future<SharedPreferences> Function()? prefsProvider})
      : _prefsProvider = prefsProvider ?? SharedPreferences.getInstance;

  Future<List<BreakNotebookEntry>> loadEntries() async {
    final prefs = await _prefsProvider();
    final raw = prefs.getString(storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .whereType<Map<String, dynamic>>()
          .map(BreakNotebookEntry.fromJson)
          .where((e) => e.id.isNotEmpty && e.prompt.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static bool isSameContent(BreakNotebookEntry a, BreakNotebookEntry b) {
    return a.mode == b.mode &&
        a.prompt.trim() == b.prompt.trim() &&
        (a.myAnswer ?? '').trim() == (b.myAnswer ?? '').trim() &&
        (a.partnerAnswer ?? '').trim() == (b.partnerAnswer ?? '').trim();
  }

  Future<({List<BreakNotebookEntry> entries, bool wasDuplicate})> saveEntryIfUnique(
    BreakNotebookEntry entry,
  ) async {
    final existing = await loadEntries();
    if (existing.any((e) => e.id == entry.id || isSameContent(e, entry))) {
      return (entries: existing, wasDuplicate: true);
    }
    final updated = [entry, ...existing];
    final capped = updated.length > maxEntries ? updated.sublist(0, maxEntries) : updated;
    await _persist(capped);
    return (entries: capped, wasDuplicate: false);
  }

  Future<List<BreakNotebookEntry>> saveEntry(BreakNotebookEntry entry) async {
    final res = await saveEntryIfUnique(entry);
    return res.entries;
  }

  Future<List<BreakNotebookEntry>> deleteEntry(String id) async {
    final existing = await loadEntries();
    final updated = existing.where((e) => e.id != id).toList();
    await _persist(updated);
    return updated;
  }

  Future<void> clearAll() async {
    final prefs = await _prefsProvider();
    await prefs.remove(storageKey);
  }

  Future<void> _persist(List<BreakNotebookEntry> entries) async {
    final prefs = await _prefsProvider();
    final encoded = jsonEncode(entries.map((e) => e.toJson()).toList());
    await prefs.setString(storageKey, encoded);
  }
}
