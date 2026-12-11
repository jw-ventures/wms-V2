import 'dart:math';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/session_store.dart';

enum GateAction { accept, reject, cancel }

/// A scanned gate pass (Epicor UD100) and, if the vehicle was already
/// checked in, its UD16 row.
class GatePass {
  const GatePass({required this.gateNo, required this.detail, this.points = const [], this.custOrVend = '', this.existing});
  final String gateNo;
  final Map<String, dynamic> detail; // first VSApp_VehicleRejGetDetails row
  final List<String> points; // ship-tos (customer) or purchase points (vendor)
  final String custOrVend; // '1' customer · '2' vendor
  final Map<String, dynamic>? existing; // VSApp_VehicleRejectionCheck row

  /// v1 IsHalfOrFull: 0 new · 1 checked in, not finished · 2 finished (full patch).
  int get mode => existing == null ? 0 : ((existing!['Calculated_VechEntryComp'] as num?) ?? 0) != 0 ? 2 : 1;
  String get vehicleNo => '${detail['UD100_Character01'] ?? ''}';
  String get customer => '${detail['Calculated_Name'] ?? ''}';
  String get entryType => '${detail['UDCodes_CodeDesc'] ?? ''}';
  String get poNum => '${detail['UD100_Key1'] ?? ''}';
  String get pointLabel => custOrVend == '2' ? 'Purchase point' : 'Ship to';
  String? get savedPoint => existing == null ? null : '${existing![custOrVend == '2' ? 'UD16_ShortChar02' : 'UD16_ShortChar01'] ?? ''}';
}

/// Gate check-in on Epicor, same calls as v1 VehicleEntry / VehicleOption /
/// VehicleRej / VehicleCancel (see docs/epicor-api-map.md, Gate).
class GateRepo {
  GateRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;

  /// UD16 checkbox per v1 reason (VehicleRejPage / VehicleCancelPage). Fixed
  /// Epicor fields, so the labels live here, not in a BAQ.
  static const rejectReasons = {
    'Accidental vehicle': 2, 'Foul odour': 3, 'Mechanical issues': 4, 'Safety concerns': 5, 'Faulty lights': 6,
    'Worn-out tyres': 7, 'Body damaged': 8, 'Container damaged': 9, 'Unhygienic': 10, 'Temperature issue': 11,
    'Material damaged': 12, 'Pests': 14, 'Uneven floor': 15, 'Rusted body': 16, 'Door gasket damaged': 17, 'Customer spec': 18,
  };
  static const cancelReasons = {
    'Order cancelled': 19, 'Plan changed': 20, 'Order postponed': 21, 'Mechanical issues': 22, 'Unloading cancelled': 23, 'Loading cancelled': 24, 'Payment pending': 25,
  };

  static List<Map<String, dynamic>> _rows(dynamic j) => ((j is Map ? j['value'] : null) as List? ?? const []).cast<Map<String, dynamic>>();
  String _q(String gateNo) => Uri(queryParameters: {'pr_Plant': _plant, 'pr_GateNo': gateNo}).query;

  Future<Map<String, dynamic>?> _existing(String gateNo) async => _rows(await _epicor.get('/api/v1/BaqSvc/VSApp_VehicleRejectionCheck($_co)/?${_q(gateNo)}')).firstOrNull;

  Future<GatePass> load(String gateNo) async {
    final existing = await _existing(gateNo);
    final d = _rows(await _epicor.get('/api/v1/BaqSvc/VSApp_VehicleRejGetDetails($_co)/?${_q(gateNo)}')).firstOrNull ?? (throw const EpicorError('That gate pass is not valid. Scan it again.'));
    final p = _rows(await _epicor.get('/api/v1/BaqSvc/VSApp_VehicleRejShiptoPurP($_co)/?${_q(gateNo)}'));
    final kind = p.isEmpty ? '' : '${p.last['Calculated_CustOrVend']}';
    return GatePass(
      gateNo: gateNo,
      detail: d,
      existing: existing,
      custOrVend: kind,
      points: [for (final r in p) if (kind == '1' || kind == '2') '${r[kind == '2' ? 'Calculated_PurchasePoint' : 'Calculated_ShipTo']}'],
    );
  }

  static String _now(DateTime t) => t.toString().substring(0, 19);
  static String _box(int i) => i > 20 ? 'VS_CheckBox${i}_c' : 'CheckBox${'$i'.padLeft(2, '0')}';
  static String _key1() => List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join().replaceFirstMapped(RegExp(r'^(.{8})(.{4})(.{4})(.{4})'), (m) => '${m[1]}-${m[2]}-${m[3]}-${m[4]}-');

  /// Offline-queue payload: the UD16 head v1 POSTs on "Submit", then the
  /// UpdateExt row v1 sends from the option / reject / cancel page.
  static Map<String, dynamic> job(GatePass g, GateAction a,
      {required String company, required String user, String point = '', String invoice = '', int? reason, String remark = '', List<String> photos = const [], DateTime? now}) {
    final t = now ?? DateTime.now();
    final d = g.detail, x = g.existing;
    final head = {
      'Company': x?['UD16_Company'] ?? company,
      'Key1': x?['UD16_Key1'] ?? _key1(),
      'Key2': x?['UD16_Key2'] ?? '${t.year % 100}-${(t.year + 1) % 100}/${d['Calculated_MaxNum'] ?? ''}',
      'Key3': x?['UD16_Key3'] ?? g.gateNo,
      'Key4': x?['UD16_Key4'] ?? '${d['UD100_Key2'] ?? ''}',
      'Character01': x?['UD16_Character01'] ?? _now(t),
      'Character02': x?['UD16_Character02'] ?? g.customer,
      'ShortChar01': g.custOrVend == '1' ? point : '',
      'ShortChar02': g.custOrVend == '2' ? point : '',
      'ShortChar03': x?['UD16_ShortChar03'] ?? g.vehicleNo,
      'ShortChar04': invoice,
      'ShortChar05': _now(t),
      'ShortChar06': g.poNum,
      'ShortChar07': '',
      'ShortChar08': user,
      'ShortChar09': x?['UD16_ShortChar09'] ?? '${d['UD100_Key3'] ?? ''}',
      'RowMod': 'A',
    };
    // Boxes this action owns: accept 01 · reject 02–18 · cancel 19–25. A finished entry (mode 2) is patched whole.
    final full = g.mode == 2;
    final owned = full ? [for (var i = 1; i <= 25; i++) i] : switch (a) { GateAction.accept => [1], GateAction.reject => [for (var i = 2; i <= 18; i++) i], GateAction.cancel => [for (var i = 19; i <= 25; i++) i] };
    final row = <String, dynamic>{
      for (final k in ['Company', 'Key1', 'Key2', 'Key3', 'Key4']) k: head[k],
      if (full) ...{'Company': company, 'Character01': _now(t), 'Character02': head['Character02'], for (final k in ['ShortChar01', 'ShortChar02', 'ShortChar03', 'ShortChar08', 'ShortChar09']) k: head[k]},
      if (full || a == GateAction.reject) 'Character03': a == GateAction.reject ? remark : '',
      if (full || a == GateAction.cancel) 'Character04': a == GateAction.cancel ? remark : '',
      for (final i in owned) _box(i): i == 1 ? a == GateAction.accept : i == reason,
      'RowMod': 'U',
    };
    // photos: local paths only. Upload (AttachmentSvc) is the receiving work's hook; attach them to UD16Attch when it lands.
    return {'gateNo': g.gateNo, 'action': a.name, 'head': head, 'row': row, 'photos': photos};
  }

  /// Posts one queued gate job. The head POST is repeated on a retry or for a
  /// vehicle already in UD16 (v1 ignored that failure); it only counts as a
  /// failure if the UD16 row really is missing afterwards.
  Future<void> post(Map<String, dynamic> p) async {
    try {
      await _epicor.post('/api/v1/Ice.BO.UD16Svc/UD16s', p['head'] as Object);
    } on EpicorError catch (e) {
      if (e.offline || await _existing(p['gateNo'] as String) == null) rethrow;
    }
    // Row errors come back in the body with HTTP 200 (issue #6).
    final r = await _epicor.post('/api/v1/Ice.BO.UD16Svc/UpdateExt', {
      'ds': {'UD16': [p['row']], 'UD16Attch': [], 'ExtensionTables': []},
      'continueProcessingOnError': true,
      'rollbackParentOnChildError': true,
    });
    checkUpdateExt(r, what: 'this gate entry', detail: 'UD16 UpdateExt');
  }
}
