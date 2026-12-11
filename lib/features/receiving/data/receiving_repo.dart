import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/epicor/attachment_repo.dart';
import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../../../core/session_store.dart';

/// One ASN / receipt header (Epicor RcvHead). [id] is the pack slip.
class Asn {
  Asn({required this.id, this.company = '', this.plant = '', this.vendorNum = 0, this.purPoint = '', this.poNum = 0, this.supplier = '', this.dock = '', Map<String, dynamic>? head, List<AsnLine>? lines})
      : head = head ?? {},
        lines = lines ?? [];
  final String id, company, plant, purPoint, supplier, dock;
  final int vendorNum, poNum;
  /// RcvHead VS_* fields without the `RcvHead_` prefix (checklist, temps).
  final Map<String, dynamic> head;
  final List<AsnLine> lines;
  final received = <GrnLine>[];
  final attachments = <Attachment>[];
  int photosWaiting = 0;
  bool completed = false;

  /// Keys every queued job carries.
  Map<String, dynamic> get keys => {'company': company, 'plant': plant, 'vendorNum': vendorNum, 'purPoint': purPoint, 'packSlip': id, 'poNum': poNum};

  /// v1 product QR is `part~lot~batch` (or newline-separated); a bare part
  /// number also works. Open lines win over finished ones.
  AsnLine? match(String code) {
    final w = code.trim().toUpperCase().split(RegExp(r'\r?\n|~'));
    bool hit(AsnLine l) => w.length >= 3
        ? l.part.toUpperCase() == w[0] && l.lot.toUpperCase() == w[1] && l.batch.toUpperCase() == w[2]
        : l.part.toUpperCase() == w[0] || (l.qr.isNotEmpty && l.qr.toUpperCase() == code.trim().toUpperCase());
    return lines.where((l) => hit(l) && !l.done).firstOrNull ?? lines.where(hit).firstOrNull;
  }

  static Asn fromTask(Task t) => Asn(id: t.id, supplier: t.customer, dock: t.zone, lines: [
        for (final l in t.lines) AsnLine(poLine: l.no, part: l.part, desc: l.desc, uom: l.uom, orderQty: l.asked.toDouble(), receivedQty: l.done.toDouble(), lot: l.lot),
      ]);
}

/// A PO line expected on the ASN (VSApp_ASNDetails).
class AsnLine {
  AsnLine({required this.poLine, required this.part, this.desc = '', this.uom = 'EA', this.orderQty = 0, this.receivedQty = 0, this.poNum = 0, this.poRel = 0, this.lot = '', this.batch = '', this.revision = '', this.qr = ''});
  final int poNum, poLine, poRel;
  final String part, desc, batch, revision, qr;
  final String uom; // our / inventory UOM (PODetail_IUM)
  String lot;
  final double orderQty; // supplier UOM when the part converts
  double receivedQty;
  String supplierUom = ''; // PO purchasing UOM (POSvc PODetail.PUM)
  double factor = 0; // our units per supplier unit, 0 = unknown

  bool get converts => supplierUom.isNotEmpty && supplierUom.toUpperCase() != uom.toUpperCase();
  String get askUom => converts ? supplierUom : uom;
  bool get done => orderQty > 0 && receivedQty >= orderQty;
}

/// A posted receipt line (RcvDtl, from VSApp_GetReceiptLines).
class GrnLine {
  GrnLine({required this.packLine, required this.part, this.desc = '', this.uom = 'EA', this.bin = '', this.pcid = '', this.lot = '', this.qty = 0});
  final int packLine;
  final String part, desc, uom, bin, pcid, lot;
  double qty;
}

class Attachment {
  const Attachment(this.xFileRefNum, this.name, this.desc);
  final int xFileRefNum;
  final String name, desc;
  bool get isImage => RegExp(r'\.(jpe?g|png|gif|webp|bmp)$', caseSensitive: false).hasMatch(name);
}

/// What the worker entered for one received line.
class ReceiveInput {
  const ReceiveInput({required this.qty, required this.bin, required this.pcid, this.ourBasis = false, this.warehouse, this.hold = false, this.reason = '', this.remarks = ''});
  final int qty;
  final bool ourBasis; // qty is in our UOM (else supplier UOM)
  final String bin, pcid, reason, remarks;
  final String? warehouse; // null = take it from the bin
  final bool hold; // VS_Quality_c
}

/// Receiving / GRN against Epicor, same calls and bodies as v1
/// (AssignedASN, GRNEntry, ASNDetail, GRNLines, AdditionalInfo view models and
/// AttachmentUploadService). Lookups call Epicor directly; every write goes
/// through [post] from the offline queue (kind `grn`).
class ReceivingRepo {
  ReceivingRepo(this._epicor, this._store, this._files);
  final EpicorClient _epicor;
  final SessionStore _store;
  final AttachmentRepo _files;

  bool get live => _epicor.signedIn;
  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;
  String get user => _store.shift!.user;

  static const _baq = '/api/v1/BaqSvc';
  static const _rcv = '/api/v1/Erp.BO.ReceiptSvc';

  static double _n(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;
  static String _s(Object? v) => v == null ? '' : '$v';
  static List<Map<String, dynamic>> _rows(dynamic j) => ((j is Map ? j['value'] : null) as List? ?? const []).cast<Map<String, dynamic>>();
  static String _q(Map<String, Object> p) => Uri(queryParameters: p.map((k, v) => MapEntry(k, '$v'))).query;
  static String _pp(String purPoint) => purPoint.isEmpty ? "''" : Uri.encodeComponent(purPoint);
  static String _key(Map p) => '${Uri.encodeComponent(p['company'])},${p['vendorNum']},${_pp(p['purPoint'] ?? '')},${Uri.encodeComponent(p['packSlip'])}';

  // ---------------- lookups (direct) ----------------

  /// M05: receipts assigned to this user (VSApp_AssignedASN).
  Future<List<Asn>> asns() async => [
        for (final r in _rows(await _epicor.get('$_baq/VSApp_AssignedASN($_co)?${_q({'pr_UserID': user})}')))
          Asn(
            id: _s(r['RcvHead_PackSlip']),
            company: _s(r['RcvHead_Company']),
            plant: _s(r['RcvHead_Plant']),
            vendorNum: _n(r['RcvHead_VendorNum']).toInt(),
            purPoint: _s(r['RcvHead_PurPoint']),
            poNum: _n(r['RcvHead_PONum']).toInt(),
            supplier: _s(r['VendorPP_Name']).isEmpty ? _s(r['Customer_Name']) : _s(r['VendorPP_Name']),
            dock: _s(r['RcvHead_VS_GateEntryNumber_c']),
            head: {for (final e in r.entries) if (e.key.startsWith('RcvHead_VS_')) e.key.substring(8): e.value},
          ),
      ];

  /// M06: ASN lines (VSApp_ASNDetails) with the supplier UOM from POSvc/GetByID
  /// (best effort: without it lines show our UOM and no toggle, as v1).
  Future<List<AsnLine>> lines(Asn a) async {
    final out = [
      for (final r in _rows(await _epicor.get('$_baq/VSApp_ASNDetails($_co)?${_q({'pr_PONum': a.poNum})}')))
        AsnLine(
          poNum: _n(r['PODetail_PONUM']).toInt(),
          poLine: _n(r['PODetail_POLine']).toInt(),
          poRel: _n(r['PORel_PORelNum']).toInt(),
          part: _s(r['CustXPrt_PartNum']),
          desc: _s(r['PODetail_LineDesc']),
          uom: _s(r['PODetail_IUM']),
          lot: _s(r['PODetail_VS_LotNum_c']),
          batch: _s(r['PODetail_VS_BatchNum_c']),
          revision: _s(r['PODetail_RevisionNum']),
          qr: _s(r['Calculated_ProductQR']),
          orderQty: _n(r['PODetail_OrderQty']),
          receivedQty: _n(r['Calculated_ReceiptQty']),
        ),
    ];
    try {
      final po = (((await _epicor.get('/api/v1/Erp.BO.POSvc/GetByID?${_q({'poNum': a.poNum})}'))['returnObj']?['PODetail']) as List? ?? const []).cast<Map<String, dynamic>>();
      for (final l in out) {
        final d = po.where((d) => _n(d['POLine']).toInt() == l.poLine).firstOrNull;
        if (d == null) continue;
        l.supplierUom = _s(d['PUM']);
        l.factor = supplierToOur(d);
      }
    } on EpicorError catch (e) {
      debugPrint('PO UOM lookup failed: ${e.message}');
    }
    return out;
  }

  /// Our units per supplier unit for one PO line (v1 SupplierToOurFactor).
  static double supplierToOur(Map d) {
    final cv = _n(d['CalcVendQty']), co = _n(d['CalcOurQty']);
    if (cv > 0 && co > 0) return co / cv;
    final oq = _n(d['OrderQty']), xoq = _n(d['XOrderQty']);
    // ponytail: assumes the stock unit is the smaller one (KG < BAG), as v1.
    if (oq > 0 && xoq > 0 && oq != xoq) return (oq > xoq ? oq / xoq : xoq / oq);
    final f = _n(d['CalcPurchasingFactor']);
    if (f > 0) return _s(d['CalcPurchasingFactorDirection']).toUpperCase() == 'D' ? 1 / f : f;
    return 0;
  }

  /// M06 GRN lines: what is already posted on this receipt.
  Future<List<GrnLine>> received(Asn a) async => [
        for (final r in _rows(await _epicor.get('$_baq/VSApp_GetReceiptLines($_co)?${_q({'pr_Company': _co, 'pr_Packslip': a.id, 'pr_Plant': _plant, 'pr_VendorNum': a.vendorNum})}')))
          GrnLine(
            packLine: _n(r['RcvDtl_PackLine']).toInt(),
            part: _s(r['CustXPrt_XPartNum']),
            desc: _s(r['RcvDtl_PartDescription']),
            uom: _s(r['RcvDtl_IUM']),
            bin: _s(r['RcvDtl_BinNum']),
            pcid: _s(r['RcvDtl_PCID']),
            lot: _s(r['RcvDtl_LotNum']),
            qty: _n(r['RcvDtl_OurQty']),
          ),
      ];

  Future<List<String>> _codes(String baq) async => [for (final r in _rows(await _epicor.get('$_baq/$baq($_co)?${_q({'pr_Company': _co})}'))) _s(r['UDCodes_CodeDesc'])];
  Future<List<String>> qualityReasons() => _codes('VSApp_QualityReason');
  Future<List<String>> rejectReasons() => _codes('VSApp_VehicleRejectionReason');

  /// Pallet types with the next free pallet ID of each: (description, PCID).
  Future<List<(String, String)>> palletTypes() async => [
        for (final r in _rows(await _epicor.get('$_baq/VSApp_GetPCIDSelection($_co)?${_q({'pr_Plant': _plant})}')))
          if (_s(r['Calculated_TopPCID']).isNotEmpty) (_s(r['PkgControl_PkgControlIDDesc']), _s(r['Calculated_TopPCID'])),
      ];

  /// Warehouses a worker can pick, default receiving warehouse first.
  Future<List<String>> warehouses() async {
    final (all, def) = await (_epicor.get('$_baq/VS_StockStatus_warehse_App'), _epicor.get('$_baq/VSApp_GetDefaultWhsCodeForGRN')).wait;
    final d = _rows(def).map((r) => _s(r['PlantConfCtrl_DefRcvWhse'])).where((s) => s.isNotEmpty).firstOrNull;
    return {?d, for (final r in _rows(all)) _s(r['Warehse_WarehouseCode'])}.where((s) => s.isNotEmpty).toList();
  }

  /// v1 named it "next lot" but only read Calculated_MaxLotNum; next = max + 1.
  Future<String> nextLot(String part) async {
    final r = _rows(await _epicor.get('$_baq/VSApp_GetNextLot($_co)?${_q({'pr_PartNum': part})}')).firstOrNull;
    return r == null ? '' : '${_n(r['Calculated_MaxLotNum']).toInt() + 1}';
  }

  /// Receipt attachments (ReceiptSvc/GetByID → RcvHeadAttch; v1 found the
  /// OData RcvHeadAttches filter unreliable).
  Future<List<Attachment>> attachments(Asn a) async => [
        for (final r in ((await _getById(a.keys))['RcvHeadAttch'] as List? ?? const []).cast<Map>())
          Attachment(_n(r['XFileRefNum']).toInt(), _s(r['FileName']).split(RegExp(r'[\\/]')).last, _s(r['DrawDesc'])),
      ];

  Future<Uint8List> download(Attachment a) => _files.download(a.xFileRefNum);

  Future<Map> _getById(Map p) async =>
      ((await _epicor.get('$_rcv/GetByID?${_q({'vendorNum': p['vendorNum'], 'purPoint': p['purPoint'] ?? '', 'packSlip': p['packSlip']})}'))['returnObj'] as Map?) ?? const {};

  // ---------------- queued writes ----------------

  /// Queue payloads (kind `grn`). [post] runs them.
  static Map<String, dynamic> lineJob(Asn a, AsnLine l, ReceiveInput i) => {
        'op': 'line', ...a.keys,
        'line': {'poNum': l.poNum, 'poLine': l.poLine, 'poRel': l.poRel, 'part': l.part, 'desc': l.desc, 'ium': l.uom, 'lot': l.lot, 'revision': l.revision, 'orderQty': l.orderQty},
        'qty': i.qty, 'our': i.ourBasis, 'bin': i.bin, 'pcid': i.pcid, 'whse': i.warehouse, 'hold': i.hold, 'reason': i.reason, 'remarks': i.remarks,
      };
  static Map<String, dynamic> editJob(Asn a, GrnLine g, int qty) => {'op': 'edit', ...a.keys, 'packLine': g.packLine, 'qty': qty};
  static Map<String, dynamic> deleteJob(Asn a, GrnLine g) => {'op': 'delete', ...a.keys, 'packLine': g.packLine};
  static Map<String, dynamic> infoJob(Asn a, Map<String, dynamic> fields) => {'op': 'info', ...a.keys, 'fields': fields};
  static Map<String, dynamic> completeJob(Asn a, String user) => {'op': 'complete', ...a.keys, 'user': user, 'fields': completeFields(a.head)};
  static Map<String, dynamic> photoJob(Asn a, String code, String label, String path) => {'op': 'photo', ...a.keys, 'code': code, 'label': label, 'path': path};

  static const checks = {
    'VS_VehicleCondition_c': 'Vehicle in good condition',
    'VS_VehicleClean_c': 'Vehicle is clean',
    'VS_TempSettingCorrect_c': 'Temperature setting correct',
    'VS_CargoSecured_c': 'Cargo secured',
    'VS_CargoClean_c': 'Cargo clean',
    'VS_NoProductColoaded_c': 'No other product loaded with it',
    'VS_CargoLabelled_c': 'Cargo labelled',
    'VS_ShippersIntact_c': 'Shippers intact',
  };

  /// v1 GRNEntry submit: checklist as it stands, dock-out now. Unlike v1 the
  /// vehicle reject/cancel fields are left alone instead of reset to false.
  static Map<String, dynamic> completeFields(Map<String, dynamic> h) => {
        'VS_FirstTemp_c': h['VS_FirstTemp_c'],
        'VS_LastTemp_c': h['VS_LastTemp_c'],
        'VS_DockInTime_c': h['VS_DockInTime_c'] ?? DateTime.now().toIso8601String(),
        'VS_DockOutTime_c': DateTime.now().toIso8601String(),
        'VS_DataLogger_c': h['VS_DataLogger_c'] ?? '',
        for (final k in checks.keys) k: h[k] == true,
      };

  static bool tempsMissing(Map h) => [h['VS_FirstTemp_c'], h['VS_LastTemp_c']].any((t) => t == null || '$t'.trim().isEmpty || _n(t) == 0);

  Future<void> post(Map<String, dynamic> p) => switch (p['op']) {
        'line' => _postLine(p),
        'edit' => _edit(p),
        'delete' => _epicor.delete('$_rcv/RcvDtls(${_key(p)},${p['packLine']})'),
        'info' => _epicor.patch('$_rcv/Receipts(${_key(p)})', p['fields'] as Map),
        'complete' => _complete(p),
        'photo' => _photo(p),
        _ => throw EpicorError('Unknown receiving job ${p['op']}.'),
      };

  /// v1 ASNDetailViewModel.SubmitCommandHandler.
  Future<void> _postLine(Map<String, dynamic> p) async {
    final l = p['line'] as Map;
    final bin = p['bin'] as String;
    var whse = p['whse'] as String?;
    if (whse != null) {
      final bins = _rows(await _epicor.get('$_baq/VS_AppWarhseCycle($_co)?${_q({'pr_WHS': whse, 'pr_PLANT': p['plant']})}'));
      if (!bins.any((b) => b['WhseBin_BinNum'] == bin)) throw EpicorError('Bin $bin is not in warehouse $whse. वर्तमान गोदाम में यह बिन उपलब्ध नहीं है।');
    } else {
      whse = _rows(await _epicor.get('$_baq/VSApp_GetWarehouseCodeForGRN($_co)?${_q({'pr_BinNum': bin, 'pr_Plant': p['plant']})}')).map((r) => _s(r['WhseBin_WarehouseCode'])).where((s) => s.isNotEmpty).firstOrNull;
      if (whse == null) throw EpicorError('Bin $bin has no warehouse in Epicor. Check the bin.');
    }
    // A pallet ID is unique, so if this PCID is already on the receipt for this
    // PO line, an earlier try was saved and its answer lost (issue #2).
    final pcid = _s(p['pcid']);
    if (pcid.isNotEmpty) {
      final already = ((await _getById(p))['RcvDtl'] as List? ?? const []).cast<Map>().any((r) =>
          _s(r['PCID']) == pcid && '${r['PONum']}' == '${l['poNum']}' && '${r['POLine']}' == '${l['poLine']}' && '${r['PORelNum']}' == '${l['poRel']}');
      if (already) return;
    }
    final got = _rows(await _epicor.get('$_baq/VSApp_ReceivedQtyonPOLines($_co)?${_q({'pr_Company': _co, 'pr_Plant': p['plant'], 'pr_POLine': l['poLine'], 'pr_PONum': l['poNum'], 'pr_PORelNum': l['poRel']})}'));
    final qty = '${p['qty']}';
    final row = await _epicor.post('$_rcv/RcvDtls', {
      'Company': p['company'], 'Received': false,
      // v1 compares the entered qty (whatever its UOM) with the order qty.
      'ReceivedComplete': (p['qty'] as num) + _n(got.firstOrNull?['Calculated_ReceivedQty']) == _n(l['orderQty']),
      'VendorNum': p['vendorNum'], 'PurPoint': p['purPoint'], 'PackSlip': p['packSlip'], 'PackLine': 0,
      'PartNum': l['part'], 'WareHouseCode': whse, 'BinNum': bin, 'OurQty': qty, 'IUM': l['ium'],
      'PONum': l['poNum'], 'POLine': l['poLine'], 'PORelNum': l['poRel'], 'PartDescription': l['desc'],
      'VendorQty': qty, 'PUM': l['ium'], 'LotNum': l['lot'], 'PCID': p['pcid'],
      'SupplierUnInvcReceiptQty': qty, 'OurUnInvcReceiptQty': qty, 'InputOurQty': qty, 'Plant': p['plant'], 'RowMod': 'A',
      'VS_Quality_c': p['hold'], 'VS_QualityReason_c': p['reason'], 'VS_Remarks_c': p['remarks'], 'VS_TranFrm_c': 'WMSAPP', 'RevisionNum': l['revision'],
    });
    // Two UOMs (1 BAG = 20 KG): the create stored the same number in both,
    // so let Epicor convert and patch the pair. The line already exists, so a
    // failure here must not fail the job (a retry would post it twice); v1 warned.
    if (row is! Map) return;
    final pum = _s(row['POPUM']), ium = _s(row['POIUM']);
    if (pum.isEmpty || ium.isEmpty || pum.toUpperCase() == ium.toUpperCase()) return;
    try {
      await _convertAndPatch({...row, 'PUM': pum}, qty, our: p['our'] == true);
    } on EpicorError catch (e) {
      // ponytail: silent like v1's best-effort; the line shows in GRN lines to fix by hand.
      debugPrint('GRN UOM conversion failed for ${p['packSlip']}: ${e.message}');
    }
  }

  /// v1 GRNLinesViewModel submit: qty is in our UOM; convert when the line has two UOMs.
  Future<void> _edit(Map<String, dynamic> p) async {
    final qty = '${p['qty']}';
    final row = ((await _getById(p))['RcvDtl'] as List? ?? const []).cast<Map>().where((r) => _n(r['PackLine']).toInt() == p['packLine']).firstOrNull;
    final pum = _s(row?['PUM']);
    if (row != null && pum.isNotEmpty && pum.toUpperCase() != _s(row['IUM']).toUpperCase()) return _convertAndPatch(row, qty, our: true, keepUom: true);
    await _epicor.patch('$_rcv/RcvDtls(${_key(p)},${p['packLine']})', {'OurQty': qty, 'InputOurQty': qty, 'VendorQty': qty, 'SupplierUnInvcReceiptQty': qty, 'OurUnInvcReceiptQty': qty});
  }

  /// GetDtlQtyInfo (our qty in) or GetDtlVenQtyInfo (supplier qty in), then
  /// PATCH the converted OurQty/VendorQty pair onto the RcvDtl row.
  Future<void> _convertAndPatch(Map row, String qty, {required bool our, bool keepUom = false}) async {
    final r = {for (final e in row.entries) if (!'${e.key}'.startsWith('odata.')) '${e.key}': e.value, 'QtyOption': our ? 'Our' : 'Supplier'};
    if (_s(r['RowMod']).isEmpty) r['RowMod'] = 'U';
    final keys = {'vendorNum': r['VendorNum'], 'purPoint': r['PurPoint'] ?? '', 'packSlip': r['PackSlip'], 'packLine': r['PackLine']};
    final res = our
        ? await _epicor.post('$_rcv/GetDtlQtyInfo', {...keys, 'inputOurQty': qty, 'inputIUM': '', 'whichField': 'QTY', 'ds': receiptDs({'RcvDtl': [r]})})
        : await _epicor.post('$_rcv/GetDtlVenQtyInfo', {...keys, 'vendorQty': qty, 'ds': receiptDs({'RcvDtl': [r]})});
    final c = ((res['parameters']?['ds'] ?? res['returnObj'])?['RcvDtl'] as List?)?.firstOrNull as Map?;
    if (c == null) throw const EpicorError('Epicor could not convert the quantity.');
    final ourQty = _s(c['OurQty']), venQty = _s(c['VendorQty']);
    await _epicor.patch('$_rcv/RcvDtls(${_key({'company': r['Company'], 'vendorNum': r['VendorNum'], 'purPoint': _s(r['PurPoint']), 'packSlip': r['PackSlip']})},${r['PackLine']})', {
      'OurQty': ourQty,
      'InputOurQty': _s(c['InputOurQty']).isEmpty ? ourQty : _s(c['InputOurQty']),
      'VendorQty': venQty,
      'SupplierUnInvcReceiptQty': venQty,
      'OurUnInvcReceiptQty': ourQty,
      if (!keepUom) ...{'IUM': c['IUM'], 'PUM': c['PUM']},
    });
  }

  /// v1 GRNEntry submit: save the header, then only if every PO line is fully
  /// received assign the legal (GRN) number and flag the receipt received.
  Future<void> _complete(Map<String, dynamic> p) async {
    await _epicor.patch('$_rcv/Receipts(${_key(p)})', p['fields'] as Map);
    final lines = _rows(await _epicor.get('$_baq/VSApp_ASNDetails($_co)?${_q({'pr_PONum': p['poNum']})}'));
    if (lines.isEmpty) throw const EpicorError('Epicor has no lines for this ASN.');
    if (lines.any((r) => _n(r['PODetail_OrderQty']) != _n(r['Calculated_ReceiptQty']))) {
      throw const EpicorError('GRN qty does not match the ASN qty. The checklist is saved; ask the office to approve the GRN.');
    }
    await _epicor.post('$_rcv/AssignLegalNumber', {
      'vendorNum': p['vendorNum'], 'purPoint': p['purPoint'], 'packSlip': p['packSlip'], 'checkforManualPrompt': true,
      'ds': {'RcvHead': [{'Company': p['company'], 'VendorNum': p['vendorNum'], 'PurPoint': p['purPoint'], 'PackSlip': p['packSlip']}]},
    });
    await _epicor.patch('$_rcv/Receipts(${_key(p)})', {'SaveForInvoicing': true, 'ReceivePerson': p['user'], 'Received': true});
  }

  /// v1 AttachmentUploadService: store the file, then attach it to RcvHead via
  /// UpdateMaster. v1 wrapped photos in a PDF; v2 sends the JPEG as is.
  Future<void> _photo(Map<String, dynamic> p) async {
    final f = File(p['path'] as String);
    if (!f.existsSync()) throw const EpicorError('The photo is no longer on this device. Take it again.');
    final ext = f.path.contains('.') ? f.path.split('.').last.toLowerCase() : 'jpg';
    final d = DateTime.now();
    final day = '${d.year}${'${d.month}'.padLeft(2, '0')}${'${d.day}'.padLeft(2, '0')}';
    final path = await _files.upload(parentTable: 'RcvHead', name: (n) => '${p['packSlip']}-${p['code']}-${'$n'.padLeft(2, '0')}-$day.$ext', bytes: await f.readAsBytes());
    await _epicor.post('$_rcv/UpdateMaster', {
      'RunChkLCAmtBeforeUpdate': true, 'RunChkHdrBeforeUpdate': true,
      'ipVendorNum': p['vendorNum'], 'ipPurPoint': p['purPoint'], 'ipPackSlip': p['packSlip'], 'ipPackLine': '0',
      'lRunChkDtl': true, 'lRunChkDtlCompliance': true, 'lRunCheckCompliance': false, 'lRunPreUpdate': true, 'lRunCreatePartLot': false,
      'partNum': '', 'lotNum': '', 'lOkToUpdate': true,
      'ds': receiptDs({
        'RcvHeadAttch': [
          {
            'Company': p['company'], 'VendorNum': p['vendorNum'], 'PurPoint': p['purPoint'], 'PackSlip': p['packSlip'],
            'DrawingSeq': 0, 'XFileRefNum': 0, 'SysRevID': 0, 'SysRowID': _zero, 'ForeignSysRowID': _zero,
            'DrawDesc': p['label'], 'FileName': path, 'PDMDocID': '', 'DocTypeID': 'AP', 'RowMod': 'A',
          },
        ],
      }),
    });
    try {
      await f.delete(); // uploaded; the device copy is no longer needed (issue #11)
    } on FileSystemException {/* best effort */}
  }

  static const _zero = '00000000-0000-0000-0000-000000000000';
  static const _tables = ['PendingRcvDtl', 'RcvDtlAttrValueSet', 'LegalNumGenOpts', 'RcvDtl', 'RcvDtlAttch', 'RcvDtlTax', 'RcvDuty', 'RcvHead', 'RcvHeadAttch', 'RcvHeadTax', 'RcvMisc', 'RcvMiscTax', 'SelectedSerialNumbers', 'SNFormat', 'SupplierXRef'];

  /// The Receipt tableset with only [rows] filled, the shape Epicor's web client posts.
  static Map<String, dynamic> receiptDs([Map<String, List> rows = const {}]) => {for (final t in _tables) t: rows[t] ?? []};
}
