part of 'session_bloc.dart';

sealed class SessionEvent {
  const SessionEvent();
}

/// Re-read the store after something saved to it (enrolment, login, onboarding).
final class SessionRefreshed extends SessionEvent {
  const SessionRefreshed();
}

final class AppPaused extends SessionEvent {
  const AppPaused();
}

final class AppResumed extends SessionEvent {
  const AppResumed();
}

final class LockRequested extends SessionEvent {
  const LockRequested();
}

final class UnlockRequested extends SessionEvent {
  const UnlockRequested(this.pin);
  final String pin;
}

final class PinSet extends SessionEvent {
  const PinSet(this.pin, {this.shiftStart});
  final String pin;
  final DateTime? shiftStart; // chosen on Set PIN; null keeps the login time
}

final class ShiftEnded extends SessionEvent {
  const ShiftEnded();
}
