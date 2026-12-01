import 'package:flutter/material.dart';

import '../core/theme.dart';

/// The app's signature ink panel: a header label (+ optional tag), then
/// label/value rows split by hairlines, values in mono.
class StatusBoard extends StatelessWidget {
  const StatusBoard({super.key, this.title, this.tag, required this.rows, this.footer});
  final String? title;
  final Widget? tag;
  final List<BoardRow> rows;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
        decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title != null || tag != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(child: title == null ? const SizedBox() : Text(title!.toUpperCase(), style: T.eyebrow.copyWith(color: C.boardLabel))),
                ?tag,
              ]),
            ),
          for (final r in rows) r,
          ?footer,
        ]),
      );
}

class BoardRow extends StatelessWidget {
  const BoardRow(this.label, this.value, {super.key, this.highlight = false, this.stacked = false, this.note});
  final String label, value;
  final String? note;
  final bool highlight, stacked;

  @override
  Widget build(BuildContext context) {
    final l = Text(label.toUpperCase(), style: T.eyebrow.copyWith(color: C.boardLabel, fontSize: 12));
    final v = Text(value,
        style: T.monoSmall.copyWith(color: highlight ? C.signal : Colors.white, fontSize: highlight ? 18 : 15),
        overflow: TextOverflow.ellipsis,
        textAlign: stacked ? TextAlign.start : TextAlign.end);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.boardLine))),
      child: Semantics(
        label: '$label: $value',
        excludeSemantics: true,
        child: stacked
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [l, const SizedBox(height: 4), v])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [l, const SizedBox(width: 12), Expanded(child: v)]),
                if (note != null) Text(note!, style: T.body.copyWith(color: C.boardLabel, fontSize: 13)),
              ]),
      ),
    );
  }
}
