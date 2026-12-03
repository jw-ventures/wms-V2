part of 'group_pick_bloc.dart';

class GroupPickState extends Equatable {
  const GroupPickState({this.loading = false, this.error, this.totes = const {}});
  final bool loading;
  final String? error; // plain words: load failed, or the tote is not a bin
  final Map<String, Map<String, String>> totes; // task id → order → tote

  static const _keep = Object();
  GroupPickState copyWith({bool? loading, Object? error = _keep, Map<String, Map<String, String>>? totes}) => GroupPickState(
        loading: loading ?? this.loading,
        error: identical(error, _keep) ? this.error : error as String?,
        totes: totes ?? this.totes,
      );

  @override
  List<Object?> get props => [loading, error, totes];
}
