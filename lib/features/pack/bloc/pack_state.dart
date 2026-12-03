part of 'pack_bloc.dart';

class PackDone extends Equatable {
  const PackDone(this.what, this.n);
  final String what; // saved | completed | unpicked | info
  final int n; // makes two of the same distinct

  @override
  List<Object?> get props => [what, n];
}

class PackState extends Equatable {
  const PackState({this.id = '', this.pack, this.assigned = const [], this.reasons = const [], this.ship = const {}, this.selected, this.loading = false, this.busy = false, this.error, this.done});
  final String id;
  final Pack? pack;
  final List<Rec> assigned; // VSApp_AssignedPacks, one per pack
  final List<String> reasons;
  final Map<int, int> ship; // line index → qty to ship now
  final int? selected;
  final bool loading, busy;
  final String? error;
  final PackDone? done;

  int get doneCount => done?.n ?? 0;

  static const _keep = Object();
  PackState copyWith({Map<int, int>? ship, Object? selected = _keep, bool? busy, Object? error = _keep}) => PackState(
        id: id,
        pack: pack,
        assigned: assigned,
        reasons: reasons,
        ship: ship ?? this.ship,
        selected: identical(selected, _keep) ? this.selected : selected as int?,
        loading: loading,
        busy: busy ?? this.busy,
        error: identical(error, _keep) ? this.error : error as String?,
        done: done,
      );

  @override
  List<Object?> get props => [id, pack?.no, pack?.head, pack?.lines, pack?.packed, assigned, reasons, ship, selected, loading, busy, error, done];
}
