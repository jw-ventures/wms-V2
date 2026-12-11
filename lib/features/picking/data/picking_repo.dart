import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../../../core/session_store.dart';

/// One Epicor material-queue row as a task line; [row] keeps the raw BAQ
/// fields the post needs (warehouse, PCID, order line, tran type).
class MtlQueueLine extends TaskLine {
  MtlQueueLine(int no, this.row, {String? desc})
      : super(no, '${row['MtlQueue_PartNum']}', desc ?? '${row['MtlQueue_PartDescription'] ?? ''}', '${row['MtlQueue_FromBinNum'] ?? ''}', toNum(row['MtlQueue_Quantity']).round(),
            lot: '${row['MtlQueue_LotNum'] ?? ''}', uom: '${row['MtlQueue_IUM'] ?? 'EA'}') {
    rowId = '${row['MtlQueue_SysRowID']}';
    seq = (row['MtlQueue_MtlQueueSeq'] as num?)?.toInt() ?? 0;
  }
  final Map<String, dynamic> row;
  String get order => 'SO-${row['MtlQueue_OrderNum']}';
}

/// M02 group pick: several orders of one customer picked along one route.
/// [totes] maps each order ('SO-123') to the drop bin (tote) scanned for it.
class GroupTask extends Task {
  GroupTask(String id, String zone, {super.customer, required super.lines}) : super(id, TaskType.groupPick, zone, '');
  final totes = <String, String>{};
}

/// Epicor sends numbers as numbers or strings.
double toNum(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// The `value` rows of a BAQ answer.
List<Map<String, dynamic>> baqRows(dynamic j) => ((j is Map ? j['value'] : null) as List? ?? const []).cast<Map<String, dynamic>>();

/// VSApp_GetWarehouseCode: the warehouse a bin belongs to (v1 GetWarehouseCode).
Future<String> warehouseOf(EpicorClient epicor, SessionStore store, String bin) async {
  final q = Uri(queryParameters: {'pr_BinNum': bin, 'pr_Plant': store.enrolment!.plant}).query;
  final w = baqRows(await epicor.get('/api/v1/BaqSvc/VSApp_GetWarehouseCode(${store.enrolment!.company})?$q')).firstOrNull?['WhseBin_WarehouseCode'];
  if (w == null || '$w'.isEmpty) throw EpicorError('Bin $bin is not set up in Epicor. Check the label.');
  return '$w';
}

/// Real picking against Epicor, same calls as v1 (see docs/epicor-api-map.md).
/// Lists come from the VSApp_* BAQs; each M01 line posts through the
/// IssueReturn material-movement sequence v1 calls ExecuteFullPickingFlow,
/// each M02 line through one PerformMaterialMovement (v1 SubmitOrderPickingDetail).
class PickingRepo {
  PickingRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;
  String get _user => _store.shift!.user;

  Future<List<Map<String, dynamic>>> _taskRows() async {
    final q = Uri(queryParameters: {'pr_UserID': _user, 'pr_Plant': _plant}).query;
    return baqRows(await _epicor.get('/api/v1/BaqSvc/VSApp_PickingTasks($_co)?$q'));
  }

  Future<List<Map<String, dynamic>>> _detailRows(int custNum, [int? order]) async {
    final q = Uri(queryParameters: {'pr_CustNum': '$custNum', 'pr_UserID': _user, 'pr_Plant': _plant, 'pr_OrderNum': ?order?.toString()}).query;
    return baqRows(await _epicor.get('/api/v1/BaqSvc/VSApp_PickingDetails($_co)?$q'));
  }

  /// One Task per sales order assigned to this user (VSApp_PickingTasks).
  Future<List<Task>> tasks() async {
    final out = <Task>[];
    for (final r in await _taskRows()) {
      final order = r['OrderHed_OrderNum'];
      final t = Task('SO-$order', TaskType.pick, '${r['MtlQueue_FromWhse'] ?? ''}', '', customer: '${r['Customer_Name'] ?? ''}', lines: [])
        ..custNum = (r['Customer_CustNum'] as num?)?.toInt() ?? 0
        ..orderNum = (order as num?)?.toInt() ?? 0
        ..empId = '${r['MtlQueue_SelectedByEmpID'] ?? ''}';
      t.lines.addAll(await lines(t));
      out.add(t);
    }
    return out;
  }

  /// Queue rows for one order (VSApp_PickingDetails with pr_OrderNum).
  Future<List<TaskLine>> lines(Task t) async => [for (final (i, r) in (await _detailRows(t.custNum, t.orderNum)).indexed) MtlQueueLine(i + 1, r)];

  /// v1 GroupPickingViewModel: tasks grouped by from/to warehouse and customer,
  /// then VSApp_PickingDetails by customer, kept to that group's orders.
  /// One line per queue row (v1 merged same part+bin rows; here each order keeps its own tote).
  Future<List<GroupTask>> groupTasks() async {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final r in await _taskRows()) {
      groups.putIfAbsent('${r['MtlQueue_FromWhse']}|${r['MtlQueue_ToWhse']}|${r['Customer_CustNum']}', () => []).add(r);
    }
    final out = <GroupTask>[];
    for (final g in groups.values) {
      final f = g.first;
      final custNum = (f['Customer_CustNum'] as num?)?.toInt() ?? 0;
      final orders = {for (final r in g) r['OrderHed_OrderNum']};
      // v1 kept rows by order only; the warehouse match stops one queue row showing in two groups.
      final rows = (await _detailRows(custNum))
          .where((r) => orders.contains(r['MtlQueue_OrderNum']) && r['MtlQueue_FromWhse'] == f['MtlQueue_FromWhse'] && r['MtlQueue_ToWhse'] == f['MtlQueue_ToWhse'])
          .toList();
      if (rows.isEmpty) continue;
      final id = 'GP-$custNum-${out.where((t) => t.custNum == custNum).length + 1}';
      out.add(GroupTask(id, '${f['MtlQueue_FromWhse'] ?? ''}', customer: '${f['Customer_Name'] ?? ''}', lines: [
        for (final (i, r) in rows.indexed) MtlQueueLine(i + 1, r, desc: 'For SO-${r['MtlQueue_OrderNum']}'),
      ])
        ..custNum = custNum
        ..empId = '${f['MtlQueue_SelectedByEmpID'] ?? ''}');
    }
    return out;
  }

  /// Checks a scanned tote is a bin in Epicor (read-only, so not queued).
  Future<String> warehouse(String bin) => warehouseOf(_epicor, _store, bin);

  /// Payload saved in the offline queue for one picked line.
  static Map<String, dynamic> job(Task t, TaskLine l) {
    final r = l is MtlQueueLine ? l.row : const <String, dynamic>{};
    final base = {'rowId': l.rowId, 'seq': l.seq, 'empId': t.empId, 'qty': l.done, 'asked': l.asked, 'whse': r['MtlQueue_FromWhse'], 'bin': l.bin, 'pcid': r['MtlQueue_FromPCID']};
    if (t is! GroupTask || l is! MtlQueueLine) return base;
    return {...base, 'group': true, 'row': r, 'toBin': t.totes[l.order], 'date': DateTime.now().toIso8601String().substring(0, 10)};
  }

  /// Posts one queue row. Throws [EpicorError] with a plain message on a
  /// business-rule stop; network errors come through as `offline` so the
  /// queue keeps the job.
  Future<void> post(Map<String, dynamic> p) async {
    final asked = p['asked'] as num?;
    if (asked != null && ((p['qty'] as num?) ?? 0) > asked) {
      throw EpicorError('Picked ${p['qty']} but only $asked was asked for. Put the extra back and pick again.');
    }
    if (p['group'] == true) return _postGroup(p);
    const svc = '/api/v1/Erp.BO.IssueReturnSvc';
    final rowId = p['rowId'] as String;
    const emptyDs = {'LegalNumGenOpts': [], 'SelectedSerialNumbers': [], 'SNFormat': []};

    // 0 · v1 checks (OrderPickingDetailViewModel): the bin's warehouse, then stock on hand there
    final bin = '${p['bin'] ?? ''}';
    if (bin.isNotEmpty) {
      final whse = await warehouseOf(_epicor, _store, bin);
      final want = '${p['whse'] ?? ''}';
      if (want.isNotEmpty && want != 'null' && whse != want) throw EpicorError('Bin $bin is in warehouse $whse, not $want. Pick from the bin on the screen.');
      final pcid = p['pcid'] == null ? '' : '${p['pcid']}';
      final q = Uri(queryParameters: {'VS_WHS': whse, 'VS_BIN': bin, 'VS_Plant': _plant, 'VS_PCID': pcid}).query;
      final stock = baqRows(await _epicor.get('/api/v1/BaqSvc/VS_CheckWhsQtyAvail($_co)/?$q')).firstOrNull;
      if (stock == null) throw EpicorError('Epicor shows no stock in $bin. Call your supervisor.');
      final onHand = toNum(stock['PartBin_OnhandQty']);
      if (onHand < 0) throw EpicorError('Epicor shows stock below zero in $bin ($onHand). Call your supervisor.');
    }

    // 1 · availability pre-check
    final pre = await _epicor.post('$svc/PreGetNewIssueReturn', {'pcMtlQueueRowID': rowId});
    final action = '${pre['parameters']?['pcAction'] ?? ''}';
    if (action.isNotEmpty) throw EpicorError('${pre['parameters']?['pcMessage'] ?? 'Epicor needs a decision on this pick.'}', detail: action);

    // 2 · Epicor builds the IssueReturn row · 3 · the queue row still exists
    final (fresh, exists) = await (
      _epicor.post('$svc/GetNewIssueReturn', {'pcTranType': '', 'pcMtlQueueRowID': rowId, 'pCallProcess': 'MaterialQueue', 'ds': {'IssueReturn': [], ...emptyDs}}),
      _epicor.post('/api/v1/Erp.BO.MaterialQueueSvc/VerifyMtlQueueExists', {'sysRowID': rowId}),
    ).wait;
    if (exists['returnObj'] != true) throw const EpicorError('Someone else already picked this line. Refresh the list.');
    final rec = Map<String, dynamic>.from(((fresh['parameters']?['ds']?['IssueReturn']) as List?)?.firstOrNull ?? (throw const EpicorError('Epicor sent nothing to post for this line.')));
    // v1 always posted the full queue quantity and ignored the picked qty; v2 posts what was picked.
    final qty = (p['qty'] as num?) ?? 0;
    if (qty > 0 && qty != (p['asked'] as num?)) rec['TranQty'] = qty;

    // 4 · business rules
    final pp = await _epicor.post('$svc/PrePerformMaterialMovement', {'ds': {'IssueReturn': [rec], ...emptyDs}});
    if (pp['parameters']?['requiresUserInput'] == true) throw const EpicorError('Epicor needs more input for this pick. Call your supervisor.');
    final checked = (pp['parameters']?['ds']?['IssueReturn'] as List?)?.firstOrNull ?? rec;

    // 5 · bin stock tests
    final bt = await _epicor.post('$svc/MasterInventoryBinTests', {'ds': {'IssueReturn': [checked], ...emptyDs}});
    for (final k in ['NeqQty', 'PCBin', 'OutBin']) {
      if ('${bt['parameters']?['pc${k}Action'] ?? ''}'.isNotEmpty) throw EpicorError('${bt['parameters']?['pc${k}Message']}', detail: 'MasterInventoryBinTests $k');
    }
    final finalRec = (bt['parameters']?['ds']?['IssueReturn'] as List?)?.firstOrNull ?? checked;

    // 6 · lock the queue row, post, unlock if the post fails
    Future<void> lock(String s) => _epicor.post('/api/v1/Erp.BO.MaterialQueueSvc/LockUnLockMtlQueForEmpID', {'ipTranStatus': s, 'ipMtlQueueSeq': p['seq'], 'ipEmpID': p['empId'], 'ds': {'MtlQueue': []}});
    await lock('USER-LOCK');
    try {
      await _epicor.post('$svc/PerformMaterialMovement', {'plNegQtyAction': false, 'ds': {'IssueReturn': [finalRec], ...emptyDs}});
    } catch (_) {
      try {
        await lock('USER-UNLOCK');
      } catch (_) {/* best effort, as v1 */}
      rethrow;
    }
  }

  /// v1 GroupPickingDetailViewModel.Submit: drop bin → warehouse, then one
  /// PerformMaterialMovement for the queue row into that bin.
  Future<void> _postGroup(Map<String, dynamic> p) async {
    final r = (p['row'] as Map).cast<String, dynamic>();
    final toBin = '${p['toBin'] ?? ''}';
    if (toBin.isEmpty || toBin == 'null') throw EpicorError('No tote was scanned for SO-${r['MtlQueue_OrderNum']}.');
    // The queue row is consumed by a successful post, so a retry after a lost
    // answer finds it gone and stops here instead of moving the stock twice (issue #2).
    final exists = await _epicor.post('/api/v1/Erp.BO.MaterialQueueSvc/VerifyMtlQueueExists', {'sysRowID': r['MtlQueue_SysRowID']});
    if (exists['returnObj'] != true) throw const EpicorError('This line is no longer in the Epicor queue. It may already be picked. Refresh the list.');
    final toWhse = await warehouseOf(_epicor, _store, toBin);
    // v1 only allowed the full suggested qty; v2 posts what was picked.
    await _epicor.post('/api/v1/Erp.BO.IssueReturnSvc/PerformMaterialMovement', {
      'plNegQtyAction': true,
      'ds': {
        'IssueReturn': [
          {
            'Company': _co,
            'TranDate': p['date'],
            'PartNum': r['MtlQueue_PartNum'],
            'TranQty': p['qty'],
            'DimCode': r['MtlQueue_IUM'],
            'LotNum': r['MtlQueue_LotNum'],
            'OrderNum': r['MtlQueue_OrderNum'],
            'OrderLine': r['MtlQueue_OrderLine'],
            'OrderRel': r['MtlQueue_OrderRelNum'],
            'FromWarehouseCode': r['MtlQueue_FromWhse'],
            'FromBinNum': r['MtlQueue_FromBinNum'],
            'ToWarehouseCode': toWhse,
            'ToBinNum': toBin,
            'TranReference': '',
            'MtlQueueRowId': r['MtlQueue_SysRowID'],
            'TranType': r['MtlQueue_TranType'],
            'UM': r['MtlQueue_IUM'],
            'ProcessID': '${r['MtlQueue_MtlQueueSeq']}',
            'Plant': _plant,
            'PkgControlID': r['PkgControlHeader_PkgControlIDCode'],
            'FromPCID': r['MtlQueue_FromPCID'],
            'ToPCID': r['MtlQueue_ToPCID'],
            'DisablePCIDRelatedFields': true,
            'EnableToPCID': true,
            'EnableFromPCID': true,
            'PartTrackLots': true,
            'RowMod': 'A',
          }
        ],
      },
    });
  }
}
