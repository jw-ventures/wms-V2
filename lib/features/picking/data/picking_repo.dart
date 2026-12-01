import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/mock.dart';
import '../../../core/session_store.dart';

/// Real picking against Epicor, same calls as v1 (see docs/epicor-api-map.md).
/// Lists come from the VSApp_* BAQs; each line posts through the IssueReturn
/// material-movement sequence v1 calls ExecuteFullPickingFlow.
class PickingRepo {
  PickingRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;
  String get _user => _store.shift!.user;

  static double _n(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  static List<Map<String, dynamic>> _rows(dynamic j) => ((j is Map ? j['value'] : null) as List? ?? const []).cast<Map<String, dynamic>>();

  /// One Task per sales order assigned to this user (VSApp_PickingTasks).
  Future<List<Task>> tasks() async {
    final q = Uri(queryParameters: {'pr_UserID': _user, 'pr_Plant': _plant}).query;
    final rows = _rows(await _epicor.get('/api/v1/BaqSvc/VSApp_PickingTasks($_co)?$q'));
    final out = <Task>[];
    for (final r in rows) {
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
  Future<List<TaskLine>> lines(Task t) async {
    final q = Uri(queryParameters: {'pr_CustNum': '${t.custNum}', 'pr_UserID': _user, 'pr_Plant': _plant, 'pr_OrderNum': '${t.orderNum}'}).query;
    final rows = _rows(await _epicor.get('/api/v1/BaqSvc/VSApp_PickingDetails($_co)?$q'));
    return [
      for (final (i, r) in rows.indexed)
        TaskLine(i + 1, '${r['MtlQueue_PartNum']}', '${r['MtlQueue_PartDescription'] ?? ''}', '${r['MtlQueue_FromBinNum'] ?? ''}', _n(r['MtlQueue_Quantity']).round(),
            lot: '${r['MtlQueue_LotNum'] ?? ''}', uom: '${r['MtlQueue_IUM'] ?? 'EA'}')
          ..rowId = '${r['MtlQueue_SysRowID']}'
          ..seq = (r['MtlQueue_MtlQueueSeq'] as num?)?.toInt() ?? 0,
    ];
  }

  /// Payload saved in the offline queue for one picked line.
  static Map<String, dynamic> job(Task t, TaskLine l) => {'rowId': l.rowId, 'seq': l.seq, 'empId': t.empId, 'qty': l.done, 'asked': l.asked};

  /// Posts one queue row. Throws [EpicorError] with a plain message on a
  /// business-rule stop; network errors come through as `offline` so the
  /// queue keeps the job.
  Future<void> post(Map<String, dynamic> p) async {
    const svc = '/api/v1/Erp.BO.IssueReturnSvc';
    final rowId = p['rowId'] as String;
    const emptyDs = {'LegalNumGenOpts': [], 'SelectedSerialNumbers': [], 'SNFormat': []};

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
}
