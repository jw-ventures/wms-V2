part of 'gate_bloc.dart';

sealed class GateEvent {
  const GateEvent();
}

/// Gate pass number scanned or typed on M18.
final class GatePassScanned extends GateEvent {
  const GatePassScanned(this.gateNo);
  final String gateNo;
}

/// Ship-to / purchase point, invoice number and photos from M18.
final class GateDraftChanged extends GateEvent {
  const GateDraftChanged({this.point, this.invoice, this.photos});
  final String? point, invoice;
  final List<String>? photos;
}

/// Let in (M18), reject or cancel (M19).
final class GateSubmitted extends GateEvent {
  const GateSubmitted(this.action, {this.reason, this.remark = '', this.photos = const []});
  final GateAction action;
  final int? reason; // UD16 checkbox number, see GateRepo.rejectReasons / cancelReasons
  final String remark;
  final List<String> photos;
}
