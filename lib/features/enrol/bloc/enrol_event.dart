part of 'enrol_bloc.dart';

sealed class EnrolEvent {
  const EnrolEvent();
}

/// A setup QR was read (trigger or camera).
final class QrScanned extends EnrolEvent {
  const QrScanned(this.raw);
  final String raw;
}

/// "Enrol device" on the confirm screen.
final class EnrolConfirmed extends EnrolEvent {
  const EnrolConfirmed();
}

final class ManualSignInRequested extends EnrolEvent {
  const ManualSignInRequested(this.server, this.user, this.password);
  final String server, user, password;
}

final class CompanyPicked extends EnrolEvent {
  const CompanyPicked(this.company);
  final String company;
}

final class PlantPicked extends EnrolEvent {
  const PlantPicked(this.plant);
  final String plant;
}

/// Turns the manual company/plant pick into the same pending enrolment a QR gives.
final class ManualChoiceUsed extends EnrolEvent {
  const ManualChoiceUsed();
}
