import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/mock.dart';
import '../core/theme.dart';
import 'buttons.dart';
import 'layout.dart';

/// Role-based bottom tabs; Scan is always the raised centre button.
class NavBar extends StatelessWidget {
  const NavBar({super.key, required this.role, required this.index, required this.onTap, this.badge = 0});
  final Role role;
  final int index;
  final ValueChanged<int> onTap;
  final int badge;

  static List<(String, IconData)> tabs(Role r) => [
        switch (r) {
          Role.worker => ('Home', Icons.home_outlined),
          Role.gate => ('Gate', Icons.local_shipping_outlined),
          _ => ('Hub', Icons.dashboard_outlined),
        },
        switch (r) {
          Role.manager => ('Stock', Icons.inventory_2_outlined),
          Role.gate => ('History', Icons.history),
          _ => ('Tasks', Icons.list),
        },
        ('Scan', Icons.qr_code_scanner),
        ('Team', Icons.groups_outlined),
        ('Me', Icons.person_outline),
      ];

  @override
  Widget build(BuildContext context) {
    final t = tabs(role);
    return Container(
      height: 80,
      decoration: const BoxDecoration(color: C.card, border: Border(top: BorderSide(color: C.line))),
      child: Row(children: [
        for (final (i, (label, icon)) in t.indexed)
          Expanded(
            child: i == 2
                ? Center(
                    child: Semantics(
                      button: true,
                      label: 'Scan',
                      child: GestureDetector(
                        onTap: () => onTap(2),
                        child: Container(
                          width: 64,
                          height: 64,
                          decoration: const BoxDecoration(color: C.ink, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Color(0x33111111), blurRadius: 12, offset: Offset(0, 4))]),
                          child: const Icon(Icons.qr_code_scanner, color: C.signal, size: 28),
                        ),
                      ),
                    ),
                  )
                : Semantics(
                    selected: i == index,
                    button: true,
                    child: InkWell(
                      onTap: () => onTap(i),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Badge(isLabelVisible: i == 3 && badge > 0, label: Text('$badge'), child: Icon(icon, color: C.ink)),
                        const SizedBox(height: 2),
                        Text(label, style: TextStyle(fontSize: 12, fontWeight: i == index ? FontWeight.w700 : FontWeight.w500, color: C.ink)),
                        Container(margin: const EdgeInsets.only(top: 3), width: 20, height: 2, color: i == index ? C.signal : Colors.transparent),
                      ]),
                    ),
                  ),
          ),
      ]),
    );
  }
}

/// n/N label plus a segmented bar; done segments ink, current signal.
class ProgressSegments extends StatelessWidget {
  const ProgressSegments({super.key, required this.current, required this.total});
  final int current, total;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Line $current of $total',
        excludeSemantics: true,
        child: Row(children: [
          Text('${current.toString().padLeft(2, '0')}/${total.toString().padLeft(2, '0')}', style: T.monoSmall.copyWith(fontSize: 13)),
          const SizedBox(width: 12),
          for (var i = 1; i <= total; i++)
            Expanded(child: Container(margin: const EdgeInsets.symmetric(horizontal: 2), height: 3, color: i < current ? C.ink : i == current ? C.signal : C.muted)),
        ]),
      );
}

/// Task header: back, task id + urgent tag, subtitle, online chip, call button.
class TaskHeader extends StatelessWidget {
  const TaskHeader({super.key, required this.task, this.call = true, this.close = false});
  final Task task;
  final bool call, close;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          IconSquare(close ? Icons.close : Icons.chevron_left, tooltip: close ? 'Close' : 'Back', onPressed: () => context.pop()),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [Text(task.id, style: T.monoSmall), if (task.urgent) const Tag('Urgent')]),
              Text('${task.type.label}${task.customer.isEmpty ? '' : ' · ${task.customer}'}', style: T.body.copyWith(fontSize: 13, color: C.label)),
            ]),
          ),
          if (call) ...[
            const OnlineChip(),
            const SizedBox(width: 8),
            IconSquare(Icons.call_outlined, dark: true, tooltip: 'Call supervisor', onPressed: () => context.push('/call/out')),
          ],
        ]),
      );
}

/// −  qty  +  with big numbers; glove-size buttons.
class QtyStepper extends StatelessWidget {
  const QtyStepper({super.key, required this.value, required this.onChanged, this.uom = 'EA', this.max});
  final int value;
  final int? max;
  final String uom;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.muted, width: 1.5)),
        child: Row(children: [
          IconSquare(Icons.remove, tooltip: 'Less', onPressed: value > 0 ? () => _set(value - 1) : null),
          Expanded(
            child: Semantics(
              label: '$value $uom',
              child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text('$value', style: T.value.copyWith(fontSize: 32)),
                const SizedBox(width: 4),
                Text(uom, style: T.eyebrow),
              ]),
            ),
          ),
          IconSquare(Icons.add, tooltip: 'More', onPressed: max == null || value < max! ? () => _set(value + 1) : null),
        ]),
      );

  void _set(int v) {
    HapticFeedback.selectionClick();
    onChanged(v);
  }
}

/// [QtyStepper] for stock that comes in fractions (KG, L, M): − and + move by
/// 1 and stop at 0 and [max]; tapping the number lets the worker type an exact
/// qty such as 12.5, so a bin can be emptied in full (issue #13).
class DecimalQtyStepper extends StatelessWidget {
  const DecimalQtyStepper({super.key, required this.value, required this.onChanged, this.uom = 'EA', this.max});
  final num value;
  final num? max;
  final String uom;
  final ValueChanged<num> onChanged;

  static String show(num v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');

  num _clamp(num v) => v < 0 ? 0 : (max != null && v > max! ? max! : v);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.muted, width: 1.5)),
        child: Row(children: [
          IconSquare(Icons.remove, tooltip: 'Less', onPressed: value > 0 ? () => _set(_clamp(value - 1)) : null),
          Expanded(
            child: Semantics(
              label: '${show(value)} $uom',
              button: true,
              hint: 'Tap to type the quantity',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _type(context),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Text(show(value), style: T.value.copyWith(fontSize: 32)),
                  const SizedBox(width: 4),
                  Text(uom, style: T.eyebrow),
                ]),
              ),
            ),
          ),
          IconSquare(Icons.add, tooltip: 'More', onPressed: max == null || value < max! ? () => _set(_clamp(value + 1)) : null),
        ]),
      );

  Future<void> _type(BuildContext context) async {
    final v = await showDialog<num>(context: context, builder: (_) => _QtyDialog(value: show(value), uom: uom, max: max == null ? null : show(max!)));
    if (v != null) _set(_clamp(v));
  }

  void _set(num v) {
    HapticFeedback.selectionClick();
    onChanged(v);
  }
}

/// Typed qty for [DecimalQtyStepper]; owns its controller so it is disposed
/// only after the dialog has closed.
class _QtyDialog extends StatefulWidget {
  const _QtyDialog({required this.value, required this.uom, this.max});
  final String value, uom;
  final String? max;
  @override
  State<_QtyDialog> createState() => _QtyDialogState();
}

class _QtyDialogState extends State<_QtyDialog> {
  late final _c = TextEditingController(text: widget.value);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Quantity (${widget.uom})'),
        content: TextField(
          controller: _c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}'))],
          decoration: InputDecoration(helperText: widget.max == null ? null : 'Up to ${widget.max}'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, num.tryParse(_c.text)), child: const Text('OK')),
        ],
      );
}

/// Light rounded white card (instruction screens stay calm on paper).
class PaperCard extends StatelessWidget {
  const PaperCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20), boxShadow: const [BoxShadow(color: Color(0x0F111111), offset: Offset(0, 8), blurRadius: 24)]),
        // Own Material so ListTile/Checkbox ink shows above the card colour.
        child: Material(type: MaterialType.transparency, child: child),
      );
}

/// Bottom pair: Press trigger (opens camera on phones) + camera square.
class ScanButtons extends StatelessWidget {
  const ScanButtons({super.key, required this.onCamera, this.label = 'Press trigger'});
  final VoidCallback onCamera;
  final String label;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: PrimaryButton(label, icon: Icons.qr_code_scanner, onPressed: onCamera)),
        const SizedBox(width: 8),
        IconSquare(Icons.photo_camera_outlined, size: 72, tooltip: 'Scan with camera', onPressed: onCamera),
      ]);
}

/// Simple header for list screens: back/close + title + trailing.
class ListHeader extends StatelessWidget {
  const ListHeader(this.title, {super.key, this.close = false, this.back = true, this.trailing});
  final String title;
  final bool close, back;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          if (back) ...[IconSquare(close ? Icons.close : Icons.chevron_left, tooltip: close ? 'Close' : 'Back', onPressed: () => context.pop()), const SizedBox(width: 12)],
          Expanded(child: Semantics(header: true, child: Text(title, style: T.title.copyWith(fontSize: 24)))),
          ?trailing,
        ]),
      );
}

/// Grey outlined tile button with icon over label (Move / Part info / Report).
class TileButton extends StatelessWidget {
  const TileButton(this.label, this.icon, {super.key, required this.onPressed});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Material(
        color: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.muted, width: 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed,
          child: SizedBox(height: 72, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(icon, color: C.ink), const SizedBox(height: 4), Text(label, style: T.strong.copyWith(fontSize: 13))])),
        ),
      );
}

/// Wrap of selectable chips (reasons, filters). Selected = ink with a tick.
class ChipChoice extends StatelessWidget {
  const ChipChoice({super.key, required this.options, required this.selected, required this.onSelected, this.label});
  final String? label;
  final List<String> options;
  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (label != null) ...[Text(label!.toUpperCase(), style: T.eyebrow), const SizedBox(height: 8)],
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in options)
            Semantics(
              selected: o == selected,
              button: true,
              child: Material(
                color: o == selected ? C.ink : C.card,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: o == selected ? BorderSide.none : const BorderSide(color: C.muted, width: 1.5)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onSelected(o),
                  child: Container(
                    height: 48,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (o == selected) ...[const Icon(Icons.check, size: 16, color: Colors.white), const SizedBox(width: 6)],
                      Text(o, style: T.strong.copyWith(fontSize: 14, color: o == selected ? Colors.white : C.ink)),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ]);
}

/// Stands in for a screen whose data needs the coming chat/notification
/// backend, so the app shows no sample people, alerts or numbers (issue #9).
class EmptyFeature extends StatelessWidget {
  const EmptyFeature(this.title, {super.key, this.back = true, this.body = 'This needs the team and notifications service, which is not connected yet.'});
  final String title, body;
  final bool back;
  @override
  Widget build(BuildContext context) => AppPage(
        top: ListHeader(title, back: back),
        children: [const SizedBox(height: 24), TitleBlock(title: 'Nothing here yet', body: body)],
      );
}
