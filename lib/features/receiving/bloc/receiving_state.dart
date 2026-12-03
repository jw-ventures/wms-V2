part of 'receiving_bloc.dart';

/// Outcome of one write. [refused] is Epicor's plain message; [queued] means
/// saved on the device and waiting for Wi-Fi.
class ReceivingResult extends Equatable {
  const ReceivingResult(this.asnId, this.what, this.refused, this.queued, this.n);
  final String asnId, what; // what: line | edit | info | photo | complete | view
  final String? refused;
  final bool queued;
  final int n; // makes two equal results distinct

  @override
  List<Object?> get props => [asnId, what, refused, queued, n];
}

class ReceivingState extends Equatable {
  const ReceivingState({
    this.asns = const [],
    this.loading = false,
    this.error,
    this.busy,
    this.result,
    this.qualityReasons = const [],
    this.rejectReasons = const [],
    this.pallets = const [],
    this.warehouses = const [],
    this.lastBin = '',
    this.preview,
    this.version = 0,
  });
  final List<Asn> asns;
  final bool loading;
  final String? error; // last load failure
  final String? busy; // '<asn id>/<what>' while a write runs
  final ReceivingResult? result;
  final List<String> qualityReasons, rejectReasons, warehouses;
  final List<(String, String)> pallets; // (pallet type, next free PCID)
  final String lastBin; // v1 keeps the unloading bin between lines
  final (Attachment, Uint8List)? preview;
  final int version; // asns are mutable; bumps so the UI rebuilds

  Asn? byId(String id) => asns.where((a) => a.id == id).firstOrNull;
  int get resultCount => result?.n ?? 0;

  static const _keep = Object();
  ReceivingState copyWith({
    List<Asn>? asns,
    bool? loading,
    Object? error = _keep,
    Object? busy = _keep,
    ReceivingResult? result,
    List<String>? qualityReasons,
    List<String>? rejectReasons,
    List<(String, String)>? pallets,
    List<String>? warehouses,
    String? lastBin,
    Object? preview = _keep,
  }) =>
      ReceivingState(
        asns: asns ?? this.asns,
        loading: loading ?? this.loading,
        error: identical(error, _keep) ? this.error : error as String?,
        busy: identical(busy, _keep) ? this.busy : busy as String?,
        result: result ?? this.result,
        qualityReasons: qualityReasons ?? this.qualityReasons,
        rejectReasons: rejectReasons ?? this.rejectReasons,
        pallets: pallets ?? this.pallets,
        warehouses: warehouses ?? this.warehouses,
        lastBin: lastBin ?? this.lastBin,
        preview: identical(preview, _keep) ? this.preview : preview as (Attachment, Uint8List)?,
        version: version + 1,
      );

  @override
  List<Object?> get props => [asns, loading, error, busy, result, qualityReasons, rejectReasons, pallets, warehouses, lastBin, preview, version];
}
