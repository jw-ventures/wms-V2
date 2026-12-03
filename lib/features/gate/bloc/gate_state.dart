part of 'gate_bloc.dart';

class GateSent extends Equatable {
  const GateSent(this.vehicle, this.action, this.n);
  final String vehicle;
  final GateAction action;
  final int n; // makes two sends distinct

  @override
  List<Object?> get props => [vehicle, action, n];
}

class GateState extends Equatable {
  const GateState({this.pass, this.point, this.invoice = '', this.photos = const [], this.loading = false, this.busy = false, this.error, this.sent});
  final GatePass? pass;
  final String? point;
  final String invoice;
  final List<String> photos; // local paths
  final bool loading, busy;
  final String? error;
  final GateSent? sent;

  int get sentCount => sent?.n ?? 0;

  static const _keep = Object();
  GateState copyWith({String? point, String? invoice, List<String>? photos, bool? busy, Object? error = _keep}) => GateState(
        pass: pass,
        point: point ?? this.point,
        invoice: invoice ?? this.invoice,
        photos: photos ?? this.photos,
        loading: loading,
        busy: busy ?? this.busy,
        error: identical(error, _keep) ? this.error : error as String?,
        sent: sent,
      );

  @override
  List<Object?> get props => [pass?.gateNo, pass?.existing, point, invoice, photos, loading, busy, error, sent];
}
