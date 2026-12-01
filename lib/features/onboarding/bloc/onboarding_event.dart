part of 'onboarding_bloc.dart';

sealed class OnboardingEvent {
  const OnboardingEvent();
}

final class NextStep extends OnboardingEvent {
  const NextStep();
}

final class IntroSkipped extends OnboardingEvent {
  const IntroSkipped();
}

final class PermissionAllowed extends OnboardingEvent {
  const PermissionAllowed(this.permissions);
  final List<Permission> permissions;
}

final class NoticeAccepted extends OnboardingEvent {
  const NoticeAccepted();
}

final class ProfileSubmitted extends OnboardingEvent {
  const ProfileSubmitted(this.lang, this.shiftName, this.zone);
  final String lang, shiftName, zone;
}
