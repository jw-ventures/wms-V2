import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../session_store.dart';
import 'epicor_crypto.dart';
import 'friendly_error.dart';

/// Epicor Kinetic REST, the same calls the Kinetic web client and the
/// Padeghar 3D Stock page make:
///  * POST TokenResource.svc/ (username/password headers) -> bearer, 1 h
///  * renew via Ice.Lib.TokenServiceSvc/GetAccessToken while still valid
///  * every call carries `callsettings: {Company, Plant}`
class EpicorClient {
  EpicorClient(this._store) : _dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(minutes: 2)));

  final SessionStore _store;
  final Dio _dio;
  String? _token;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _renewing;

  /// The server sends leaf + R36 only; old Androids lack Sectigo R46, so trust
  /// the bundled chain on top of system roots (same fix as JW-One).
  Future<void> init() async {
    final pem = await rootBundle.loadString('assets/certs/epicor_ca_chain.pem');
    final ctx = SecurityContext(withTrustedRoots: true);
    for (final m in RegExp(r'-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----', dotAll: true).allMatches(pem)) {
      try {
        ctx.setTrustedCertificatesBytes(utf8.encode('${m.group(0)}\n'));
      } on TlsException {/* already a built-in root */}
    }
    _dio.httpClientAdapter = IOHttpClientAdapter(createHttpClient: () => HttpClient(context: ctx)..idleTimeout = const Duration(seconds: 3));
  }

  bool get signedIn => _token != null;

  Future<void> signIn(String server, String user, String password) async {
    final r = await _send(() => _dio.post('$server/TokenResource.svc/',
        options: Options(headers: {'username': user, 'password': password, 'Accept': 'application/json'}, contentType: Headers.formUrlEncodedContentType)));
    _setToken(r.data);
  }

  void signOut() {
    _token = null;
    _expires = DateTime.fromMillisecondsSinceEpoch(0);
  }

  Future<dynamic> get(String path, {String company = '', String plant = ''}) async =>
      (await _authed((h) => _dio.get(_url(path), options: Options(headers: h)), company, plant)).data;

  Future<dynamic> post(String path, Object body, {String company = '', String plant = ''}) async =>
      (await _authed((h) => _dio.post(_url(path), data: body, options: Options(headers: h)), company, plant)).data;

  Future<dynamic> patch(String path, Object body, {String company = '', String plant = ''}) async =>
      (await _authed((h) => _dio.patch(_url(path), data: body, options: Options(headers: h)), company, plant)).data;

  Future<dynamic> delete(String path, {String company = '', String plant = ''}) async =>
      (await _authed((h) => _dio.delete(_url(path), options: Options(headers: h)), company, plant)).data;

  // ---------- user, companies, plants (Padeghar 3D Stock pattern) ----------

  Future<EpicorUser> me(String user) async {
    final u = Uri.encodeComponent(user.replaceAll("'", "''"));
    final j = await get("/api/v1/Ice.BO.UserFileSvc/UserFiles?\$filter=UserID eq '$u'&\$select=UserID,Name,CurComp,GroupList,UserComps/Company,UserComps/CompanyName,UserComps/CurPlant&\$expand=UserComps");
    final row = ((j['value'] as List?) ?? const []).firstOrNull as Map? ?? const {};
    final comps = ((row['UserComps'] as List?) ?? const [])
        .map((c) => Company(c['Company'] as String, (c['CompanyName'] as String?) ?? c['Company'] as String, (c['CurPlant'] as String?) ?? ''))
        .toList();
    final groups = ((row['GroupList'] as String?) ?? '').split('~').where((g) => g.isNotEmpty).toList();
    return EpicorUser(user, (row['Name'] as String?) ?? user, (row['CurComp'] as String?) ?? '', comps, groups: groups);
  }

  /// Security group → role mapping, kept in Epicor so the team edits it in
  /// User Codes Maintenance (code type [roleCodeType]: Code ID = security
  /// group ID, Description = worker | supervisor | manager | gate).
  /// No rows, or Epicor unreachable, means everyone is a worker.
  static const roleCodeType = 'WMSROLE';

  Future<Map<String, String>> roleGroups() async {
    try {
      final j = await get("/api/v1/Ice.BO.UserCodesSvc/UDCodes?\$filter=CodeTypeID eq '$roleCodeType' and IsActive eq true&\$select=CodeID,CodeDesc");
      return {
        for (final r in (j['value'] as List?) ?? const [])
          if (EpicorUser.roles.contains((r['CodeDesc'] as String? ?? '').trim().toLowerCase())) r['CodeID'] as String: (r['CodeDesc'] as String).trim().toLowerCase(),
      };
    } on EpicorError {
      return const {};
    }
  }

  Future<List<Plant>> plants(List<String> companies, {String asCompany = ''}) async {
    final where = companies.map((c) => "Company = '${c.replaceAll("'", "''")}'").join(' or ');
    final j = await get('/api/v1/Ice.BO.PlantSvc/GetList?whereClause=${Uri.encodeComponent(where)}&pageSize=0&absolutePage=0', company: asCompany);
    return (((j['returnObj'] ?? const {})['PlantList'] as List?) ?? const [])
        .map((p) => Plant(p['Company'] as String, p['Plant'] as String, (p['Name'] as String?) ?? p['Plant'] as String))
        .toList();
  }

  /// Epicor wants both passwords RSA-OAEP encrypted, as its web client does.
  /// Called with the user's own token (JW-One used an admin login from .env;
  /// that is not copied here).
  Future<void> changePassword(String user, String current, String next) => post('/api/v1/Ice.BO.UserFileSvc/ChangePassword', {
        'userID': user,
        'currentPassword': EpicorCrypto.encrypt(current),
        'newPassword': EpicorCrypto.encrypt(next),
      });

  // ---------- plumbing ----------

  String _url(String path) => '${_store.enrolment!.server}$path';

  void _setToken(dynamic data) {
    final j = data is String ? jsonDecode(data) : data;
    final t = j is Map ? j['AccessToken'] : null;
    if (t == null) throw const EpicorError('Sign-in failed. The server sent no token.');
    _token = t as String;
    _expires = DateTime.now().add(Duration(seconds: ((j['ExpiresIn'] as num?) ?? 3600).toInt()));
  }

  /// Called when the session is gone and could not be restored silently, so
  /// the app can lock and ask for the PIN (unlocking signs in again).
  void Function()? onSignedOut;

  Future<Response> _authed(Future<Response> Function(Map<String, String>) call, String company, String plant) async {
    if (_token == null || DateTime.now().isAfter(_expires)) {
      await (_renewing ??= _reSignIn().whenComplete(() => _renewing = null));
    } else if (_expires.difference(DateTime.now()) < const Duration(minutes: 5)) {
      await (_renewing ??= _renewOrReSignIn().whenComplete(() => _renewing = null));
    }
    final e = _store.enrolment!;
    return _send(() => call({
          'Authorization': 'Bearer $_token',
          'Accept': 'application/json',
          'callsettings': jsonEncode({'Company': company.isEmpty ? e.company : company, 'Plant': plant.isEmpty ? e.plant : plant}),
        }));
  }

  /// The token expired (e.g. the app sat idle for over an hour): sign in
  /// again with the shift password, as the PIN unlock does (issue #3).
  Future<void> _reSignIn() async {
    final shift = _store.shift, e = _store.enrolment;
    final pw = shift == null || e == null ? null : await _store.password();
    if (pw == null) return _gone();
    try {
      await signIn(e!.server, shift!.user, pw);
    } on EpicorError catch (x) {
      if (x.offline) rethrow; // no network: the queue keeps the job pending
      return _gone();
    }
  }

  Future<void> _renewOrReSignIn() async {
    try {
      await _renew();
    } on EpicorError catch (e) {
      if (!e.signedOut) rethrow;
      await _reSignIn();
    }
  }

  Never _gone() {
    signOut();
    onSignedOut?.call();
    throw const EpicorError('Your sign-in has ended. Log in again.', signedOut: true);
  }

  Future<void> _renew() async {
    if (DateTime.now().isAfter(_expires)) {
      signOut();
      throw const EpicorError('Your sign-in has ended. Log in again.', signedOut: true);
    }
    final r = await _send(() => _dio.post(_url('/api/v1/Ice.Lib.TokenServiceSvc/GetAccessToken'),
        data: {'clientId': '00000000-0000-0000-0000-000000000000', 'clientSecret': 'secret', 'scope': 'default'},
        options: Options(headers: {'Authorization': 'Bearer $_token'})));
    final list = (r.data['returnObj']?['TokenService'] as List?) ?? const [];
    if (list.isEmpty) throw const EpicorError('Your sign-in has ended. Log in again.', signedOut: true);
    _setToken(list.first);
  }

  Future<Response> _send(Future<Response> Function() call) async {
    try {
      return await call();
    } on DioException catch (e) {
      throw EpicorError.from(e);
    }
  }
}

class EpicorUser {
  const EpicorUser(this.id, this.name, this.curComp, this.companies, {this.groups = const []});
  final String id, name, curComp;
  final List<Company> companies;
  final List<String> groups; // Epicor security groups (UserFile.GroupList, '~'-separated)

  /// Highest first: a user in several mapped groups gets the strongest role.
  static const roles = ['manager', 'supervisor', 'gate', 'worker'];

  /// [map] comes from [EpicorClient.roleGroups] (Epicor User Codes), never from code.
  String roleFrom(Map<String, String> map) {
    final mine = {for (final g in groups) ?map[g]};
    return roles.firstWhere(mine.contains, orElse: () => 'worker');
  }
}

class Company {
  const Company(this.id, this.name, this.curPlant);
  final String id, name, curPlant;
}

class Plant {
  const Plant(this.company, this.id, this.name);
  final String company, id, name;
}
