import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/session_store.dart';

typedef Rec = Map<String, dynamic>;

/// One shipment (Epicor ShipHead, "pack") as the VSApp_* BAQs return it.
class Pack {
  const Pack({required this.no, required this.head, this.lines = const [], this.packed = const []});
  final int no;
  final Rec head; // VSApp_PackDetails: header, legal-number config, checklist fields
  final List<Rec> lines; // VSApp_PackLines: picked lines still to pack
  final List<Rec> packed; // VSApp_PackDetailInfo: ship lines already saved

  int get orderNum => ((lines.firstOrNull ?? packed.firstOrNull)?['OrderHed_OrderNum'] as num?)?.toInt() ?? 0;
  bool get tempsSet => PackRepo.temp(head['ShipHead_VS_FirstTemp_c']) && PackRepo.temp(head['ShipHead_VS_LastTemp_c']);
}

/// Pack and ship on Epicor, same calls as v1 AssignedPack / PackEntry /
/// PackDetail 1–3 / AdditionalPackInfo / ShipmentChecklist (docs/epicor-api-map.md).
class PackRepo {
  PackRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;

  static double n(Object? v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim()) ?? 0;
  static bool temp(Object? v) => '${v ?? ''}'.trim().isNotEmpty && n(v) != 0; // v1: not empty, not 0.00
  static List<Rec> _rows(dynamic j) => ((j is Map ? j['value'] : null) as List? ?? const []).cast<Rec>();
  Future<List<Rec>> _baq(String name, Map<String, String> q) async => _rows(await _epicor.get('/api/v1/BaqSvc/$name($_co)?${Uri(queryParameters: {...q, 'pr_Plant': _plant}).query}'));

  /// The user's packs (VSApp_AssignedPacks), one row per pack, POs joined as v1 did.
  Future<List<Rec>> assigned() async {
    final by = <Object?, Rec>{};
    for (final r in await _baq('VSApp_AssignedPacks', {'pr_UserID': _store.shift!.user})) {
      final had = by[r['ShipHead_PackNum']];
      final pos = {...?(had?['OrderHed_PONum'] as String?)?.split(','), '${r['OrderHed_PONum'] ?? ''}'}..remove('');
      by[r['ShipHead_PackNum']] = {...(had ?? r), 'OrderHed_PONum': pos.join(',')};
    }
    return by.values.toList();
  }

  Future<Pack> load(int pack) async {
    final q = {'pr_PackNum': '$pack'};
    final head = await _baq('VSApp_PackDetails', q);
    if (head.isEmpty) throw EpicorError('Pack $pack not found for this plant.');
    final lines = await _baq('VSApp_PackLines', q), packed = await _baq('VSApp_PackDetailInfo', q);
    return Pack(no: pack, head: head.first, lines: lines, packed: packed);
  }

  /// Reject / cancel reasons for the vehicle on the shipment (UD codes).
  Future<List<String>> reasons() async => [for (final r in _rows(await _epicor.get('/api/v1/BaqSvc/VSApp_VehicleRejectionReason($_co)?pr_Company=${Uri.encodeQueryComponent(_co)}'))) '${r['UDCodes_CodeDesc']}'];

  /// ShipHead checklist fields (v1 AdditionalPackInfoModel) with their labels.
  static const checks = {
    'VS_VehicleCondition_c': 'Vehicle in good condition',
    'VS_VehicleClean_c': 'Vehicle clean',
    'VS_TempSettingCorrect_c': 'Temperature setting correct',
    'VS_CargoSecured_c': 'Cargo secured',
    'VS_CargoClean_c': 'Cargo clean',
    'VS_NoProductColoaded_c': 'No other product loaded with it',
    'VS_CargoLabelled_c': 'Cargo labelled',
    'VS_ShippersIntact_c': 'Shippers intact',
  };

  // ---------- offline-queue payloads (kind 'pack') ----------

  /// One ShipDtl for [qty] of a picked line (v1 PackDetail SaveCommandHandler).
  static Rec lineJob(Rec l, num qty, {required String company, required String plant}) {
    final uom = l['PickedOrders_UOM'], q = '$qty';
    return {
      'op': 'line',
      'body': {
        'Company': company, 'PackNum': l['ShipHead_PackNum'], 'PackLine': 0, 'OrderNum': l['OrderHed_OrderNum'], 'OrderLine': l['PickedOrders_OrderLine'],
        'OrderRelNum': l['PickedOrders_OrderRelNum'], 'LineType': 'PART', 'PartNum': l['PickedOrders_PartNum'], 'LineDesc': l['OrderDtl_LineDesc'],
        'WarehouseCode': l['PickedOrders_WarehouseCode'], 'BinNum': l['PickedOrders_BinNum'], 'LotNum': l['PickedOrders_LotNum'], 'Invoiced': false,
        'DimConvFactor': '1.00', 'CustNum': l['PickedOrders_CustNum'], 'ShipToNum': l['PickedOrders_ShipToNum'], 'Plant': plant, 'PCID': '',
        'OurInventoryShipQty': q, 'SellingInventoryShipQty': q, 'DisplayInvQty': q, 'OurReqQty': q, 'OurShippedQty': q,
        for (final k in ['IUM', 'SalesUM', 'InventoryShipUOM', 'JobShipUOM', 'OurRemainUM', 'OurReqUM', 'OurShippedUM', 'WUM']) k: uom,
        'RowMod': 'A', 'VS_TranFrm_c': 'WMSAPP', 'XPartNum': l['CustXPrt_XPartNum'], 'RevisionNum': l['OrderDtl_RevisionNum'],
        'TotalNetWeight': '${n(l['Part_NetWeight']) * qty}',
      },
    };
  }

  /// Legal number + ReadyToInvoice (v1 "Complete DO").
  static Rec completeJob(int pack) => {'op': 'complete', 'pack': pack};

  /// Puts the not-shipped rest of a picked line back: stock move to [dropBin],
  /// unpick, and back onto the order's pallet (v1 PackDetail UnpickQtyCommandHandler).
  static Rec unpickJob(Rec l, num qty, String dropBin) => {'op': 'unpick', 'line': l, 'qty': qty, 'bin': dropBin};

  /// ShipHead checklist PATCH (v1 AdditionalPackInfo / ShipmentChecklist).
  /// [gatePass] and [orderNum] are looked up when the job posts.
  static Rec infoJob(int pack, Rec fields, {String gatePass = '', int orderNum = 0}) => {'op': 'info', 'pack': pack, 'fields': fields, 'gatePass': gatePass, 'orderNum': orderNum};

  Future<void> post(Rec p) => switch (p['op']) {
        'line' => _epicor.post('/api/v1/Erp.BO.CustShipSvc/ShipDtls', p['body'] as Object),
        'complete' => _complete(p['pack'] as int),
        'unpick' => _unpick(p['line'] as Rec, p['qty'] as num, p['bin'] as String),
        'info' => _info(p),
        _ => throw EpicorError('Unknown pack job ${p['op']}.'),
      };

  String _ship(int pack) => '/api/v1/Erp.BO.CustShipSvc/CustShips($_co,$pack)';

  Future<void> _complete(int pack) async {
    final h = (await _baq('VSApp_PackDetails', {'pr_PackNum': '$pack'})).firstOrNull ?? (throw EpicorError('Pack $pack not found for this plant.'));
    // A retry after the legal number went through must not ask for a second one.
    if ('${h['ShipHead_LegalNumber'] ?? ''}'.isEmpty) {
      final date = '${h['ShipHead_ShipDate'] ?? DateTime.now().toIso8601String()}'.substring(0, 10);
      await _epicor.post('/api/v1/Erp.BO.CustShipSvc/AssignLegalNumber', {
        'ipPackNum': pack,
        'ds': {
          'LegalNumberGenerate': [
            {'Company': h['ShipHead_Company'], 'NumberType': h['LegalNumCnfg_LegalNumberType'], 'GenerationType': h['LegalNumCnfg_GenerationType'], 'NumberOption': h['LegalNumCnfg_NumberOption'], 'DocumentDate': date, 'RowMod': 'A'},
          ],
          'LegalNumGenOpts': [
            {
              'Company': h['ShipHead_Company'], 'LegalNumberID': h['LegalNumCnfg_LegalNumberID'], 'TransYear': h['FiscalYr_FiscalYear'] ?? 0, 'TransPeriod': h['FiscalPer_FiscalPeriod'] ?? 0,
              'Prefix': h['LegalNumCnfg_DefaultPrefix'], 'NumberOption': h['LegalNumCnfg_NumberOption'], 'DocumentDate': date, 'GenerationType': h['LegalNumCnfg_GenerationType'],
              'TranDocTypeID': h['LegalNumDocType_TranDocTypeID'], 'GenerationOption': h['LegalNumCnfg_GenerationOption'], 'RowMod': 'A', 'TransYearSuffix': h['FiscalYr_FiscalYearSuffix'],
            },
          ],
        },
      });
    }
    await _epicor.patch(_ship(pack), {'ReadyToInvoice': true});
  }

  Future<void> _unpick(Rec l, num qty, String bin) async {
    final (o, ln, rel) = (l['OrderHed_OrderNum'], l['PickedOrders_OrderLine'], l['PickedOrders_OrderRelNum']);
    final part = l['PickedOrders_PartNum'], lot = l['PickedOrders_LotNum'], uom = l['PickedOrders_UOM'], desc = l['OrderDtl_LineDesc'];
    final pallets = await _baq('VSApp_UnpickPostPCID', {'pr_PCID': '$o'}); // v1 passes the order number as pr_PCID
    final whses = await _baq('VSApp_GetWarehouseCode', {'pr_BinNum': bin});
    final pc = pallets.firstOrNull ?? (throw EpicorError('No pallet found for order $o.'));
    final whse = whses.firstOrNull?['WhseBin_WarehouseCode'] ?? (throw EpicorError('Bin $bin is not in a warehouse. Scan another bin.'));
    final ref = 'APP:$o/$ln/$rel';
    // VSApp_CheckMtlMove has a row once this move posted, so a retry skips it.
    if ((await _baq('VSApp_CheckMtlMove', {'pr_ProductQR': '${l['Calculated_ProductQR'] ?? ''}', 'pr_TranRef': ref})).isEmpty) {
      await _epicor.post('/api/v1/Erp.BO.IssueReturnSvc/PerformMaterialMovement', {
        'plNegQtyAction': true,
        'ds': {
          'IssueReturn': [
            {
              'Company': _co, 'TranDate': DateTime.now().toIso8601String().substring(0, 10), 'PartNum': part, 'TranQty': qty, 'LotNum': lot, 'OrderNum': o, 'OrderLine': ln, 'OrderRel': rel,
              'FromWarehouseCode': l['PickedOrders_WarehouseCode'], 'FromBinNum': l['PickedOrders_BinNum'], 'IssuedComplete': true, 'ToWarehouseCode': whse, 'ToBinNum': bin,
              'TranReference': ref, 'Plant': _plant, 'UM': uom, 'ReasonType': 'O', 'TranType': 'STK-STK', 'InvAdjReason': 'Stock Transfer', 'TranDocTypeID': 'StkTransfer',
              'PlantConfCtrlEnablePackageControl': true, 'EnableToPCID': true, 'EnableFromPCID': true, 'PkgControlHeaderDeleted': false, 'DispNumberOfPieces': 0,
              'SysRowID': '00000000-0000-0000-0000-000000000000', 'RowMod': 'A',
            },
          ],
        },
      });
    }
    await _epicor.post('/api/v1/Erp.BO.UnpickTransactionSvc/_UnpickTransaction', {
      'ds': {
        'UnpickTransaction': [
          {
            'OrderNum': o, 'OrderLine': ln, 'OrderRelNum': rel, 'PartNum': part, 'LotNum': lot, 'UnpickQty': qty, 'UnpickUOM': uom,
            'FromWhse': l['PickedOrders_WarehouseCode'], 'FromBin': l['PickedOrders_BinNum'], 'ToWhse': whse, 'ToBin': bin, 'LotTracked': true, 'UnpickType': '0',
            'EnablePCID': true, 'PkgControlHeaderDeleted': false, 'TranDocTypeID': 'StkTransfer', 'DispNumberOfPieces': 0, 'SysRowID': '00000000-0000-0000-0000-000000000000', 'RowMod': 'A',
          },
        ],
      },
    });
    final pcid = pc['PkgControlHeader_PCID'];
    await _epicor.post('/api/v1/Erp.BO.PkgControlIDBuildSplitMergeSvc/AddPartToPCIDAndRefreshDest', {
      'sourceDS': {
        'PCIDBuildSplitMergeSourcePart': [
          {'Company': _co, 'Plant': _plant, 'PartNum': part, 'PartDescription': desc, 'BinNum': bin, 'LotNum': lot, 'SourceQuantity': qty, 'WarehouseCode': whse, 'SourceUOM': uom, 'RowMod': 'A'},
        ],
      },
      'destDS': {
        'PCIDBuildSplitMergeDest': [
          {
            'Company': _co, 'PCID': pcid, 'PkgControlStatus': pc['PkgControlHeader_PkgControlStatus'], 'PkgControlIDCode': pc['PkgControl_PkgControlIDCode'], 'PkgCode': pc['PkgControlHeader_PkgCode'],
            'WarehouseCode': whse, 'PreviousPCID': pcid, 'Plant': pc['PkgControlHeader_Plant'], 'BinNum': bin, 'RowMod': 'A',
          },
        ],
        'PCIDBuildSplitMergeDestItem': [
          {'Company': _co, 'PCID': pcid, 'PCIDItemSeq': 0, 'ItemPCID': pcid, 'ItemPartNum': part, 'ItemPartDesc': desc, 'ItemLotNum': lot, 'ItemIUM': uom, 'PrevItemPCID': '', 'SelectedForAction': true, 'MoveQuantity': qty, 'RowMod': 'A'},
        ],
      },
      'destPCID': pcid,
      'warehouseCode': whse,
    });
  }

  Future<void> _info(Rec p) async {
    final gp = p['gatePass'] as String, order = p['orderNum'] as int;
    final gate = gp.isEmpty ? const <Rec>[] : _rows(await _epicor.get('/api/v1/BaqSvc/VS_GRN_GE($_co)/?${Uri(queryParameters: {'GENo': gp}).query}'));
    final po = gp.isEmpty || order == 0 ? const <Rec>[] : _rows(await _epicor.get('/api/v1/BaqSvc/VS_Shipment_PO($_co)/?OrderNum=$order'));
    final g = gate.firstOrNull;
    await _epicor.patch(_ship(p['pack'] as int), {
      ...p['fields'] as Rec,
      if (gp.isNotEmpty) ...{
        'VS_GatePassNum_c': gp,
        'Vs_LRNo_c': g?['UD100_ShortChar02'] ?? '',
        'Vs_LRDate_c': DateTime.tryParse('${g?['UD100_Date01'] ?? ''}')?.toIso8601String(),
        'VS_SealNo_c': g?['UD100_ShortChar05'] ?? '',
        'VS_ContainerNo_c': g?['UD100_ShortChar06'] ?? '',
        'Vs_TruckNo_c': g?['UD100_Character01'] ?? '',
        'Vs_Transporter_c': g?['UD100_Character04'] ?? '',
        'Vs_Driver_c': g?['UD100_Character02'] ?? '',
        'VS_InvoiceNum_c': po.firstOrNull?['OrderHed_PONum'] ?? '', // v1 stores the customer PO here
      },
    });
  }
}
