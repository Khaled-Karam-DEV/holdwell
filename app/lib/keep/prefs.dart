import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/clock.dart';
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

/// The last good answer about my keys, with the shop page needed to read it.
class SavedKeys {
  const SavedKeys({required this.page, required this.keys, required this.lost, required this.customer, required this.checkedAt});

  final ShopPage page;
  final List<Booking> keys;

  /// Keys of a sign-in this phone no longer has. The shop can't be asked about them any more.
  final List<Booking> lost;
  final String customer;

  /// On the shop's clock.
  final DateTime checkedAt;

  static const _version = 1;

  /// Far above a real copy, and small enough to read at start.
  static const _longest = 500000;

  /// Null for anything that isn't a whole copy: saved data can be old, cut off, or from someone else.
  static SavedKeys? read(String? raw) {
    if (raw == null || raw.isEmpty || raw.length > _longest) return null;
    List<Booking> list(Object? rows) => [for (final b in rows as List) Booking.of(b as Map<String, dynamic>)];
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (j['version'] != _version) return null;
      final page = ShopPage.of(j['page'] as Map<String, dynamic>);
      Clock(page.shop.timezone); // throws for a zone this app doesn't know
      return SavedKeys(
        page: page,
        keys: list(j['keys']),
        lost: list(j['lost']),
        customer: j['customer'] as String,
        checkedAt: instantOf(j['checkedAt']),
      );
    } catch (_) {
      return null;
    }
  }

  String write() => jsonEncode({
    'version': _version,
    'page': page.toJson(),
    'keys': [for (final b in keys) b.toJson()],
    'lost': [for (final b in lost) b.toJson()],
    'customer': customer,
    'checkedAt': checkedAt.toUtc().toIso8601String(),
  });
}

/// What the customer chose about reminders.
class RemindChoice {
  const RemindChoice({this.on = true, this.asked = false});
  final bool on;

  /// The question after the first key was shown.
  final bool asked;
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

  /// A broken copy reads as null.
  Future<SavedKeys?> readKeys();
  Future<void> saveKeys(SavedKeys keys);
  Future<void> clearKeys();

  Future<RemindChoice> readRemind();
  Future<void> saveRemind(RemindChoice choice);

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
  static const _keysKey = 'hw_keys';
  static const _remindKey = 'hw_remind';
  static const _askedKey = 'hw_remind_asked';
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
  Future<SavedKeys?> readKeys() async => SavedKeys.read((await _prefs()).getString(_keysKey));

  @override
  Future<void> saveKeys(SavedKeys keys) async => (await _prefs()).setString(_keysKey, keys.write());

  @override
  Future<void> clearKeys() async => (await _prefs()).remove(_keysKey);

  @override
  Future<RemindChoice> readRemind() async {
    final p = await _prefs();
    return RemindChoice(on: p.getBool(_remindKey) ?? true, asked: p.getBool(_askedKey) ?? false);
  }

  @override
  Future<void> saveRemind(RemindChoice choice) async {
    final p = await _prefs();
    await p.setBool(_remindKey, choice.on);
    await p.setBool(_askedKey, choice.asked);
  }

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
  RemindChoice _remind = const RemindChoice();

  /// As it lies on the phone, so a test can break it.
  String? savedKeys;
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
  Future<SavedKeys?> readKeys() async => SavedKeys.read(savedKeys);
  @override
  Future<void> saveKeys(SavedKeys keys) async => savedKeys = keys.write();
  @override
  Future<void> clearKeys() async => savedKeys = null;

  @override
  Future<RemindChoice> readRemind() async => _remind;
  @override
  Future<void> saveRemind(RemindChoice choice) async => _remind = choice;

  @override
  Future<int?> readClockOffsetMs() async => _offsetMs;
  @override
  Future<void> saveClockOffsetMs(int offsetMs) async => _offsetMs = offsetMs;

  @override
  Future<String?> readDemoJson() async => _demo;
  @override
  Future<void> saveDemoJson(String json) async => _demo = json;
}
