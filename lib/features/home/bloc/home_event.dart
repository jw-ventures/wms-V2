part of 'home_bloc.dart';

sealed class HomeEvent {
  const HomeEvent();
}

/// Load (or reload) the user's tasks from Epicor.
final class HomeRefreshed extends HomeEvent {
  const HomeRefreshed();
}

/// "Post" on S23 Review and post.
final class TaskPostRequested extends HomeEvent {
  const TaskPostRequested(this.task);
  final Task task;
}
