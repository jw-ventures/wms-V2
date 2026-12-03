import '../../../core/epicor/epicor_client.dart';
import '../../../core/session_store.dart';

enum LookupKind { pallet, bin, part }

/// One stock row. VSApp_PartInfo and VS_StockStatus_NEW_App share most
/// column names; the fallbacks cover the ones that differ.
class BinStock {
  const BinStock({required this.part, this.desc = '', this.bin = '', this.warehouse = '', this.lot = '', this.batch = '', this.pcid = '', this.qty = 0, this.uom = '', this.customer = ''});
  final String part, desc, bin, warehouse, lot, batch, pcid, uom, customer;
  final double qty;

  factory BinStock.from(Map r) {
    String s(Object? v) => v == null ? '' : '$v';
    return BinStock(
      part: s(r['PartBin_PartNum']),
      desc: s(r['Part_PartDescription']),
      bin: s(r['PartBin_BinNum']),
      warehouse: s(r['PartBin_WarehouseCode'] ?? r['Warehse_Description']),
      lot: s(r['PartBin_LotNum']),
      batch: s(r['PartLot_Batch'] ?? r['Calculated_Batch']),
      pcid: s(r['PartBin_PCID']),
      qty: r['PartBin_OnhandQty'] is num ? (r['PartBin_OnhandQty'] as num).toDouble() : double.tryParse(s(r['PartBin_OnhandQty'])) ?? 0,
      uom: s(r['PartBin_DimCode']),
      customer: s(r['Customer1_Name']),
    );
  }
}

/// The pallet a product label sits on (VSApp_PCIDInfo).
class PalletInfo {
  const PalletInfo(this.pcid, this.status, this.bin);
  final String pcid, status, bin;
}

class Lookup {
  const Lookup(this.kind, this.code, this.rows, {this.pallet});
  final LookupKind kind;
  final String code;
  final List<BinStock> rows;
  final PalletInfo? pallet;

  double get total => rows.fold(0, (a, r) => a + r.qty);
  String get uom => rows.isEmpty ? '' : rows.first.uom;
}

/// Read-only stock lookups, the same BAQs v1 calls (docs/epicor-api-map.md).
/// Not signed in to Epicor (sample mode, tests) → sample rows.
class LookupRepo {
  LookupRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  bool get _live => _epicor.signedIn;
  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;

  /// `%20` for spaces, as v1's Uri.EscapeDataString (Dart's query encoder sends `+`).
  static String _q(Map<String, String> p) => p.entries.where((e) => e.value.isNotEmpty).map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
  Future<List<Map>> _rows(String path) async => ((await _epicor.get(path))?['value'] as List? ?? const []).cast<Map>();

  static const _param = {LookupKind.pallet: 'pr_PCID', LookupKind.bin: 'pr_BinNum', LookupKind.part: 'pr_ProductQR'};

  /// VSApp_PartInfo by pallet (pr_PCID), bin (pr_BinNum) or product QR (pr_ProductQR).
  Future<List<BinStock>> partInfo(LookupKind by, String code) async {
    if (!_live) return _sample(by, code);
    final rows = await _rows('/api/v1/BaqSvc/VSApp_PartInfo($_co)?${_q({_param[by]!: code, 'pr_Plant': _plant})}');
    return rows.map(BinStock.from).toList();
  }

  /// What a scanned code is: asks all three lookups at once and takes the
  /// first hit in the order pallet, bin, part. Null when nothing matches.
  // ponytail: 3 parallel BAQ calls per scan; add a code-pattern pre-filter if Epicor load matters.
  Future<Lookup?> resolve(String code) async {
    final hits = await Future.wait([for (final k in LookupKind.values) partInfo(k, code)]);
    final i = hits.indexWhere((h) => h.isNotEmpty);
    if (i < 0) return null;
    final kind = LookupKind.values[i];
    return Lookup(kind, code, hits[i], pallet: kind == LookupKind.part ? await palletOf(code) : null);
  }

  /// VSApp_PCIDInfo: the pallet holding this product label, if any. Best
  /// effort: the scan still shows without it.
  Future<PalletInfo?> palletOf(String productQr) async {
    if (!_live) return null;
    try {
      final r = (await _rows('/api/v1/BaqSvc/VSApp_PCIDInfo($_co)?${_q({'pr_ProductQR': productQr, 'pr_Plant': _plant})}')).firstOrNull;
      final pcid = '${r?['PkgControlHeader_PCID'] ?? ''}';
      return pcid.isEmpty ? null : PalletInfo(pcid, '${r!['PkgControlHeader_PkgControlStatus'] ?? ''}', '${r['PkgControlHeader_BinNum'] ?? ''}');
    } on Exception {
      return null;
    }
  }

  // ---------- M21 stock status filters ----------

  /// (warehouse code, description) from VS_StockStatus_warehse_App.
  Future<List<(String, String)>> warehouses() async {
    if (!_live) return const [('MAIN', 'Main warehouse'), ('BOND', 'Bonded')];
    return [for (final r in await _rows('/api/v1/BaqSvc/VS_StockStatus_warehse_App')) ('${r['Warehse_WarehouseCode']}', '${r['Warehse_Description'] ?? ''}')];
  }

  /// Customer names from VS_StockStatus_Cust_App.
  Future<List<String>> customers() async {
    if (!_live) return const ['Sample Customer A', 'Sample Customer B'];
    return [for (final r in await _rows('/api/v1/BaqSvc/VS_StockStatus_Cust_App')) '${r['Customer_Name']}'];
  }

  /// (part number, description) for one customer, from VS_StockStatus_Part_App.
  Future<List<(String, String)>> parts(String customer) async {
    if (!_live) return const [('JW-PT-88213', 'Hex bolt M10×40'), ('JW-PT-40211', 'Washer M10')];
    return [for (final r in await _rows('/api/v1/BaqSvc/VS_StockStatus_Part_App($_co)/?${_q({'VS_CustName': customer})}')) ('${r['Part_PartNum']}', '${r['Part_PartDescription'] ?? ''}')];
  }

  /// VS_StockStatus_NEW_App; empty filters are left out, as v1 does.
  Future<List<BinStock>> stock({String customer = '', String part = '', String warehouse = '', String batch = ''}) async {
    if (!_live) return _sampleStock.where((r) => (part.isEmpty || r.part == part) && (batch.isEmpty || r.batch == batch)).toList();
    final rows = await _rows('/api/v1/BaqSvc/VS_StockStatus_NEW_App($_co)/?${_q({'VS_CustName': customer, 'VS_PartNum': part, 'VS_Warehouse': warehouse, 'VS_Batch': batch})}');
    return rows.map(BinStock.from).toList();
  }

  // ---------- sample mode ----------

  static const _sampleStock = [
    BinStock(part: 'JW-PT-88213', desc: 'Hex bolt M10×40, zinc', bin: 'C3-B-32-A', lot: 'L-2611', batch: 'B-11', pcid: 'P-00412', qty: 40, uom: 'EA', customer: 'Sample Customer A'),
    BinStock(part: 'JW-PT-88213', desc: 'Hex bolt M10×40, zinc', bin: 'C3-B-32-B', lot: 'L-2611', batch: 'B-11', qty: 12, uom: 'EA', customer: 'Sample Customer A'),
    BinStock(part: 'JW-PT-88213', desc: 'Hex bolt M10×40, zinc', bin: 'C2-A-11-C', lot: 'L-2640', batch: 'B-12', qty: 48, uom: 'EA', customer: 'Sample Customer A'),
    BinStock(part: 'JW-PT-40211', desc: 'Washer M10', bin: 'C3-B-32-C', lot: 'L-2598', batch: 'B-09', qty: 18, uom: 'EA', customer: 'Sample Customer B'),
  ];

  static List<BinStock> _sample(LookupKind by, String code) {
    final c = code.toUpperCase();
    return switch (by) {
      LookupKind.pallet => c.startsWith('P-') ? _sampleStock.take(1).map((r) => BinStock(part: r.part, desc: r.desc, bin: 'DOCK 2 STAGING', lot: r.lot, pcid: c, qty: 48, uom: r.uom)).toList() : const [],
      LookupKind.bin => RegExp(r'^[A-Z0-9]+-[A-Z]-\d+').hasMatch(c) ? _sampleStock.where((r) => r.bin.startsWith(c)).toList() : const [],
      LookupKind.part => c.startsWith('JW-') ? _sampleStock.take(3).toList() : const [],
    };
  }
}
