import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/session_store.dart';
import '../../picking/data/picking_repo.dart' show baqRows, warehouseOf;

/// Epicor asked before making the shipment (PrePickedOrders vMessage).
/// Send the request again with `goAhead` to carry on.
class ShipmentWarning implements Exception {
  const ShipmentWarning(this.message);
  final String message;
  @override
  String toString() => message;
}

/// M03 picked orders, M16 shipment creation and M04 unpick, same calls as
/// v1 PickedOrdersListViewModel, ShipmentChecklistViewModel and SalesUnpickViewModel.
class PickedOrdersRepo {
  PickedOrdersRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  static const _custShip = '/api/v1/Erp.BO.CustShipSvc';
  static const _issue = '/api/v1/Erp.BO.IssueReturnSvc';
  static const _unpickSvc = '/api/v1/Erp.BO.UnpickTransactionSvc';
  static const _noRow = '00000000-0000-0000-0000-000000000000';

  /// PickedOrdersSvc/GetRows: every picked line waiting to ship (`returnObj`).
  Future<Map<String, dynamic>> _getRows() async =>
      ((await _epicor.get('/api/v1/Erp.BO.PickedOrdersSvc/GetRows?whereClausePickedOrders=&whereClauseMtlQueue=&pageSize=0&absolutePage=1&morePages=false'))['returnObj'] as Map?)
          ?.cast<String, dynamic>() ??
      const {};

  static List<Map<String, dynamic>> _list(Object? v) => [for (final r in (v as List?) ?? const []) Map<String, dynamic>.from(r as Map)];

  Future<List<Map<String, dynamic>>> rows() async => _list((await _getRows())['PickedOrders']);

  /// Makes one shipment from the picked lines with these SysRowIDs and returns
  /// its PackNum: GetRows → OnChangePickeOrdersIsSelected per line →
  /// PrePickedOrders → ProcessPickedOrder. Throws [ShipmentWarning] when
  /// Epicor asks first, unless [goAhead].
  Future<int> createShipment(Set<String> sysRowIds, {bool goAhead = false}) async {
    final got = await _getRows();
    final picked = _list(got['PickedOrders']);
    final chosen = picked.where((r) => sysRowIds.contains(r['SysRowID'])).toList();
    if (chosen.isEmpty) throw const EpicorError('Those lines are no longer picked. Refresh the list.');
    for (final r in picked) {
      final on = sysRowIds.contains(r['SysRowID']);
      r['IsSelected'] = on;
      r['RowMod'] = on ? 'U' : '';
    }
    var ds = <String, dynamic>{'PickedOrders': picked, 'MtlQueue': got['MtlQueue'] ?? []};
    for (final r in chosen) {
      final c = await _epicor.post('$_custShip/OnChangePickeOrdersIsSelected',
          {'ipOrderNum': r['OrderNum'], 'ipOrderLine': r['OrderLine'], 'pickedOrderRowSysRowID': r['SysRowID'], 'oldIsSelected': false, 'ds': ds});
      ds = (c['parameters']?['ds'] as Map?)?.cast<String, dynamic>() ?? ds;
    }
    final pre = await _epicor.post('$_custShip/PrePickedOrders', {'ds': ds});
    final warn = '${pre['parameters']?['vMessage'] ?? ''}';
    if (warn.isNotEmpty && !goAhead) throw ShipmentWarning(warn);
    ds = (pre['parameters']?['ds'] as Map?)?.cast<String, dynamic>() ?? ds;
    final done = await _epicor.post('$_custShip/ProcessPickedOrder', {'pConsolidate': false, 'skipDelete': false, 'ds': ds});
    final pack = ((done['returnObj']?['ShipHeadList'] as List?)?.firstOrNull as Map?)?['PackNum'];
    final packNum = (pack as num?)?.toInt() ?? 0;
    if (packNum == 0) throw EpicorError('Epicor made no shipment. Try again or call your supervisor.', detail: '${done['parameters']?['vMessage'] ?? ''}');
    return packNum;
  }

  /// Payload saved in the offline queue to put one picked line back in [toBin].
  static Map<String, dynamic> unpickJob(Map<String, dynamic> row, String toBin) => {
        for (final k in ['OrderNum', 'OrderLine', 'OrderRelNum', 'PartNum', 'LotNum', 'Quantity', 'UOM', 'WarehouseCode', 'BinNum', 'PCID', 'PartNumPartDescription', 'Plant']) k: row[k],
        'toBin': toBin.trim().toUpperCase(),
      };

  /// v1 SalesUnpickViewModel.OnConfirm: GetNewIssueReturn (STK-STK) →
  /// PreUnpickTransaction → PrePerformMaterialMovement →
  /// PerformMaterialMovement → _UnpickTransaction. Before that, the pallet is
  /// checked (VSApp_UnpickPostPCID) and the bin's warehouse looked up.
  // ponytail: the move and the unpick are one job; if Epicor takes the move and
  // refuses the unpick, a retry moves again. Split into two jobs if that shows up.
  Future<void> unpick(Map<String, dynamic> p) async {
    final co = _store.enrolment!.company, plant = _store.enrolment!.plant;
    const emptyDs = {'LegalNumGenOpts': [], 'SelectedSerialNumbers': [], 'SNFormat': []};
    final pcid = '${p['PCID'] ?? ''}';
    if (pcid.isNotEmpty && pcid != 'null') {
      final q = Uri(queryParameters: {'pr_PCID': pcid, 'pr_Plant': plant}).query;
      if (baqRows(await _epicor.get('/api/v1/BaqSvc/VSApp_UnpickPostPCID($co)?$q')).isEmpty) throw EpicorError('Pallet $pcid was not found in Epicor.');
    }
    final toBin = '${p['toBin']}';
    final toWhse = await warehouseOf(_epicor, _store, toBin);
    final (o, l, rel) = (p['OrderNum'], p['OrderLine'], p['OrderRelNum']);
    final lot = '${p['LotNum'] ?? ''}';
    final uom = '${p['UOM'] ?? ''}';
    final qty = p['Quantity'];

    // 1 · a blank IssueReturn row from Epicor
    final fresh = await _epicor.post('$_issue/GetNewIssueReturn', {'pcTranType': 'STK-STK', 'pcMtlQueueRowID': _noRow, 'pCallProcess': 'Unpick', 'ds': {}});
    final base = Map<String, dynamic>.from(((fresh['parameters']?['ds']?['IssueReturn']) as List?)?.firstOrNull ?? (throw const EpicorError('Epicor could not start the unpick. Try again.')));

    // 2 · unpick row
    final unpickRow = {
      'OrderNum': o, 'OrderLine': l, 'OrderRelNum': rel, 'JobNum': '', 'AssemblySeq': 0, 'MtlSeq': 0, 'TFOrdNum': '', 'TFOrdLine': 0,
      'PartNum': p['PartNum'], 'LotNum': lot, 'UnpickQty': qty, 'UnpickUOM': uom,
      'FromWhse': p['WarehouseCode'], 'FromBin': p['BinNum'], 'ToWhse': toWhse, 'ToBin': toBin,
      'AvailQty': qty, 'AvailUOM': uom, 'FromBinDesc': '', 'ToWhseDesc': '', 'FromWhseDesc': '', 'ToBinDesc': '',
      'PartDesc': p['PartNumPartDescription'] ?? '', 'LotTracked': lot.isNotEmpty, 'SerialTracked': false, 'UnpickType': 'O',
      'PCID': '', 'EnablePCID': true, 'TranDocTypeID': '', 'PkgControlHeaderDeleted': false,
      'AttributeSetID': 0, 'AttributeSetDescription': '', 'AttributeSetShortDescription': '', 'PartAttrClassID': '', 'EnableAttributeSetSearch': false,
      'DispNumberOfPieces': 0, 'SysRowID': _noRow, 'RowMod': 'A',
    };
    final pre = await _epicor.post('$_unpickSvc/PreUnpickTransaction', {'ds': {'UnpickTransaction': [unpickRow]}});
    final checked = Map<String, dynamic>.from(((pre['parameters']?['ds']?['UnpickTransaction']) as List?)?.firstOrNull ?? (throw const EpicorError('Epicor would not unpick this line. Call your supervisor.')));

    // 3 · business rules on the stock move (Epicor's blank row + v1's fields)
    final move = {
      ...base,
      'TranDate': DateTime.now().toIso8601String().substring(0, 10),
      'PartNum': p['PartNum'], 'TranQty': qty, 'LotNum': lot,
      'OrderNum': o, 'OrderLine': l, 'OrderRel': rel,
      'FromWarehouseCode': p['WarehouseCode'], 'FromBinNum': p['BinNum'], 'ToWarehouseCode': toWhse, 'ToBinNum': toBin,
      'TranReference': 'SO:$o/$l/$rel', 'MtlQueueRowId': _noRow, 'TranType': 'STK-STK', 'DimConvFactor': 1,
      'UM': checked['UnpickUOM'] ?? uom, 'ProcessID': 'Unpick', 'Plant': p['Plant'] ?? base['Plant'] ?? plant,
      'EnableToFields': true, 'EnableFromFields': true, 'PlantConfCtrlEnablePackageControl': true,
      'EnableToPCID': false, 'EnableFromPCID': false, 'DisablePCIDRelatedFields': false,
      'PartTrackLots': lot.isNotEmpty, 'PartPartDescription': p['PartNumPartDescription'] ?? '', 'RowMod': 'A',
    };
    final pp = await _epicor.post('$_issue/PrePerformMaterialMovement', {'ds': {'IssueReturn': [move], ...emptyDs}});
    final ready = Map<String, dynamic>.from(((pp['parameters']?['ds']?['IssueReturn']) as List?)?.firstOrNull ?? (throw const EpicorError('Epicor would not move this stock. Call your supervisor.')));

    // 4 · move the stock back, 5 · release the pick
    await _epicor.post('$_issue/PerformMaterialMovement', {
      'plNegQtyAction': true,
      'ds': {'IssueReturn': [{...ready, 'ToWarehouseCode': toWhse, 'ToBinNum': toBin, 'RowMod': 'A'}], ...emptyDs},
    });
    await _epicor.post('$_unpickSvc/_UnpickTransaction', {
      'ds': {
        'UnpickTransaction': [
          {
            for (final k in ['OrderNum', 'OrderLine', 'OrderRelNum', 'PartNum', 'LotNum', 'UnpickQty', 'UnpickUOM', 'FromWhse', 'FromBin', 'LotTracked', 'UnpickType', 'EnablePCID', 'PkgControlHeaderDeleted', 'TranDocTypeID', 'DispNumberOfPieces', 'SysRowID']) k: checked[k],
            'ToWhse': toWhse,
            'ToBin': toBin,
            'RowMod': 'A',
          }
        ],
      },
    });
  }
}
