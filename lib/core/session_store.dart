import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Everything the device remembers, in Android encrypted storage.
/// Loaded once at start so the router can read it synchronously.
class SessionStore {
  SessionStore([FlutterSecureStorage? s]) : _s = s ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;

  Enrolment? enrolment;
  Shift? shift;
  final Map<String, UserPrefs> _prefs = {};
  bool locked = false;

  Future<void> load() async {
    enrolment = Enrolment.tryParse(await _s.read(key: 'enrolment'));
    shift = Shift.tryParse(await _s.read(key: 'shift'));
    final p = await _s.read(key: 'prefs');
    if (p != null) (jsonDecode(p) as Map).forEach((k, v) => _prefs[k as String] = UserPrefs.fromJson(v as Map));
    locked = shift?.pinHash != null; // a cold start mid-shift asks for the PIN
  }

  Future<void> saveEnrolment(Enrolment e) async => _s.write(key: 'enrolment', value: jsonEncode((enrolment = e).toJson()));

  Future<void> clearEnrolment() async {
    await endShift();
    enrolment = null;
    await _s.delete(key: 'enrolment');
  }

  Future<void> startShift(Shift s) async => _s.write(key: 'shift', value: jsonEncode((shift = s).toJson()));

  /// Password stays only for the shift so an expired token can be renewed
  /// after a long PIN lock; [endShift] wipes it.
  Future<void> keepPassword(String p) => _s.write(key: 'shift_pw', value: p);
  Future<String?> password() => _s.read(key: 'shift_pw');

  Future<void> setShiftStart(DateTime start) => startShift(shift!.copyWith(started: start));

  Future<void> setPin(String pin) async {
    final salt = base64.encode(List.generate(16, (_) => Random.secure().nextInt(256)));
    await startShift(shift!.copyWith(pinSalt: salt, pinHash: _hash(pin, salt), pinMisses: 0));
  }

  bool checkPin(String pin) {
    final h = shift?.pinHash, salt = shift?.pinSalt;
    if (h == null || salt == null) return false;
    return h.startsWith(_kdfTag) ? _hash(pin, salt) == h : _legacyHash(pin, salt) == h;
  }

  /// Wrong PINs since the PIN was set or last entered right. Kept with the
  /// shift so a restart doesn't reset it; at [maxPinTries] the shift ends.
  static const maxPinTries = 5;
  Future<int> missPin() async {
    final n = (shift?.pinMisses ?? 0) + 1;
    await startShift(shift!.copyWith(pinMisses: n));
    return n;
  }

  Future<void> clearPinMisses() async {
    if ((shift?.pinMisses ?? 0) != 0) await startShift(shift!.copyWith(pinMisses: 0));
  }

  Future<void> endShift() async {
    shift = null;
    locked = false;
    await _s.delete(key: 'shift');
    await _s.delete(key: 'shift_pw');
  }

  UserPrefs prefs(String user) => _prefs[user] ?? const UserPrefs();
  Future<void> savePrefs(String user, UserPrefs p) async {
    _prefs[user] = p;
    await _s.write(key: 'prefs', value: jsonEncode(_prefs.map((k, v) => MapEntry(k, v.toJson()))));
  }

  /// PBKDF2-HMAC-SHA256, so a copied store can't be brute-forced in a blink.
  static const _kdfTag = 'pbkdf2-sha256\$20000\$';
  static String _hash(String pin, String salt) {
    final kdf = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(Uint8List.fromList(utf8.encode(salt)), 20000, 32));
    return '$_kdfTag${base64.encode(kdf.process(Uint8List.fromList(utf8.encode(pin))))}';
  }

  /// Hash used before 2.0.1; still checked so a shift in progress keeps its PIN.
  static String _legacyHash(String pin, String salt) => base64.encode(SHA256Digest().process(utf8.encode('$salt:$pin')));
}

/// What the IT setup QR fills in (design screens 01–02).
class Enrolment {
  const Enrolment({required this.server, required this.company, required this.plant, this.plantName = '', this.site = '', this.deviceId = ''});
  final String server, company, plant, plantName, site, deviceId;

  String get host => Uri.tryParse(server)?.host ?? server;

  Map<String, dynamic> toJson() => {'server': server, 'company': company, 'plant': plant, 'plantName': plantName, 'site': site, 'deviceId': deviceId};

  static Enrolment? tryParse(String? s) {
    if (s == null) return null;
    try {
      final j = jsonDecode(s) as Map;
      final e = Enrolment(
        server: (j['server'] as String).replaceAll(RegExp(r'/+$'), ''),
        company: j['company'] as String,
        plant: j['plant'] as String,
        plantName: (j['plantName'] as String?) ?? '',
        site: (j['site'] as String?) ?? '',
        deviceId: (j['deviceId'] as String?) ?? '',
      );
      return Uri.tryParse(e.server)?.scheme == 'https' && e.company.isNotEmpty && e.plant.isNotEmpty ? e : null;
    } catch (_) {
      return null;
    }
  }
}

class Shift {
  const Shift({required this.user, required this.name, required this.started, this.pinHash, this.pinSalt, this.pinMisses = 0});
  final String user, name;
  final DateTime started; // the start time the worker picked (default: login time)

  /// Shifts are time-based: 9 hours from the chosen start, no fixed Day/Night names.
  static const length = Duration(hours: 9);
  DateTime get ends => started.add(length);
  bool get over => DateTime.now().isAfter(ends);
  final String? pinHash, pinSalt;
  final int pinMisses;

  Shift copyWith({DateTime? started, String? pinHash, String? pinSalt, int? pinMisses}) => Shift(
      user: user, name: name, started: started ?? this.started, pinHash: pinHash ?? this.pinHash, pinSalt: pinSalt ?? this.pinSalt, pinMisses: pinMisses ?? this.pinMisses);
  Map<String, dynamic> toJson() => {'user': user, 'name': name, 'started': started.toIso8601String(), 'pinHash': pinHash, 'pinSalt': pinSalt, 'pinMisses': pinMisses};
  static Shift? tryParse(String? s) {
    if (s == null) return null;
    final j = jsonDecode(s) as Map;
    return Shift(user: j['user'], name: j['name'], started: DateTime.parse(j['started']), pinHash: j['pinHash'], pinSalt: j['pinSalt'], pinMisses: (j['pinMisses'] as int?) ?? 0);
  }
}

/// Per-user, per-device. `onboarded` decides whether login goes to onboarding.
/// `noticeAcceptedAt` is the DPDP consent record (local until a backend exists).
class UserPrefs {
  const UserPrefs({this.tipsSeen = false, this.role = 'worker', this.onboarded = false, this.lang = 'en', this.zone = '', this.noticeAcceptedAt});
  final bool onboarded, tipsSeen;
  final String role; // worker | supervisor | manager | gate (mock until Epicor groups are mapped)
  final String lang, zone;
  final String? noticeAcceptedAt;

  UserPrefs copyWith({bool? tipsSeen, String? role, bool? onboarded, String? lang, String? zone, String? noticeAcceptedAt}) => UserPrefs(
      tipsSeen: tipsSeen ?? this.tipsSeen,
      role: role ?? this.role,
      onboarded: onboarded ?? this.onboarded,
      lang: lang ?? this.lang,
      zone: zone ?? this.zone,
      noticeAcceptedAt: noticeAcceptedAt ?? this.noticeAcceptedAt);
  Map<String, dynamic> toJson() => {'tipsSeen': tipsSeen, 'role': role, 'onboarded': onboarded, 'lang': lang, 'zone': zone, 'noticeAcceptedAt': noticeAcceptedAt};
  factory UserPrefs.fromJson(Map j) =>
      UserPrefs(tipsSeen: j['tipsSeen'] ?? false, role: j['role'] ?? 'worker', onboarded: j['onboarded'] ?? false, lang: j['lang'] ?? 'en', zone: j['zone'] ?? '', noticeAcceptedAt: j['noticeAcceptedAt']);
}
