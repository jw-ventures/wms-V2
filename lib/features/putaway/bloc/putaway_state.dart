part of 'putaway_bloc.dart';

class PutAwayState extends Equatable {
  const PutAwayState({this.loading = false, this.posting = false, this.error, this.note, this.grns = const [], this.grn, this.pallets = const [], this.pallet, this.done = const {}});
  final bool loading, posting;
  final String? error; // plain message for ErrorLine
  final String? note; // last post: done or saved for later
  final List<PutAwayGrn> grns;
  final String? grn; // open GRN
  final List<PutAwayPallet> pallets;
  final String? pallet; // scanned pallet, waiting for its bin
  final Set<String> done; // pallets put away this session

  PutAwayPallet? get current => pallets.where((p) => p.pcid == pallet).firstOrNull;
  PutAwayPallet? get next => current ?? pallets.where((p) => !done.contains(p.pcid)).firstOrNull;

  static const _keep = Object();
  PutAwayState copyWith({bool? loading, bool? posting, Object? error = _keep, Object? note = _keep, List<PutAwayGrn>? grns, String? grn, List<PutAwayPallet>? pallets, Object? pallet = _keep, Set<String>? done}) =>
      PutAwayState(
        loading: loading ?? this.loading,
        posting: posting ?? this.posting,
        error: identical(error, _keep) ? this.error : error as String?,
        note: identical(note, _keep) ? this.note : note as String?,
        grns: grns ?? this.grns,
        grn: grn ?? this.grn,
        pallets: pallets ?? this.pallets,
        pallet: identical(pallet, _keep) ? this.pallet : pallet as String?,
        done: done ?? this.done,
      );

  @override
  List<Object?> get props => [loading, posting, error, note, grns, grn, pallets, pallet, done];
}
