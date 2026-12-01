part of 'home_bloc.dart';

class PostResult extends Equatable {
  const PostResult(this.taskId, this.refused, this.n);
  final String taskId;
  final String? refused; // Epicor's plain message when a line was refused
  final int n; // makes two posts of the same task distinct

  @override
  List<Object?> get props => [taskId, refused, n];
}

class HomeState extends Equatable {
  const HomeState({this.loading = false, this.error, this.posting, this.lastPost});
  final bool loading;
  final String? error; // last load failure, shown on Home
  final String? posting; // task id being posted
  final PostResult? lastPost;

  int get postCount => lastPost?.n ?? 0;

  static const _keep = Object();
  HomeState copyWith({bool? loading, Object? error = _keep, Object? posting = _keep, PostResult? lastPost}) => HomeState(
        loading: loading ?? this.loading,
        error: identical(error, _keep) ? this.error : error as String?,
        posting: identical(posting, _keep) ? this.posting : posting as String?,
        lastPost: lastPost ?? this.lastPost,
      );

  @override
  List<Object?> get props => [loading, error, posting, lastPost];
}
