import 'package:flutter/material.dart';

import '../core/theme.dart';

/// Departure-board list: ink panel, column header, rows with hairlines.
/// The [now] row is drawn in signal orange (one per board).
class Board extends StatelessWidget {
  const Board({super.key, required this.columns, required this.rows, this.top, this.flex = const [3, 1, 1]});
  final List<String> columns;
  final List<BoardLine> rows;
  final List<int> flex;
  final Widget? top;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (top != null) Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 12), child: top),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Row(children: [
              for (final (i, c) in columns.indexed)
                Expanded(flex: flex[i], child: Text(c.toUpperCase(), textAlign: i == columns.length - 1 && i > 0 ? TextAlign.end : TextAlign.start, style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 11))),
            ]),
          ),
          for (final r in rows) _row(r),
          if (rows.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('Nothing here right now.', textAlign: TextAlign.center, style: T.body.copyWith(color: C.boardLabel))),
        ]),
      );

  Widget _row(BoardLine r) {
    final fg = r.now ? C.ink : Colors.white;
    final cells = [
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (r.kicker != null) Text(r.kicker!.toUpperCase(), style: T.eyebrow.copyWith(color: r.now ? C.ink : C.boardLabel, fontSize: 11, letterSpacing: 1)),
        Text(r.title, style: T.monoSmall.copyWith(color: fg, fontSize: 16), overflow: TextOverflow.ellipsis),
        if (r.sub != null) Text(r.sub!, style: T.body.copyWith(color: r.now ? C.ink : C.boardLabel, fontSize: 12), overflow: TextOverflow.ellipsis),
      ]),
      for (final (i, c) in r.cells.indexed)
        Align(
          alignment: i == r.cells.length - 1 ? Alignment.centerRight : Alignment.centerLeft,
          child: c == 'NOW'
              ? Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), color: C.ink, child: Text('NOW', style: T.monoSmall.copyWith(color: Colors.white, fontSize: 12)))
              : Text(c, style: T.monoSmall.copyWith(color: r.highlight ? C.signal : fg, fontSize: 14)),
        ),
    ];
    return Semantics(
      button: r.onTap != null,
      child: Material(
        color: r.now ? C.signal : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: r.onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: r.now ? null : const BoxDecoration(border: Border(top: BorderSide(color: C.boardLine))),
            child: Row(children: [for (final (i, c) in cells.indexed) Expanded(flex: flex[i.clamp(0, flex.length - 1)], child: c)]),
          ),
        ),
      ),
    );
  }
}

class BoardLine {
  const BoardLine({required this.title, this.kicker, this.sub, this.cells = const [], this.now = false, this.highlight = false, this.onTap});
  final String title;
  final String? kicker, sub;
  final List<String> cells;
  final bool now, highlight;
  final VoidCallback? onTap;
}

/// Big numbers across the top of a board: "14 done today · 6 waiting · 2 to sync".
class StatsRow extends StatelessWidget {
  const StatsRow(this.stats, {super.key, this.dark = true});
  final List<(String, String)> stats;
  final bool dark;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (i, (v, l)) in stats.indexed)
          Expanded(
            child: Semantics(
              label: '$v $l',
              excludeSemantics: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(v, style: T.value.copyWith(fontSize: 24, color: i == stats.length - 1 && v != '0' ? C.signal : (dark ? Colors.white : C.ink))),
                Text(l, style: T.body.copyWith(fontSize: 12, color: dark ? C.boardLabel : C.label)),
              ]),
            ),
          ),
      ]);
}

/// Pill tabs inside a board header: Mine · 6 | Zone · 11 | Done · 14.
class BoardTabs extends StatelessWidget {
  const BoardTabs({super.key, required this.tabs, required this.selected, required this.onSelected});
  final List<String> tabs;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(color: const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(14)),
        child: Row(children: [
          for (final (i, t) in tabs.indexed)
            Expanded(
              child: Semantics(
                selected: i == selected,
                button: true,
                child: GestureDetector(
                  onTap: () => onSelected(i),
                  child: Container(
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: i == selected ? C.paper : null, borderRadius: BorderRadius.circular(10)),
                    child: Text(t, style: T.strong.copyWith(fontSize: 13, color: i == selected ? C.ink : Colors.white)),
                  ),
                ),
              ),
            ),
        ]),
      );
}
