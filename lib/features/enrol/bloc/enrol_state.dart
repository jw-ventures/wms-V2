part of 'enrol_bloc.dart';

class EnrolState extends Equatable {
  const EnrolState({this.pending, this.error, this.busy = false, this.saved = false, this.user, this.plants = const [], this.company = '', this.plant = ''});
  final Enrolment? pending; // read from the QR (or the manual pick), waiting for "Enrol device"
  final String? error;
  final bool busy, saved;
  // Manual set-up: IT signs in, then picks company and plant like the 3D Stock page.
  final EpicorUser? user;
  final List<Plant> plants;
  final String company, plant;

  List<Plant> get companyPlants => plants.where((p) => p.company == company).toList();

  EnrolState copy({Enrolment? pending, String? error, bool? busy, bool? saved, EpicorUser? user, List<Plant>? plants, String? company, String? plant}) => EnrolState(
      pending: pending ?? this.pending,
      error: error,
      busy: busy ?? false,
      saved: saved ?? false,
      user: user ?? this.user,
      plants: plants ?? this.plants,
      company: company ?? this.company,
      plant: plant ?? this.plant);

  @override
  List<Object?> get props => [pending?.toJson().toString(), error, busy, saved, user?.id, plants.length, company, plant];
}
