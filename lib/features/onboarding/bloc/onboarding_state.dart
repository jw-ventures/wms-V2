part of 'onboarding_bloc.dart';

/// Which screen shows: intro 0–2, permissions 3–6, notice 7, profile 8.
class OnboardingState extends Equatable {
  const OnboardingState({this.step = 0, this.done = false});
  final int step;
  final bool done;

  static const intro = 0, perms = 3, notice = 7, profile = 8;

  @override
  List<Object?> get props => [step, done];
}
