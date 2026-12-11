import 'dart:convert';
import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/session_store.dart';

part 'enrol_event.dart';
part 'enrol_state.dart';

/// Epicor servers IT can pick when setting up by hand (from the 3D Stock page).
const epicorServers = {
  'Live': 'https://erp-application.jwllogic.com/e11live2100',
  'Pilot (test)': 'https://erp-application.jwllogic.com/e11pilot2100',
};

/// 01–02 · Device enrolment by setup QR, or by an IT Epicor sign-in.
class EnrolBloc extends Bloc<EnrolEvent, EnrolState> {
  EnrolBloc(this._store, this._epicor) : super(const EnrolState()) {
    on<QrScanned>(_qr);
    on<EnrolConfirmed>(_confirm);
    on<ManualSignInRequested>(_manual);
    on<CompanyPicked>((e, emit) => emit(state.copy(company: e.company, plant: state.plants.where((p) => p.company == e.company).firstOrNull?.id ?? '')));
    on<PlantPicked>((e, emit) => emit(state.copy(plant: e.plant)));
    on<ManualChoiceUsed>(_useManual);
  }
  final SessionStore _store;
  final EpicorClient _epicor;
  String _manualServer = '';

  /// QR payload: JSON {server, company, plant, plantName?, site?}.
  // Placeholder format until IT confirms what the setup QR will hold.
  void _qr(QrScanned ev, Emitter<EnrolState> emit) {
    final e = Enrolment.tryParse(ev.raw.trim());
    if (e == null) return emit(state.copy(error: "That isn't a JWL setup code. Ask IT for the plant's QR."));
    // Only the known Epicor servers: a fake QR must not send workers'
    // passwords to another host (issue #7).
    if (!epicorServers.values.contains(e.server)) return emit(state.copy(error: "That setup code points to a server this app doesn't know (${e.host}). Ask IT."));
    emit(state.copy(pending: Enrolment(server: e.server, company: e.company, plant: e.plant, plantName: e.plantName, site: e.site, deviceId: _deviceId())));
  }

  Future<void> _confirm(EnrolConfirmed ev, Emitter<EnrolState> emit) async {
    final e = state.pending;
    if (e == null) return;
    await _store.saveEnrolment(e);
    emit(state.copy(saved: true));
  }

  Future<void> _manual(ManualSignInRequested ev, Emitter<EnrolState> emit) async {
    emit(state.copy(busy: true));
    try {
      // The client builds URLs from the enrolment, so hold a temporary one.
      _store.enrolment = Enrolment(server: ev.server, company: '', plant: '');
      await _epicor.signIn(ev.server, ev.user, ev.password);
      final me = await _epicor.me(ev.user);
      if (me.companies.isEmpty) throw const EpicorError('This Epicor user has no companies.');
      final plants = await _epicor.plants(me.companies.map((c) => c.id).toList(), asCompany: me.curComp);
      final company = me.curComp.isNotEmpty ? me.curComp : me.companies.first.id;
      final cur = me.companies.firstWhere((c) => c.id == company, orElse: () => me.companies.first).curPlant;
      _manualServer = ev.server;
      emit(state.copy(user: me, plants: plants, company: company, plant: cur));
    } catch (e) {
      _store.enrolment = null;
      emit(state.copy(error: friendly(e)));
    }
  }

  void _useManual(ManualChoiceUsed ev, Emitter<EnrolState> emit) {
    final p = state.companyPlants.where((p) => p.id == state.plant).firstOrNull;
    if (p == null) return;
    _epicor.signOut(); // IT's session must not carry into the worker's shift
    _store.enrolment = null;
    emit(state.copy(pending: Enrolment(server: _manualServer, company: p.company, plant: p.id, plantName: p.name, deviceId: _deviceId())));
  }

  static String _deviceId() => 'JWL-${base64Url.encode(List.generate(4, (_) => Random.secure().nextInt(256))).replaceAll('=', '').toUpperCase()}';
}
