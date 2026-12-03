part of 'picked_orders_bloc.dart';

/// Result of one unpick: [refused] is Epicor's plain message, [queued] means
/// it is saved on the device until Wi-Fi is back.
class Unpicked extends Equatable {
  const Unpicked(this.key, this.refused, this.queued, this.n);
  final String key; // 'SO-123/1'
  final String? refused;
  final bool queued;
  final int n; // makes two results distinct

  @override
  List<Object?> get props => [key, refused, queued, n];
}

class PickedOrdersState extends Equatable {
  const PickedOrdersState({this.rows, this.selected = const {}, this.loading = false, this.busy = false, this.error, this.warning, this.packNum, this.unpicked});
  final List<Map<String, dynamic>>? rows; // null until loaded: screens show sample data
  final Set<String> selected; // SysRowIDs for the next shipment
  final bool loading, busy;
  final String? error, warning; // warning: Epicor asks before making the shipment
  final int? packNum; // shipment just made
  final Unpicked? unpicked;

  static const _keep = Object();
  PickedOrdersState copyWith({
    List<Map<String, dynamic>>? rows,
    Set<String>? selected,
    bool? loading,
    bool? busy,
    Object? error = _keep,
    Object? warning = _keep,
    Object? packNum = _keep,
    Unpicked? unpicked,
  }) =>
      PickedOrdersState(
        rows: rows ?? this.rows,
        selected: selected ?? this.selected,
        loading: loading ?? this.loading,
        busy: busy ?? this.busy,
        error: identical(error, _keep) ? this.error : error as String?,
        warning: identical(warning, _keep) ? this.warning : warning as String?,
        packNum: identical(packNum, _keep) ? this.packNum : packNum as int?,
        unpicked: unpicked ?? this.unpicked,
      );

  @override
  List<Object?> get props => [rows, selected, loading, busy, error, warning, packNum, unpicked];
}
