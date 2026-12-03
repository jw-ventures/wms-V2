part of 'putaway_bloc.dart';

sealed class PutAwayEvent {
  const PutAwayEvent();
}

/// M09 list opened: load the GRNs waiting.
final class PutAwayOpened extends PutAwayEvent {
  const PutAwayOpened();
}

/// One GRN opened: load its pallets.
final class PutAwayGrnOpened extends PutAwayEvent {
  const PutAwayGrnOpened(this.grn);
  final String grn;
}

/// Row tapped instead of scanning the pallet label.
final class PutAwayPalletChosen extends PutAwayEvent {
  const PutAwayPalletChosen(this.pcid);
  final String pcid;
}

/// Trigger or camera read: a pallet label or the bin it goes to.
final class PutAwayScanned extends PutAwayEvent {
  const PutAwayScanned(this.code);
  final String code;
}
