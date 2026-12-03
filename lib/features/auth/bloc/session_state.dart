part of 'session_bloc.dart';

/// Where the device is in its lifecycle. The router redirects from this alone.
class SessionState extends Equatable {
  const SessionState({this.enrolled = false, this.inShift = false, this.hasPin = false, this.locked = false, this.onboarded = false, this.shiftOver = false, this.wrongPins = 0});
  final bool enrolled, inShift, hasPin, locked, onboarded;

  /// Past the 9-hour mark: the router sends the worker to End shift.
  final bool shiftOver;

  /// Wrong PIN attempts since the last lock; the unlock screen shows the error.
  final int wrongPins;

  SessionState copyWith({int? wrongPins}) =>
      SessionState(enrolled: enrolled, inShift: inShift, hasPin: hasPin, locked: locked, onboarded: onboarded, shiftOver: shiftOver, wrongPins: wrongPins ?? this.wrongPins);

  @override
  List<Object?> get props => [enrolled, inShift, hasPin, locked, onboarded, shiftOver, wrongPins];
}
