part of 'receiving_bloc.dart';

sealed class ReceivingEvent {
  const ReceivingEvent();
}

/// M05 opened: load the ASNs assigned to this user.
final class ReceivingLoaded extends ReceivingEvent {
  const ReceivingLoaded();
}

/// M06 opened: lines, UOMs, posted GRN lines and the pick lists.
final class AsnOpened extends ReceivingEvent {
  const AsnOpened(this.id);
  final String id;
}

/// Receive-line screen opened: suggests a lot when the ASN has none.
final class LineOpened extends ReceivingEvent {
  const LineOpened(this.id, this.poLine);
  final String id;
  final int poLine;
}

final class LineReceived extends ReceivingEvent {
  const LineReceived(this.id, this.poLine, this.input);
  final String id;
  final int poLine;
  final ReceiveInput input;
}

/// Correct a posted GRN line; qty 0 deletes it.
final class GrnLineChanged extends ReceivingEvent {
  const GrnLineChanged(this.id, this.packLine, this.qty);
  final String id;
  final int packLine, qty;
}

/// M07/M08 opened: rejection reasons and the photos already on the receipt.
final class InfoOpened extends ReceivingEvent {
  const InfoOpened(this.id);
  final String id;
}

/// M08 Save: RcvHead VS_* fields, Epicor names.
final class InfoSaved extends ReceivingEvent {
  const InfoSaved(this.id, this.fields);
  final String id;
  final Map<String, dynamic> fields;
}

final class PhotoTaken extends ReceivingEvent {
  const PhotoTaken(this.id, this.code, this.label, this.path);
  final String id, code, label, path;
}

final class AttachmentOpened extends ReceivingEvent {
  const AttachmentOpened(this.attachment);
  final Attachment attachment;
}

final class PreviewClosed extends ReceivingEvent {
  const PreviewClosed();
}

/// "Complete GRN" once every line is in.
final class GrnCompleted extends ReceivingEvent {
  const GrnCompleted(this.id);
  final String id;
}
