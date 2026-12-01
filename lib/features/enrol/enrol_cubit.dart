import 'dart:convert';
import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/epicor/epicor_client.dart';
import '../../core/epicor/friendly_error.dart';
import '../../core/session_store.dart';

class EnrolState extends Equatable {
  const EnrolState({this.pending, this.error, this.busy = false, this.user, this.plants = const [], this.company = '', this.plant = ''});
  final Enrolment? pending; // read from the QR, waiting for "Enrol device"
  final String? error;
  final bool busy;
  // Manual set-up (IT signs in, then picks company and plant like the 3D Stock page)
  final EpicorUser? user;
  final List<Plant> plants;
  final String company, plant;

  List<Plant> get companyPlants => plants.where((p) => p.company == company).toList();

  EnrolState copy({Enrolment? pending, String? error, bool? busy, EpicorUser? user, List<Plant>? plants, String? company, String? plant}) => EnrolState(
      pending: pending ?? this.pending,
      error: error,
      busy: busy ?? false,
      user: user ?? this.user,
      plants: plants ?? this.plants,
      company: company ?? this.company,
      plant: plant ?? this.plant);

  @override
  List<Object?> get props => [pending?.toJson().toString(), error, busy, user?.id, plants.length, company, plant];
}

/// Epicor servers IT can pick when setting up by hand (from the 3D Stock page).
const epicorServers = {
  'Live': 'https://erp-application.jwllogic.com/e11live2100',
  'Pilot (test)': 'https://erp-application.jwllogic.com/e11pilot2100',
};

class EnrolCubit extends Cubit<EnrolState> {
  EnrolCubit(this._store, this._epicor) : super(const EnrolState());
  final SessionStore _store;
  final EpicorClient _epicor;

  /// QR payload: JSON {server, company, plant, plantName?, site?}.
  // Placeholder format until IT confirms what the setup QR will hold.
  bool readQr(String raw) {
    final e = Enrolment.tryParse(raw.trim());
    if (e == null) {
      emit(state.copy(error: "That isn't a JWL setup code. Ask IT for the plant's QR."));
      return false;
    }
    emit(state.copy(pending: Enrolment(server: e.server, company: e.company, plant: e.plant, plantName: e.plantName, site: e.site, deviceId: _deviceId())));
    return true;
  }

  Future<void> confirm() async {
    final e = state.pending;
    if (e == null) return;
    await _store.saveEnrolment(e);
  }

  // ---- manual set-up ----

  Future<bool> manualSignIn(String server, String user, String password) async {
    emit(state.copy(busy: true));
    try {
      // The client builds URLs from the enrolment, so hold a temporary one.
      _store.enrolment = Enrolment(server: server, company: '', plant: '');
      await _epicor.signIn(server, user, password);
      final me = await _epicor.me(user);
      if (me.companies.isEmpty) throw const EpicorError('This Epicor user has no companies.');
      final plants = await _epicor.plants(me.companies.map((c) => c.id).toList(), asCompany: me.curComp);
      final company = me.curComp.isNotEmpty ? me.curComp : me.companies.first.id;
      final cur = me.companies.firstWhere((c) => c.id == company, orElse: () => me.companies.first).curPlant;
      emit(state.copy(user: me, plants: plants, company: company, plant: cur));
      _manualServer = server;
      return true;
    } catch (e) {
      _store.enrolment = null;
      emit(state.copy(error: friendly(e)));
      return false;
    }
  }

  String _manualServer = '';

  void pickCompany(String c) => emit(state.copy(company: c, plant: state.plants.where((p) => p.company == c).firstOrNull?.id ?? ''));
  void pickPlant(String p) => emit(state.copy(plant: p));

  /// Turns the manual choice into the same pending enrolment a QR gives.
  void useManualChoice() {
    final p = state.companyPlants.where((p) => p.id == state.plant).firstOrNull;
    if (p == null) return;
    _epicor.signOut(); // IT's session must not carry into the worker's shift
    _store.enrolment = null;
    emit(state.copy(pending: Enrolment(server: _manualServer, company: p.company, plant: p.id, plantName: p.name, deviceId: _deviceId())));
  }

  static String _deviceId() => 'JWL-${base64Url.encode(List.generate(4, (_) => Random.secure().nextInt(256))).replaceAll('=', '').toUpperCase()}';
}
