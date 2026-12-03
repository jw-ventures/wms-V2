import '../../../core/epicor/epicor_client.dart';
import '../../../core/epicor/friendly_error.dart';
import '../../../core/session_store.dart';
import '../../move/data/move_repo.dart' show asNum, asStr, baqRows, invTransfer, today;

/// M09 Put away against Epicor, same calls as v1 PutAwayViewModel and
/// PutAwayDetailViewModel: GRNs from VSApp_PutawayTasks, pallets from
/// VSApp_PutawayDetails, each pallet posted through the offline queue
/// (kind `putaway`) as a whole-pallet InvTransfer.
class PutAwayRepo {
  PutAwayRepo(this._epicor, this._store);
  final EpicorClient _epicor;
  final SessionStore _store;

  String get _co => _store.enrolment!.company;
  String get _plant => _store.enrolment!.plant;

  Future<List<Map<String, dynamic>>> _baq(String name, Map<String, String> q) async =>
      baqRows(await _epicor.get('/api/v1/BaqSvc/$name($_co)?${Uri(queryParameters: q).query}'));

  Future<List<PutAwayGrn>> grns() async => [
        for (final r in await _baq('VSApp_PutawayTasks', {'pr_Plant': _plant}))
          if (asStr(r['RcvHead_LegalNumber']).isNotEmpty)
            PutAwayGrn(asStr(r['RcvHead_LegalNumber']), asStr(r['Vendor_Name']), asStr(r['RcvHead_PackSlip']), asStr(r['RcvHead_ReceiptDate']).split('T').first),
      ];

  Future<List<PutAwayPallet>> pallets(String grn) async => [
        for (final r in await _baq('VSApp_PutawayDetails', {'pr_LegalNumber': grn, 'pr_Plant': _plant}))
          PutAwayPallet(asStr(r['MtlQueue_PCID']), '${asNum(r['SubQuery2_Calculated_TotalQty'])} units', asStr(r['MtlQueue_ToBinNum']),
              fromWhse: asStr(r['MtlQueue_FromWhse']), fromBin: asStr(r['MtlQueue_FromBinNum']), toWhse: asStr(r['MtlQueue_ToWhse']), changeAllowed: r['MtlQueue_VS_WarehouseChangeAllowed_c'] == true),
      ];

  static Map<String, dynamic> job(PutAwayPallet p, String bin) =>
      {'pcid': p.pcid, 'fromWhse': p.fromWhse, 'fromBin': p.fromBin, 'toWhse': p.toWhse, 'changeAllowed': p.changeAllowed, 'to': bin, 'date': today()};

  /// Offline-queue handler: v1 SubmitCommandHandler. Warehouse for the bin
  /// (when the queue row allows a change), on-hand check, then the transfer.
  Future<void> post(Map<String, dynamic> p) async {
    final pcid = p['pcid'] as String, to = p['to'] as String, fromWhse = p['fromWhse'] as String, fromBin = p['fromBin'] as String;
    var toWhse = p['toWhse'] as String;
    if (p['changeAllowed'] == true) {
      final w = await _baq('VSApp_GetWarehouseCode', {'pr_BinNum': to, 'pr_Plant': _plant});
      toWhse = asStr(w.firstOrNull?['WhseBin_WarehouseCode']);
      if (toWhse.isEmpty) throw EpicorError("Bin $to isn't in Epicor. Scan another bin.");
    }
    final have = await _baq('VS_CheckWhsQtyAvail', {'VS_WHS': fromWhse, 'VS_BIN': fromBin, 'VS_Plant': _plant, 'VS_PCID': pcid});
    if (have.isEmpty) throw EpicorError('Epicor shows no stock for pallet $pcid in $fromBin.');
    final qty = asNum(have.first['PartBin_OnhandQty']);
    if (qty < 0) throw EpicorError('Pallet $pcid shows $qty on hand in $fromBin. Call your supervisor.');
    await invTransfer(_epicor,
        company: _co, plant: _plant, date: p['date'] as String, pcid: pcid, fromWhse: fromWhse, fromBin: fromBin, toWhse: toWhse, toBin: to, ref: 'Whse Transfer - Putaway');
  }
}

/// One received GRN with pallets waiting (RcvHead).
class PutAwayGrn {
  const PutAwayGrn(this.id, this.vendor, this.ref, this.date);
  final String id, vendor, ref, date;
}

/// One pallet on a GRN and the bin Epicor suggests (MtlQueue).
class PutAwayPallet {
  const PutAwayPallet(this.pcid, this.desc, this.suggested, {this.fromWhse = '', this.fromBin = '', this.toWhse = '', this.changeAllowed = false});
  final String pcid, desc, suggested, fromWhse, fromBin, toWhse;
  final bool changeAllowed;
}
