import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/types.dart';

/// Saved before calling `hold_time` so a lost answer can replay the exact request ID.
class PendingHold {
  const PendingHold({
    required this.requestId,
    required this.serviceId,
    required this.personId,
    required this.start,
    required this.lang,
  });

  factory PendingHold.fromJson(Map<String, dynamic> j) => PendingHold(
    requestId: j['requestId'] as String,
    serviceId: j['serviceId'] as String,
    personId: j['personId'] as String,
    start: DateTime.fromMillisecondsSinceEpoch(j['startMs'] as int, isUtc: true),
    lang: Lang.values.byName(j['lang'] as String),
  );

  final String requestId;
  final String serviceId;
  final String personId;
  final DateTime start;
  final Lang lang;

  bool isFor(String? service, String person, DateTime at) =>
      serviceId == service && personId == person && start.isAtSameMomentAs(at);

  Map<String, dynamic> toJson() => {
    'requestId': requestId,
    'serviceId': serviceId,
    'personId': personId,
    'startMs': start.toUtc().millisecondsSinceEpoch,
    'lang': lang.name,
  };
}

/// Simple local key-value storage for non-sensitive customer preferences and recovery state.
abstract class KeepStore {
  Future<Lang?> readLang();
  Future<void> saveLang(Lang lang);

  Future<(String, String)> readContact();
  Future<void> saveContact(String name, String phone);
  Future<void> clearContact();

  Future<PendingHold?> readPendingHold();
  Future<void> savePendingHold(PendingHold hold);
  Future<void> clearPendingHold();

  Future<int?> readClockOffsetMs();
  Future<void> saveClockOffsetMs(int offsetMs);

  Future<String?> readDemoJson();
  Future<void> saveDemoJson(String json);
}

class PrefsKeepStore implements KeepStore {
  static const _langKey = 'hw_lang';
  static const _nameKey = 'hw_name';
  static const _phoneKey = 'hw_phone';
  static const _pendingKey = 'hw_pending_hold';
  static const _offsetKey = 'hw_clock_offset_ms';
  static const _demoKey = 'hw_demo_book';

  Future<SharedPreferences> _prefs() => SharedPreferences.getInstance();

  @override
  Future<Lang?> readLang() async {
    final code = (await _prefs()).getString(_langKey);
    for (final l in Lang.values) {
      if (l.name == code) return l;
    }
    return null;
  }

  @override
  Future<void> saveLang(Lang lang) async => (await _prefs()).setString(_langKey, lang.name);

  @override
  Future<(String, String)> readContact() async {
    final p = await _prefs();
    return (p.getString(_nameKey) ?? '', p.getString(_phoneKey) ?? '');
  }

  @override
  Future<void> saveContact(String name, String phone) async {
    final p = await _prefs();
    await p.setString(_nameKey, name);
    await p.setString(_phoneKey, phone);
  }

  @override
  Future<void> clearContact() async {
    final p = await _prefs();
    await p.remove(_nameKey);
    await p.remove(_phoneKey);
  }

  @override
  Future<PendingHold?> readPendingHold() async {
    final raw = (await _prefs()).getString(_pendingKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return PendingHold.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> savePendingHold(PendingHold hold) async =>
      (await _prefs()).setString(_pendingKey, jsonEncode(hold.toJson()));

  @override
  Future<void> clearPendingHold() async => (await _prefs()).remove(_pendingKey);

  @override
  Future<int?> readClockOffsetMs() async => (await _prefs()).getInt(_offsetKey);

  @override
  Future<void> saveClockOffsetMs(int offsetMs) async => (await _prefs()).setInt(_offsetKey, offsetMs);

  @override
  Future<String?> readDemoJson() async => (await _prefs()).getString(_demoKey);

  @override
  Future<void> saveDemoJson(String json) async => (await _prefs()).setString(_demoKey, json);
}

class MemoryKeepStore implements KeepStore {
  Lang? _lang;
  String _name = '';
  String _phone = '';
  PendingHold? _pending;
  int? _offsetMs;
  String? _demo;

  @override
  Future<Lang?> readLang() async => _lang;
  @override
  Future<void> saveLang(Lang lang) async => _lang = lang;

  @override
  Future<(String, String)> readContact() async => (_name, _phone);
  @override
  Future<void> saveContact(String name, String phone) async {
    _name = name;
    _phone = phone;
  }
  @override
  Future<void> clearContact() async {
    _name = '';
    _phone = '';
  }

  @override
  Future<PendingHold?> readPendingHold() async => _pending;
  @override
  Future<void> savePendingHold(PendingHold hold) async => _pending = hold;
  @override
  Future<void> clearPendingHold() async => _pending = null;

  @override
  Future<int?> readClockOffsetMs() async => _offsetMs;
  @override
  Future<void> saveClockOffsetMs(int offsetMs) async => _offsetMs = offsetMs;

  @override
  Future<String?> readDemoJson() async => _demo;
  @override
  Future<void> saveDemoJson(String json) async => _demo = json;
}
