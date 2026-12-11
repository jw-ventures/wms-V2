import 'dart:math';

import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/queue.dart';
import '../../../core/session_store.dart';

/// M10 Move stock against Epicor, same calls as v1 LocationTransfer,
/// PalletTransfer and ExBondTransfer (see docs/epicor-api-map.md).
/// Lookups are live; every post goes through the offline queue as kind
/// `move` and lands in [post], which picks the sequence by `op`.
class MoveRepo {
  MoveRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;

  Future<List<Map<String, dynamic>>> _baq(String name, Map<String, String> q) async =>
      baqRows(await _epicor.get('/api/v1/BaqSvc/$name($_co)?${Uri(queryParameters: q).query}'));

  // ---------- lookups ----------

  /// Location tab: what is on a pallet and where it is (VSApp_PCIDDetails).
  Future<Pallet> pallet(String pcid) async {
    final r = await _baq('VSApp_PCIDDetails', {'pr_PCID': pcid, 'pr_Plant': _plant});
    if (r.isEmpty) throw EpicorError('No pallet $pcid in Epicor. Check the label.');
    final h = r.first;
    return Pallet(pcid, asStr(h['PkgControlHeader_WarehouseCode']), asStr(h['PkgControlHeader_BinNum']), asStr(h['Warehse_VS_WarehouseType_c']), [
      for (final i in r) PalletItem(asStr(i['PkgControlItem_ItemPartNum']), asStr(i['PkgControlItem_ItemPartDesc']), asStr(i['PkgControlItem_ItemLotNum']), asStr(i['PkgControlItem_ItemIUM']), asNum(i['PkgControlItem_ItemQuantity'])),
    ]);
  }

  /// Pallet tab, pallet → pallet: the source pallet's contents (PkgControlIDMaintSvc).
  Future<Pallet> palletContents(String pcid) async {
    final j = await _epicor.post('/api/v1/Erp.BO.PkgControlIDMaintSvc/GetPkgControlHdrByID2',
        {'pcid': pcid, 'excludeInventory': false, 'excludeHistory': false, 'excludeStaged': false, 'combineWhenInventoryAndStaged': true});
    final h = (j['returnObj']?['PkgControlHeaderMerged'] as List?)?.firstOrNull as Map?;
    final items = (j['returnObj']?['PkgControlItemMerged'] as List?) ?? const [];
    if (h == null || items.isEmpty) throw EpicorError('Pallet $pcid is empty or not in Epicor.');
    return Pallet(pcid, asStr(h['WarehouseCode']), asStr(h['BinNum']), asStr(h['WhseDesc']), [
      for (final i in items) PalletItem(asStr(i['ItemPartNum']), asStr(i['ItemPartDesc']), asStr(i['ItemLotNum']), asStr(i['ItemIUM']), asNum(i['ItemQuantity'])),
    ]);
  }

  /// Pallet tab, product → pallet: loose stock for a product QR (VSApp_GetProductDetails).
  Future<StockLine> product(String qr) async {
    final r = await _baq('VSApp_GetProductDetails', {'pr_ProductQR': qr, 'pr_Plant': _plant});
    if (r.isEmpty) throw EpicorError('No stock found for $qr.');
    final p = r.first; // v1 also took the first row
    return StockLine(asStr(p['PartBin_PartNum']), asStr(p['Part_PartDescription']), asStr(p['PartBin_LotNum']), asStr(p['PartBin_DimCode']), asStr(p['PartBin_WarehouseCode']), asStr(p['PartBin_BinNum']), asNum(p['PartBin_OnhandQty']));
  }

  /// Ex-bond: BOE search as the user types (VSAPP_BoeNoSugg).
  Future<List<Boe>> boes(String text) async => [
        for (final r in await _baq('VSAPP_BoeNoSugg', {'pr_SearchBOE': text}))
          Boe(asStr(r['UD21_Company']), [asStr(r['UD21_Key1']), asStr(r['UD21_Key2']), asStr(r['UD21_Key3']), asStr(r['UD21_Key4'])], asStr(r['UD21_Character03']), asNum(r['UD21_Number20']), r['UD21_CheckBox02'] == true),
      ];

  /// Ex-bond: pallets still in bond under an in-bond BOE (VSApp_BondedPallets).
  Future<List<BondedPallet>> bonded(String boe) async => [
        for (final r in await _baq('VSApp_BondedPallets', {'pr_BOE': boe, 'pr_Plant': _plant}))
          BondedPallet(asStr(r['PartBin_PCID']), asStr(r['PartBin_PartNum']), asStr(r['CustXPrt_PartDescription']), asStr(r['PartBin_WarehouseCode']), asStr(r['PartBin_BinNum']), asNum(r['PartBin_OnhandQty']), asStr(r['Vendor_Name'])),
      ];

  // ---------- queue payloads ----------

  static Map<String, dynamic> locationJob(Pallet p, String to) =>
      {'op': 'location', 'pcid': p.pcid, 'whse': p.whse, 'bin': p.bin, 'type': p.whseType, 'to': to, 'date': today()};
  static Map<String, dynamic> productJob(StockLine l, num qty, String dest) =>
      {'op': 'product', 'part': l.part, 'whse': l.whse, 'bin': l.bin, 'lot': l.lot, 'dim': l.dim, 'qty': qty, 'dest': dest};
  static Map<String, dynamic> palletJob(Pallet src, PalletItem i, num qty, String dest) =>
      {'op': 'pallet', 'source': src.pcid, 'dest': dest, 'whse': src.whse, 'bin': src.bin, 'part': i.part, 'desc': i.desc, 'lot': i.lot, 'uom': i.uom, 'qty': i.qty, 'move': qty};
  static Map<String, dynamic> exBondJob(Boe b, BondedPallet p, String to) =>
      {'op': 'exbond', 'doc': b.doc, 'boe': b.boe, 'pcid': p.pcid, 'whse': p.whse, 'bin': p.bin, 'to': to, 'date': today()};
  static Map<String, dynamic> boeJob(Boe b, num remaining) => {'op': 'boe', 'company': b.company, 'keys': b.keys, 'remaining': remaining.round()};

  /// Offline-queue handler for kind `move`.
  Future<void> post(Map<String, dynamic> p) => switch (p['op']) {
        'location' => _location(p),
        'product' => _productToPallet(p),
        'pallet' => _palletToPallet(p),
        'exbond' => _exBond(p),
        'boe' => _boe(p),
        _ => throw EpicorError('Unknown move ${p['op']}.'),
      };

  Future<String> warehouse(String bin, [String type = '']) async {
    final r = await _baq('VSApp_GetWarehouseCode', {'pr_BinNum': bin, 'pr_Plant': _plant, if (type.isNotEmpty) 'pr_WarehouseType': type});
    final w = asStr(r.firstOrNull?['WhseBin_WarehouseCode']);
    if (w.isEmpty) throw EpicorError("Bin $bin isn't in Epicor${type.isEmpty ? '' : ' for $type'}. Scan another bin.");
    return w;
  }

  Future<void> _location(Map<String, dynamic> p) async => invTransfer(_epicor,
      company: _co, plant: _plant, date: p['date'] as String, pcid: p['pcid'] as String, fromWhse: p['whse'] as String, fromBin: p['bin'] as String,
      toWhse: await warehouse(p['to'] as String, p['type'] as String), toBin: p['to'] as String, ref: 'Location Transfer');

  // ---------- pallet build / split (PkgControlIDBuildSplitMergeSvc) ----------

  static const _bsm = '/api/v1/Erp.BO.PkgControlIDBuildSplitMergeSvc';
  static const _noSn = {'SelectedSerialNumbers': [], 'SNFormat': []};
  Future<Map> _row(String call, String table, [Map<String, dynamic> extra = const {}]) async {
    final j = await _epicor.post('$_bsm/$call', {'ds': {..._noSn, table: [], '${table}Item': []}, ...extra});
    return Map.of(((j['parameters']?['ds']?[table]) as List?)?.firstOrNull as Map? ?? (throw const EpicorError('Epicor could not start the pallet move. Try again.')));
  }

  /// Validated destination header: OnChangeDestPCID, then the pallet's own
  /// warehouse/bin if it already has one, else where the stock comes from.
  Future<Map> _dest(String dest, String whse, String bin) async {
    final t = await _row('GetNewPCIDDestination', 'PCIDBuildSplitMergeDest');
    final j = await _epicor.post('$_bsm/OnChangeDestPCID', {
      'newDestPCID': dest,
      'getPCIDContents': true,
      'destDS': {..._noSn, 'PCIDBuildSplitMergeDest': [{...t, 'WarehouseCode': whse, 'RowMod': 'A'}], 'PCIDBuildSplitMergeDestItem': []},
      'ds': {},
    });
    final d = Map.of((j['parameters']?['destDS']?['PCIDBuildSplitMergeDest'] as List?)?.firstOrNull as Map? ?? (throw EpicorError("Pallet $dest can't take stock.")));
    final h = await _epicor.post('/api/v1/Erp.BO.PkgControlIDMaintSvc/GetPkgControlHdrByID2',
        {'pcid': dest, 'excludeInventory': false, 'excludeHistory': false, 'excludeStaged': false, 'combineWhenInventoryAndStaged': true});
    final hdr = (h['returnObj']?['PkgControlHeaderMerged'] as List?)?.firstOrNull as Map?;
    if (asStr(hdr?['WarehouseCode']).isNotEmpty && asStr(hdr?['BinNum']).isNotEmpty) {
      d['WarehouseCode'] = hdr!['WarehouseCode'];
      d['BinNum'] = hdr['BinNum'];
    } else {
      if (asStr(d['BinNum']).isEmpty) d['BinNum'] = bin;
      if (asStr(d['WarehouseCode']).isEmpty) d['WarehouseCode'] = whse;
    }
    return d;
  }

  static Map<String, dynamic> _destHead(Map d, String dest) => {
        for (final k in ['Company', 'PkgControlStatus', 'PkgControlIDCode', 'PkgCode', 'WarehouseCode', 'PreviousPCID', 'Plant', 'BinNum']) k: d[k],
        'PCID': dest,
        'RowMod': 'A',
      };

  Future<void> _negTest(Map<String, dynamic> body, {required bool byAction}) async {
    final r = (await _epicor.post('$_bsm/NegativeInventoryTest', {'attributeSetID': 0, 'dimConvFactor': 1, ...body}))['parameters'] as Map? ?? {};
    // v1: product→pallet stops on any message, pallet→pallet only when Epicor names an action.
    if (asStr(byAction ? r['negativeQuantityAction'] : r['message']).isNotEmpty) throw EpicorError(asStr(r['message']).isEmpty ? 'Not enough stock to move.' : asStr(r['message']), detail: 'NegativeInventoryTest');
  }

  Future<void> _productToPallet(Map<String, dynamic> p) async {
    final whse = p['whse'] as String, qty = p['qty'] as num;
    await _row('GetNewPCIDSource', 'PCIDBuildSplitMergeSource', {'clearWarehouse': false});
    final t = await _epicor.post('$_bsm/GetNewPCIDPart', {'ds': {..._noSn, 'PCIDBuildSplitMergeSourcePart': []}});
    Map part = {...(t['parameters']?['ds']?['PCIDBuildSplitMergeSourcePart'] as List?)?.firstOrNull as Map? ?? (throw const EpicorError('Epicor could not start the pallet move. Try again.')), 'WarehouseCode': whse};
    // Epicor fills in the part row field by field, exactly as v1 did.
    Future<void> step(String call, String what, Map<String, dynamic> args) async {
      final r = await _epicor.post('$_bsm/$call', {...args, 'sourcePartDS': {..._noSn, 'PCIDBuildSplitMergeSourcePart': [{...part, 'RowMod': 'A'}]}, 'ds': {}});
      part = (r['parameters']?['sourcePartDS']?['PCIDBuildSplitMergeSourcePart'] as List?)?.firstOrNull as Map? ?? (throw EpicorError('Epicor did not accept the $what.'));
    }

    await step('OnChangeSourcePartNum', 'part', {'newSourcePartNum': p['part'], 'newSourceWarehouseCode': whse});
    await step('OnChangeSourcePartBinNum', 'bin', {'newSourceBinNum': p['bin'], 'newSourceWarehouseCode': part['WarehouseCode']});
    await step('OnChangeSourcePartLotNum', 'lot', {'newSourceLotNum': p['lot']});
    await step('OnChangeSourceQty', 'quantity', {'sourceQuantity': '$qty'});
    await _negTest({'partNum': p['part'], 'warehouseCode': whse, 'binNum': p['bin'], 'lotNum': p['lot'], 'pcid': '', 'dimCode': p['dim'], 'quantity': qty}, byAction: false);
    final dest = p['dest'] as String;
    final d = await _dest(dest, whse, asStr(part['BinNum']));
    await _epicor.post('$_bsm/AddPartToPCIDAndRefreshDest', {
      'sourceDS': {
        'PCIDBuildSplitMergeSourcePart': [
          {for (final k in ['Company', 'Plant', 'PartNum', 'PartDescription', 'BinNum', 'LotNum', 'SourceQuantity', 'WarehouseCode', 'SourceUOM']) k: part[k], 'RowMod': 'A'},
        ],
      },
      'destDS': {
        'PCIDBuildSplitMergeDest': [_destHead(d, asStr(d['PCID']))],
        'PCIDBuildSplitMergeDestItem': [
          {
            'Company': d['Company'], 'PCID': dest, 'PCIDItemSeq': 0, 'ItemPCID': dest, 'ItemPartNum': part['PartNum'], 'ItemPartDesc': part['PartDescription'],
            'ItemLotNum': part['LotNum'], 'ItemIUM': part['SourceUOM'], 'PrevItemPCID': '', 'SelectedForAction': true, 'MoveQuantity': qty, 'RowMod': 'A',
          },
        ],
      },
      'destPCID': dest,
      'warehouseCode': d['WarehouseCode'],
    });
  }

  /// One item per job, so a retry never moves an item twice (v1 looped all items in one go).
  Future<void> _palletToPallet(Map<String, dynamic> p) async {
    final src = p['source'] as String, dest = p['dest'] as String, move = p['move'] as num;
    final d = await _dest(dest, p['whse'] as String, p['bin'] as String);
    final t = await _row('GetNewPCIDSource', 'PCIDBuildSplitMergeSource', {'clearWarehouse': false});
    final j = await _epicor.post('$_bsm/OnChangeSourcePCID', {
      'newSourcePCID': src,
      'getPCIDContents': true,
      'sourceDS': {..._noSn, 'PCIDBuildSplitMergeSource': [{...t, 'WarehouseCode': p['whse'], 'RowMod': 'A'}], 'PCIDBuildSplitMergeSourceItem': []},
      'ds': {},
    });
    final v = (j['parameters']?['sourceDS']?['PCIDBuildSplitMergeSource'] as List?)?.firstOrNull as Map? ?? (throw EpicorError("Pallet $src can't give stock."));
    final match = ((j['parameters']?['sourceDS']?['PCIDBuildSplitMergeSourceItem'] as List?) ?? const []).cast<Map>().where((i) => i['ItemPartNum'] == p['part'] && i['ItemLotNum'] == p['lot']).firstOrNull;
    await _negTest({'partNum': p['part'], 'warehouseCode': v['WarehouseCode'], 'binNum': v['BinNum'], 'lotNum': p['lot'], 'pcid': src, 'dimCode': p['uom'], 'quantity': move}, byAction: true);
    await _epicor.post('$_bsm/MoveFromSourcePCIDToDestPCIDAndRefresh', {
      'sourceDS': {
        'PCIDBuildSplitMergeSource': [
          {for (final k in ['Company', 'WarehouseCode', 'Plant', 'PCID', 'PkgControlIDCode', 'PkgControlStatus', 'PkgCode', 'BinNum', 'PreviousPCID', 'BinNumEnabled']) k: v[k], 'RowMod': 'A'},
        ],
        'PCIDBuildSplitMergeSourceItem': [
          {
            'Company': v['Company'], 'PCID': src, 'PCIDItemSeq': match?['PCIDItemSeq'] ?? 0, 'ItemPCID': '', 'ItemPartNum': p['part'], 'ItemPartDesc': p['desc'], 'ItemLotNum': p['lot'],
            'ItemIUM': p['uom'], 'ItemQuantity': match?['ItemQuantity'] ?? p['qty'], 'PrevItemPCID': '', 'SelectedForAction': true, 'MoveQuantity': move, 'RowMod': 'U',
          },
        ],
      },
      'destDS': {..._noSn, 'PCIDBuildSplitMergeDest': [_destHead(d, dest)], 'PCIDBuildSplitMergeDestItem': []},
      'ds': {},
    });
  }

  // ---------- ex-bond ----------

  Future<void> _exBond(Map<String, dynamic> p) async {
    final chk = await _baq('VSApp_CheckExBOE', {'ExBondBOE': p['doc'] as String});
    if (chk.isEmpty) throw const EpicorError('Epicor could not check the ex-bond document. Try again.');
    if (asStr(chk.first['UD21_Character03']) != p['boe']) throw EpicorError("Ex-bond document ${p['doc']} doesn't belong to in-bond BOE ${p['boe']}.");
    final pcid = p['pcid'] as String, to = p['to'] as String;
    final toWhse = await warehouse(to);
    // On a retry the move may already be done and only the ex-bond stamp
    // failed: don't move the pallet again (issue #2).
    final there = await _baq('VS_CheckWhsQtyAvail', {'VS_WHS': toWhse, 'VS_BIN': to, 'VS_Plant': _plant, 'VS_PCID': pcid});
    if (there.isEmpty || asNum(there.first['PartBin_OnhandQty']) <= 0) {
      await _epicor.post('/api/v1/Erp.BO.InvTransferSvc/CommitTransfer', {
        'ds': {
          'InvTrans': [
            {
              'Company': _co, 'TranDate': p['date'], 'FromWarehouseCode': p['whse'], 'ToWarehouseCode': toWhse, 'FromBinNum': p['bin'], 'ToBinNum': to,
              'Plant': _plant, 'Plant2': _plant, 'TranReference': p['doc'], 'FromPlant': _plant, 'FromPlantTracking': true, 'ToPlant': _plant, 'ToPlantTracking': true,
              'TransferQty': 1, 'PCID': pcid, 'Source': 'STK-STK', 'SysRowID': _zero, 'RowMod': 'A',
            },
          ],
        },
      });
    }
    // Stamp the ex-bond document on the part transaction Epicor just wrote.
    final tran = (await _baq('VSApp_GetPCIDTranDetails', {'pr_PCID': pcid, 'pr_Plant': _plant})).firstOrNull ?? (throw EpicorError('Moved $pcid, but Epicor has no transaction to mark ex-bond. Tell your supervisor.'));
    await _epicor.patch('/api/v1/BaqSvc/VSApp_UpdatePartTran($_co)', {
      for (final k in ['PartTran_Company', 'PartTran_SysDate', 'PartTran_SysTime', 'PartTran_TranNum']) k: tran[k],
      'PartTran_VS_ExBondBOE_c': p['doc'],
      'RowMod': 'A',
      'SysRowID': _zero,
      'RowIdent': tran['RowIdent'],
    });
  }

  Future<void> _boe(Map<String, dynamic> p) {
    final k = (p['keys'] as List).cast<String>();
    return _epicor.post('/api/v1/Ice.BO.UD21Svc/UpdateExt', {
      'ds': {
        'UD21': [
          {'Company': p['company'], 'Key1': k[0], 'Key2': k[1], 'Key3': k[2], 'Key4': k[3], 'Number20': p['remaining'], 'RowMod': 'U'},
        ],
      },
      'continueProcessingOnError': false,
      'rollbackParentOnChildError': false,
    });
  }
}

// ---------- shared with put-away ----------

const _zero = '00000000-0000-0000-0000-000000000000';
String asStr(Object? v) => v == null ? '' : '$v';
num asNum(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;
List<Map<String, dynamic>> baqRows(dynamic j) => ((j is Map ? j['value'] : null) as List? ?? const []).cast<Map<String, dynamic>>();
String today() => DateTime.now().toIso8601String().substring(0, 10);

/// Whole-pallet bin move, the InvTransferSvc three-step v1 uses for put-away
/// and location moves: MasterInventoryBinTests → PreCommitTransfer →
/// CommitTransferAndUpdateHistory. Returns Epicor's history line.
Future<String> invTransfer(EpicorClient e,
    {required String company, required String plant, required String date, required String pcid, required String fromWhse, required String fromBin, required String toWhse, required String toBin, required String ref}) async {
  const svc = '/api/v1/Erp.Bo.InvTransferSvc'; // v1 spelling
  final id = _guid();
  final from = <String, dynamic>{
    'Company': company, 'TranDate': '${date}T00:00:00+05:30', 'FromWarehouseCode': fromWhse, 'FromWarehouseDesc': fromWhse, 'ToWarehouseCode': '', 'ToWarehouseDesc': '',
    'FromBinNum': fromBin, 'FromBinDesc': fromBin, 'ToBinNum': '', 'ToBinDesc': '', 'FromLotNumber': '', 'ToLotNumber': '', 'FromOnHandQty': 0, 'ToOnHandQty': 0,
    'Plant': plant, 'Plant2': plant, 'PartNum': '', 'TrackDimension': false, 'TrackSerialnumbers': false, 'TrackLots': false, 'PartDescription': '', 'SearchWord': '',
    'TranReference': ref, 'FromPlant': plant, 'FromPlantTracking': false, 'ToPlant': plant, 'ToPlantTracking': false, 'FromOnHandUOM': '', 'TransferQty': 1,
    'TransferQtyUOM': '', 'ToOnHandUOM': '', 'TrackingUOM': '', 'TrackingQty': 1, 'TranDocTypeID': 'StkTransfer', 'ToOrderNum': 0, 'ToOrderLine': 0, 'ToOrderRelNum': 0,
    'PCID': pcid, 'FSAAction': '', 'EpicorFSA': false, 'CallCode': '', 'ContractCode': '', 'WarrantyCode': '', 'ContractNum': 0, 'FSAEquipmentPartNum': '',
    'FSAEquipmentInstallID': 0, 'FSAServiceOrderNum': 0, 'FSAServiceOrderResourceNum': 0, 'Source': '', 'SysRowID': id, 'AttributeSetID': 0,
    'AttributeSetShortDescription': '', 'AttributeSetDescription': '', 'PartAttrClassID': '', 'PartTrackInventoryAttributes': false, 'PartTrackDimension': false,
    'EnableAttributeSetSearch': false, 'WarehouseFilterPartNum_Kinetic': '', 'WarehouseFilterPlant_Kinetic': plant, 'Key_Kinetic': pcid, 'DispNumberOfPieces': 0,
    'ToAttributeSetID': 0, 'PartSysRowID': _zero, 'RowMod': '',
  };
  final to = {...from, 'ToWarehouseCode': toWhse, 'ToWarehouseDesc': toWhse, 'ToBinNum': toBin, 'ToBinDesc': toBin, 'ToPlantTracking': true, 'RowMod': 'U'};
  final ds = {'InvTrans': [from, to], 'SNFormat': [], 'LegalNumGenOpts': [], 'Parts': [], 'SelectedSerialNumbers': [], 'TransferHistory': []};

  final t = (await e.post('$svc/MasterInventoryBinTests', {'ds': ds}))['parameters'] as Map? ?? const {};
  final stop = [for (final k in ['pcNeqQtyMessage', 'pcFromPCBinMessage', 'pcToPCBinMessage']) if (asStr(t[k]).isNotEmpty) asStr(t[k])];
  if (stop.isNotEmpty) throw EpicorError(stop.join(' '), detail: 'MasterInventoryBinTests');
  final pre = (await e.post('$svc/PreCommitTransfer', {'ds': t['ds'] ?? ds}))['parameters'] as Map? ?? const {};
  if (pre['requiresUserInput'] == true) throw const EpicorError('Epicor needs more input for this move. Call your supervisor.');
  final done = await e.post('$svc/CommitTransferAndUpdateHistory', {'ds': pre['ds'] ?? t['ds'] ?? ds});
  return asStr((done['parameters']?['ds']?['TransferHistory'] as List?)?.firstOrNull?['History']);
}

String _guid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256))
    ..[6] = 0x40 | r.nextInt(16)
    ..[8] = 0x80 | r.nextInt(64);
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Saves [payload] to the offline queue and tries it now. Returns the job if
/// it is still waiting (offline) or Epicor refused it; null once Epicor took it.
Future<Job?> sendJob(OfflineQueue q, String kind, String label, Map<String, dynamic> payload) async {
  final prefix = label.split(' ·').first;
  final before = (await q.jobsFor(prefix)).fold(0, (m, j) => max(m, j.id));
  await q.add(kind, label, payload);
  return (await q.jobsFor(prefix)).where((j) => j.id > before).lastOrNull;
}

// ---------- models ----------

class PalletItem {
  const PalletItem(this.part, this.desc, this.lot, this.uom, this.qty);
  final String part, desc, lot, uom;
  final num qty;
}

class Pallet {
  const Pallet(this.pcid, this.whse, this.bin, this.whseType, this.items);
  final String pcid, whse, bin, whseType;
  final List<PalletItem> items;
}

class StockLine {
  const StockLine(this.part, this.desc, this.lot, this.dim, this.whse, this.bin, this.onHand);
  final String part, desc, lot, dim, whse, bin;
  final num onHand;
}

/// One ex-bond document (UD21): [boe] is the in-bond BOE, [doc] the ex-bond doc (Key2),
/// [remaining] the qty still allowed, [any] = no qty limit (UD21 CheckBox02).
class Boe {
  const Boe(this.company, this.keys, this.boe, this.remaining, this.any);
  final String company, boe;
  final List<String> keys;
  final num remaining;
  final bool any;
  String get doc => keys[1];
}

class BondedPallet {
  const BondedPallet(this.pcid, this.part, this.desc, this.whse, this.bin, this.qty, this.vendor);
  final String pcid, part, desc, whse, bin, vendor;
  final num qty;
}

/// Sample-mode data (no Epicor): one pallet, one loose part, one bond.
abstract final class MoveSamples {
  static Pallet pallet(String pcid) => Pallet(pcid, 'C2', 'C2-A-11-C', 'Finished goods', const [
        PalletItem('JW-PT-88213', 'Hex bolt M10×40, zinc', 'L-2611', 'EA', 48),
        PalletItem('JW-PT-88220', 'Nut M10, nylon', 'L-2614', 'EA', 60),
      ]);
  static StockLine stock(String qr) => StockLine(qr.split('~').first, 'Hex bolt M10×40, zinc', 'L-2611', 'EA', 'C3', 'C3-B-32-B', 24);
  static const boes = [Boe('JWL', ['EXB-0091', 'EXB-0091', '', ''], 'BOE-778812', 96, false)];
  static const bonded = [
    BondedPallet('P-00590', 'JW-PT-90011', 'Pump seal kit', 'BND', 'BND-01-A', 40, 'Nova Pumps'),
    BondedPallet('P-00591', 'JW-PT-90014', 'Impeller 120 mm', 'BND', 'BND-01-B', 12, 'Nova Pumps'),
  ];
}
