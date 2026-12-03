import 'package:flutter/material.dart';

import '../core/theme.dart';

/// White grouped card of labelled inputs with dividers (Login, Change password).
class FieldCard extends StatelessWidget {
  const FieldCard({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          color: C.card,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x0F111111), offset: Offset(0, 8), blurRadius: 24)],
        ),
        child: Column(children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) const Divider(height: 1, thickness: 1, color: C.line), c],
        ]),
      );
}

/// One row inside a [FieldCard]: small label, big mono value.
class CardField extends StatefulWidget {
  const CardField({super.key, required this.label, required this.controller, this.password = false, this.action = TextInputAction.next, this.onSubmitted, this.autofill});
  final String label;
  final TextEditingController controller;
  final bool password;
  final TextInputAction action;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofill;

  @override
  State<CardField> createState() => _CardFieldState();
}

class _CardFieldState extends State<CardField> {
  bool _hidden = true;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 14, widget.password ? 4 : 20, 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: TextField(
              controller: widget.controller,
              obscureText: widget.password && _hidden,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: widget.action,
              onSubmitted: widget.onSubmitted,
              autofillHints: widget.autofill,
              style: widget.password ? T.value.copyWith(fontFamily: F.sans) : T.value,
              decoration: InputDecoration(
                labelText: widget.label.toUpperCase(),
                labelStyle: T.eyebrow,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.only(top: 6, bottom: 4),
              ),
            ),
          ),
          if (widget.password)
            IconButton(
              iconSize: 24,
              constraints: const BoxConstraints.tightFor(width: 56, height: 56),
              tooltip: _hidden ? 'Show password' : 'Hide password',
              onPressed: () => setState(() => _hidden = !_hidden),
              icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: C.ink),
            ),
        ]),
      );
}

/// Stand-alone 64px input with label above and a 1.5px `muted` border.
class BoxField extends StatelessWidget {
  const BoxField({super.key, required this.label, required this.controller, this.hint, this.lines = 1, this.mono = false, this.keyboard, this.onChanged});
  final TextInputType? keyboard;
  final String label;
  final String? hint;
  final TextEditingController controller;
  final int lines;
  final bool mono;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder b(Color c, [double w = 1.5]) => OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: w));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label.toUpperCase(), style: T.eyebrow),
      const SizedBox(height: 8),
      TextField(
        controller: controller,
        onChanged: onChanged,
        minLines: lines,
        maxLines: lines,
        autocorrect: false,
        keyboardType: keyboard,
        style: mono ? T.value.copyWith(fontSize: 18) : T.body.copyWith(fontSize: 16, color: C.ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: T.body.copyWith(color: C.label),
          filled: true,
          fillColor: C.card,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
          enabledBorder: b(C.muted),
          focusedBorder: b(C.ink, 2),
        ),
      ),
    ]);
  }
}

/// Row of equal pill choices (language, shift). Selected = ink.
class ChoiceRow extends StatelessWidget {
  const ChoiceRow({super.key, required this.options, required this.selected, required this.onSelected, this.label});
  final String? label;
  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (label != null) ...[Text(label!.toUpperCase(), style: T.eyebrow), const SizedBox(height: 8)],
        Row(children: [
          for (final (i, o) in options.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                selected: o == selected,
                button: true,
                child: Material(
                  color: o == selected ? C.ink : C.card,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: o == selected ? BorderSide.none : const BorderSide(color: C.muted, width: 1.5)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onSelected(o),
                    child: SizedBox(height: 56, child: Center(child: Text(o, style: T.strong.copyWith(color: o == selected ? Colors.white : C.ink)))),
                  ),
                ),
              ),
            ),
          ],
        ]),
      ]);
}
