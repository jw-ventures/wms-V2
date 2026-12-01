import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// 4 dots + a glove-sized keypad. Calls [onComplete] with the 4 digits, then
/// clears itself. [error] shakes nothing; it shows a line in words.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onComplete, this.error, this.length = 4});
  final ValueChanged<String> onComplete;
  final String? error;
  final int length;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';

  void _tap(String d) {
    HapticFeedback.selectionClick();
    if (_pin.length >= widget.length) return;
    setState(() => _pin += d);
    if (_pin.length == widget.length) {
      final p = _pin;
      setState(() => _pin = '');
      widget.onComplete(p);
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Semantics(
          label: '${_pin.length} of ${widget.length} digits entered',
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < widget.length; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 6),
                width: 16,
                height: 16,
                decoration: BoxDecoration(shape: BoxShape.circle, color: i < _pin.length ? C.ink : null, border: Border.all(color: C.ink, width: 1.5)),
              ),
          ]),
        ),
        if (widget.error != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(widget.error!, style: T.body.copyWith(color: C.danger), textAlign: TextAlign.center)),
        const SizedBox(height: 24),
        for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['', '0', '<']])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              for (final (i, k) in row.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(child: _key(k)),
              ],
            ]),
          ),
      ]);

  Widget _key(String k) {
    if (k.isEmpty) return const SizedBox(height: 64);
    final back = k == '<';
    return Material(
      color: back ? Colors.transparent : C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: back ? BorderSide.none : const BorderSide(color: C.muted, width: 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: back ? () => setState(() => _pin = _pin.isEmpty ? '' : _pin.substring(0, _pin.length - 1)) : () => _tap(k),
        child: SizedBox(
          height: 64,
          child: Center(
            child: back
                ? const Icon(Icons.backspace_outlined, color: C.ink, semanticLabel: 'Delete')
                : Text(k, style: T.value.copyWith(fontSize: 24)),
          ),
        ),
      ),
    );
  }
}
