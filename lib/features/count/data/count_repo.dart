import 'dart:math';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/session_store.dart';

/// One cycle-count work order (UD14 header row).
class CountTask {
  const CountTask(this.id, this.company, this.whs);
  final String id, company, whs; // UD14_Key1, UD14_Company, UD14_ShortChar01
}

/// One line to count (UD15 row): a part/lot/pallet in a bin.
class CountRow {
  const CountRow({
    required this.key1,
    required this.key2,
    required this.wo,
    required this.company,
    required this.part,
    required this.bin,
    this.desc = '',
    this.whs = '',
    this.lot = '',
    this.batch = '',
    this.pallet = '',
    this.uom = 'EA',
    this.sys = 0,
    this.counted = 0,
    this.done = false,
    this.audited = false,
    this.isNew = false,
  });

  final String key1, key2, wo, company, part, bin, desc, whs, lot, batch, pallet, uom;
  final num sys, counted; // UD15_Number01 system, UD15_Number02 counted
  final bool done, audited; // UD15_CheckBox01; audited is set locally after an audit post
  final bool isNew; // found during the count, not on Epicor's list: posts as an insert

  factory CountRow.fromBaq(Map<String, dynamic> r) => CountRow(
        key1: '${r['UD15_Key1']}',
        key2: '${r['UD15_Key2']}',
        wo: '${r['UD15_Key3']}',
        company: '${r['UD14_Company'] ?? ''}',
        part: '${r['UD15_ShortChar01'] ?? ''}',
        desc: '${r['UD15_Character01'] ?? ''}',
        uom: '${r['UD15_ShortChar03'] ?? 'EA'}',
        whs: '${r['UD15_ShortChar04'] ?? ''}',
        bin: '${r['UD15_ShortChar05'] ?? ''}',
        lot: '${r['UD15_ShortChar06'] ?? ''}',
        pallet: '${r['UD15_ShortChar08'] ?? ''}',
        batch: '${r['UD15_ShortChar09'] ?? ''}',
        sys: CountRepo._n(r['UD15_Number01']),
        counted: CountRepo._n(r['UD15_Number02']),
        done: r['UD15_CheckBox01'] == true,
      );

  /// Product labels read `part~lot~batch` (v1 format); pallets are the PCID.
  bool matches(String code) {
    final p = code.split('~');
    if (p.length == 1) return code == part || (pallet.isNotEmpty && code == pallet);
    return p[0] == part && p[1] == lot && (p.length < 3 || p[2] == batch);
  }

  CountRow copyWith({num? counted, bool? done, bool? audited, bool? isNew}) => CountRow(
        key1: key1, key2: key2, wo: wo, company: company, part: part, bin: bin, desc: desc, whs: whs, lot: lot, batch: batch, pallet: pallet, uom: uom, sys: sys,
        counted: counted ?? this.counted, done: done ?? this.done, audited: audited ?? this.audited, isNew: isNew ?? this.isNew);
}

/// Cycle count and audit against Epicor, same calls as v1 (docs/epicor-api-map.md):
/// lists from the VSApp_* BAQs, writes through UD14/UD15 UpdateExt via the
/// offline queue (kind `count`, handler [post]).
class CountRepo {
  CountRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;
  String get _user => _store.shift!.user;

  static num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
  static List<Map<String, dynamic>> _rows(dynamic j) => ((j is Map ? j['value'] : null) as List? ?? const []).cast<Map<String, dynamic>>();
  String _q(Map<String, String> m) => Uri(queryParameters: m).query;

  Future<List<CountTask>> tasks({bool audit = false}) async {
    final baq = audit ? 'VSApp_AuditorTask' : 'VSApp_CycleCountTasks_New';
    final rows = _rows(await _epicor.get('/api/v1/BaqSvc/$baq($_co)?${_q({'pr_UserID': _user, 'pr_Plant': _plant})}'));
    return [for (final r in rows) CountTask('${r['UD14_Key1']}', '${r['UD14_Company'] ?? _co}', '${r['UD14_ShortChar01'] ?? ''}')];
  }

  /// Every line of one work order. v1 paged with *PageBrk for the screen and
  /// cached *AllRecords/V2 locally; v2 just loads all records.
  Future<List<CountRow>> rows(String wo, {bool audit = false}) async {
    final baq = audit ? 'VSApp_AuditorAllRecords' : 'VSApp_CycleCountDetailsV2';
    return _rows(await _epicor.get('/api/v1/BaqSvc/$baq($_co)?${_q({'pr_WorkOrderNo': wo, 'pr_Plant': _plant, 'pr_UserID': _user})}')).map(CountRow.fromBaq).toList();
  }

  /// Auditor lookup for a scan that isn't in the loaded lines (VSApp_AuditorDetails
  /// by pallet, or by product; v1 sends only the part number as pr_ProductQR).
  Future<List<CountRow>> auditFind(String wo, String code) async {
    final by = code.contains('~') ? {'pr_ProductQR': code.split('~').first} : {'pr_PCID': code};
    return _rows(await _epicor.get('/api/v1/BaqSvc/VSApp_AuditorDetails($_co)/?${_q({'pr_Plant': _plant, 'pr_WorkOrderNo': wo, ...by, 'pr_UserID': _user})}'))
        .map(CountRow.fromBaq)
        .toList();
  }

  // ---------- queue payloads (who and when are fixed at count time) ----------

  Map<String, dynamic> countJob(CountRow r, int qty) => r.isNew
      ? {'op': 'add', 'key1': r.key1, 'key2': r.key2, 'wo': r.wo, 'whs': r.whs, 'bin': r.bin, 'part': r.part, 'lot': r.lot, 'batch': r.batch, 'pallet': r.pallet, 'qty': qty, 'user': _user, 'at': stamp(DateTime.now())}
      : {'op': 'count', 'company': r.company, 'key1': r.key1, 'key2': r.key2, 'wo': r.wo, 'qty': qty, 'user': _user, 'at': stamp(DateTime.now())};

  Map<String, dynamic> auditJob(CountRow r, int qty) => {'op': 'audit', 'company': r.company, 'key1': r.key1, 'key2': r.key2, 'wo': r.wo, 'qty': qty, 'user': _user};

  static Map<String, dynamic> finishJob(CountTask t, {required bool audit}) => {'op': 'finish', 'company': t.company, 'wo': t.id, 'audit': audit};

  /// Offline-queue handler for kind `count`.
  Future<void> post(Map<String, dynamic> p) => switch (p['op']) {
        // CycleCountDetailViewModel.UpdateCycleCountDataAsync
        'count' => _update('UD15', {
            'Company': p['company'], 'Key1': p['key1'], 'Key2': p['key2'], 'Key3': p['wo'],
            'Character02': p['at'], 'Character05': p['user'], 'CheckBox01': true, 'Number02': '${p['qty']}', 'ShortChar07': '', 'RowMod': 'U',
          }),
        // AuditorDetailViewModel.SubmitCommandAsync
        'audit' => _update('UD15', {
            'Company': p['company'], 'Key1': p['key1'], 'Key2': p['key2'], 'Key3': p['wo'],
            'Number03': '${p['qty']}', 'Character06': p['user'], 'CheckBox02': true, 'RowMod': 'U',
          }),
        // CycleCountHeaderViewModel / AuditorHeaderViewModel submit
        'finish' => _update('UD14', {'Company': p['company'], 'Key1': p['wo'], 'CheckBox02': true, 'CheckBox03': p['audit'] == true, 'RowMod': 'U'}),
        'add' => _add(p),
        _ => throw EpicorError('Unknown count job ${p['op']}.'),
      };

  /// A part found in a bin that isn't on the list (CycleCountDetailViewModel
  /// insert path): bin must exist in the warehouse (VS_AppWarhseCycle), part
  /// details from VS_APP_GetNewCycleCountPrep, then a UD15 insert.
  Future<void> _add(Map<String, dynamic> p) async {
    final bins = _rows(await _epicor.get('/api/v1/BaqSvc/VS_AppWarhseCycle($_co)?${_q({'pr_WHS': '${p['whs']}', 'pr_PLANT': _plant})}'));
    if (!bins.any((b) => b['WhseBin_BinNum'] == p['bin'])) throw EpicorError('Bin ${p['bin']} is not in warehouse ${p['whs']}. Check the bin label.');
    final prep = _rows(await _epicor.get('/api/v1/BaqSvc/VS_APP_GetNewCycleCountPrep($_co)?${_q({'PartNumQ': '${p['part']}', 'LOTNumQ': '${p['lot']}', 'BatchNumQ': '${p['batch']}'})}')).firstOrNull ??
        (throw EpicorError("Epicor has no part ${p['part']} with lot ${p['lot']}. Check the label."));
    String or(Object? v) => v == null || '$v'.isEmpty ? 'Not Found' : '$v';
    String day(Object? v) => v == null || '$v'.isEmpty ? 'Not Found' : stamp(DateTime.parse('$v')).substring(0, 10);
    await _update('UD15', {
      'Company': prep['PartLot_Company'], 'Key1': p['key1'], 'Key2': p['key2'], 'Key3': p['wo'],
      'ShortChar01': p['part'], 'ShortChar02': prep['Customer_CustID'], 'ShortChar03': prep['Part_IUM'], 'Character01': prep['Part_PartDescription'],
      'Number01': 0, 'Number02': p['qty'], 'Number03': 0,
      'ShortChar04': p['whs'], 'ShortChar05': p['bin'], 'ShortChar06': p['lot'], 'CheckBox01': true, 'Character02': p['at'],
      'ShortChar07': 'New Record Inserted', 'ShortChar08': p['pallet'], 'ShortChar09': or(prep['PartLot_Batch']), 'ShortChar10': 'WMSAPP',
      'ShortChar11': day(prep['PartLot_MfgDt']), 'ShortChar12': day(prep['PartLot_ExpirationDate']), 'Character05': p['user'], 'RowMod': 'A',
    });
  }

  /// UpdateExt with continueProcessingOnError reports row errors in the body,
  /// not the HTTP status (v1 ignored them; v2 surfaces the first one).
  Future<void> _update(String table, Map<String, dynamic> row) async {
    final r = await _epicor.post('/api/v1/Ice.BO.${table}Svc/UpdateExt', {
      'ds': {table: [row], '${table}Attch': [], 'ExtensionTables': []},
      'continueProcessingOnError': true,
      'rollbackParentOnChildError': true,
    });
    if (r is Map && r['parameters']?['errorsOccurred'] == true) {
      final err = (r['returnObj']?['BOUpdError'] as List?)?.firstOrNull;
      throw EpicorError('${err?['ErrorText'] ?? 'Epicor did not save this count.'}', detail: '$table UpdateExt');
    }
  }

  // ---------- helpers ----------

  static String _two(int n) => '$n'.padLeft(2, '0');

  /// v1's `dd-MM-yyyy HH:mm:ss`.
  static String stamp(DateTime t) => '${_two(t.day)}-${_two(t.month)}-${t.year} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

  /// Random v4 GUID for a new UD15 Key1 (v1 Guid.NewGuid).
  static String newKey() {
    final r = Random.secure();
    final b = List.generate(16, (_) => r.nextInt(256));
    b[6] = b[6] & 0x0f | 0x40;
    b[8] = b[8] & 0x3f | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }

  // ---------- sample data (no Epicor sign-in) ----------

  static const sampleTask = CountTask('CC-118', 'JWL', 'C3');

  static List<CountRow> sample({bool audit = false}) {
    const bins = ['C3-B-30-A', 'C3-B-30-B', 'C3-B-31-A', 'C3-B-31-B', 'C3-B-32-A', 'C3-B-32-B', 'C3-B-32-C', 'C3-B-32-D'];
    CountRow row(int i, String bin, String part, num sys, num cnt) => CountRow(
        key1: 'S$i', key2: '$i', wo: 'CC-118', company: 'JWL', part: part, desc: 'Hex bolt M10×40', whs: 'C3', bin: bin, lot: 'L-26$i', sys: sys, counted: cnt, done: audit || i < 5);
    return [
      for (final (i, b) in bins.indexed) row(i, b, 'JW-PT-882${10 + i}', 12, audit && i == 5 ? 10 : 12),
      if (audit) ...[row(8, 'C3-B-30-A', 'JW-PT-11007', 20, 18), row(9, 'C3-B-32-B', 'JW-PT-40211', 0, 25)],
    ];
  }
}
