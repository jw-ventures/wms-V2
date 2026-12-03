import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/epicor/friendly_error.dart';
import '../../../core/queue.dart';
import '../data/move_repo.dart';

part 'move_event.dart';
part 'move_state.dart';

/// M10 Move stock. Location: scan pallet → scan bin. Pallet: scan product or
/// source pallet → set qty → scan destination pallet. Ex-bond: find BOE →
/// pick pallets → scan bin (or clear in place). Each post is queued as `move`.
/// With no [repo] (sample mode) lookups return [MoveSamples] and posts succeed locally.
class MoveBloc extends Bloc<MoveEvent, MoveState> {
  MoveBloc({this.repo, this.queue}) : super(const MoveState()) {
    on<MoveTabChanged>((e, emit) => emit(MoveState(tab: e.tab)));
    on<MoveModeChanged>((e, emit) => emit(MoveState(tab: MoveTab.pallet, fromProduct: e.fromProduct)));
    on<MoveQtyChanged>(_qty);
    on<MoveScanned>(_scan, transformer: sequential());
    on<BoeSearched>(_search, transformer: restartable());
    on<BoeChosen>(_choose, transformer: restartable());
    on<BondedToggled>((e, emit) {
      final p = {...state.picked};
      p.remove(e.pcid) || p.add(e.pcid);
      emit(state.copyWith(picked: p, error: null));
    });
    on<ExBondInPlace>((e, emit) => _guard(emit, () => _exBond(emit, null)), transformer: sequential());
  }
  final MoveRepo? repo;
  final OfflineQueue? queue;

  void _qty(MoveQtyChanged e, Emitter<MoveState> emit) {
    final i = e.index;
    if (i == null) return emit(state.copyWith(qty: e.qty.clamp(0, state.product?.onHand ?? 0)));
    emit(state.copyWith(moves: [...state.moves]..[i] = e.qty.clamp(0, state.pallet!.items[i].qty)));
  }

  Future<void> _guard(Emitter<MoveState> emit, Future<void> Function() run) async {
    emit(state.copyWith(busy: true, error: null, note: null));
    try {
      await run();
      emit(state.copyWith(busy: false));
    } catch (x) {
      emit(state.copyWith(busy: false, error: friendly(x)));
    }
  }

  Future<void> _scan(MoveScanned e, Emitter<MoveState> emit) {
    final code = e.code.trim().toUpperCase();
    final r = repo;
    return _guard(emit, () async {
      switch (state.tab) {
        case MoveTab.location:
          final p = state.pallet;
          if (p == null) return emit(state.copyWith(pallet: r == null ? MoveSamples.pallet(code) : await r.pallet(code)));
          if (await _send('Move · ${p.pcid} → $code', MoveRepo.locationJob(p, code))) return _done(emit, 'Saved: ${p.pcid} → $code.');
          _done(emit, 'Moved ${p.pcid} to $code.');
        case MoveTab.pallet when state.fromProduct:
          final l = state.product;
          if (l == null) {
            final got = r == null ? MoveSamples.stock(code) : await r.product(code);
            return emit(state.copyWith(product: got, qty: got.onHand));
          }
          if (state.qty <= 0) throw const EpicorError('Set how many to put on the pallet.');
          final queued = await _send('Move · ${l.part} → $code', MoveRepo.productJob(l, state.qty, code));
          _done(emit, queued ? 'Saved: ${state.qty} ${l.part} → $code.' : 'Put ${state.qty} ${l.part} on pallet $code.');
        case MoveTab.pallet:
          final p = state.pallet;
          if (p == null) {
            final got = r == null ? MoveSamples.pallet(code) : await r.palletContents(code);
            return emit(state.copyWith(pallet: got, moves: [for (final i in got.items) i.qty]));
          }
          if (code == p.pcid) throw const EpicorError('Source and destination pallet cannot be the same.');
          if (!state.moves.any((q) => q > 0)) throw const EpicorError('Set how many to move.');
          var queued = false;
          for (final (i, item) in p.items.indexed) {
            if (state.moves[i] > 0) queued |= await _send('Move · ${p.pcid} ${item.part} → $code', MoveRepo.palletJob(p, item, state.moves[i], code));
          }
          _done(emit, queued ? 'Saved: ${p.pcid} → $code.' : 'Moved stock from ${p.pcid} to pallet $code.');
        case MoveTab.exbond:
          if (state.boe == null) return _searchNow(code, emit);
          await _exBond(emit, code);
      }
    });
  }

  /// Back to the first scan of this tab with a success line.
  void _done(Emitter<MoveState> emit, String note) => emit(MoveState(tab: state.tab, fromProduct: state.fromProduct, note: note));

  /// Queues one post. True when it is saved for later; throws Epicor's refusal.
  Future<bool> _send(String label, Map<String, dynamic> payload) async {
    final q = queue;
    if (repo == null || q == null) return false;
    final left = await sendJob(q, 'move', label, payload);
    if (left?.status == 'failed') throw EpicorError(left!.error ?? 'Epicor refused this move.');
    return left != null;
  }

  Future<void> _search(BoeSearched e, Emitter<MoveState> emit) async {
    await Future<void>.delayed(const Duration(milliseconds: 400)); // typing debounce; restartable drops stale ones
    await _guard(emit, () => _searchNow(e.text.trim(), emit));
  }

  Future<void> _searchNow(String text, Emitter<MoveState> emit) async {
    final r = repo;
    if (text.isEmpty) return emit(state.copyWith(boes: const []));
    emit(state.copyWith(boes: r == null ? MoveSamples.boes : await r.boes(text), boe: null, bonded: const [], picked: const {}));
  }

  Future<void> _choose(BoeChosen e, Emitter<MoveState> emit) => _guard(emit, () async {
        final r = repo;
        final b = r == null ? MoveSamples.bonded : await r.bonded(e.boe.boe);
        if (b.isEmpty) throw EpicorError('No bonded pallets left on BOE ${e.boe.boe}.');
        emit(state.copyWith(boe: e.boe, boes: const [], bonded: b, picked: const {}));
      });

  /// v1 ExBondTransferCommandHandler: qty check, then per pallet transfer +
  /// PartTran stamp, then the BOE's remaining qty on UD21. [to] null = stay put.
  Future<void> _exBond(Emitter<MoveState> emit, String? to) async {
    final b = state.boe!;
    final picked = state.bonded.where((p) => state.picked.contains(p.pcid)).toList();
    if (picked.isEmpty) throw const EpicorError('Tap the pallets to clear first.');
    final total = picked.fold<num>(0, (s, p) => s + p.qty);
    if (!b.any && total > b.remaining) throw EpicorError('These pallets hold $total, more than the ${b.remaining} left on ${b.doc}.');
    var queued = false, sent = <String>{};
    String? stop;
    for (final p in picked) {
      try {
        queued |= await _send('Ex-bond ${b.doc} · ${p.pcid}', MoveRepo.exBondJob(b, p, to ?? p.bin));
        sent.add(p.pcid);
      } on EpicorError catch (x) {
        stop = x.message;
        break;
      }
    }
    // Remaining qty counts only what was taken (v1 counted every pallet, even refused ones).
    final left = b.any ? 0 : b.remaining - picked.where((p) => sent.contains(p.pcid)).fold<num>(0, (s, p) => s + p.qty);
    if (sent.isNotEmpty) queued |= await _send('Ex-bond ${b.doc} · BOE qty', MoveRepo.boeJob(b, left));
    final rest = state.bonded.where((p) => !sent.contains(p.pcid)).toList();
    emit(state.copyWith(
      boe: left <= 0 || rest.isEmpty ? null : Boe(b.company, b.keys, b.boe, left, b.any),
      bonded: left <= 0 ? const [] : rest,
      picked: const {},
      note: sent.isEmpty ? null : '${queued ? 'Saved' : 'Cleared'} ${sent.length} pallet${sent.length == 1 ? '' : 's'} on ${b.doc}.',
    ));
    if (stop != null) throw EpicorError(stop);
  }
}
