import 'package:flutter/material.dart';

import '../core/theme.dart';

/// 72px ink button, full width, bottom of the screen. Design rule: show the
/// signal arrow when moving on ([arrow]); centre the label when committing.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.label, {super.key, required this.onPressed, this.arrow = false, this.busy = false, this.icon});
  final String label;
  final VoidCallback? onPressed;
  final bool arrow, busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final text = Text(label, style: T.button.copyWith(color: Colors.white), overflow: TextOverflow.ellipsis, maxLines: 1);
    return Semantics(
      button: true,
      enabled: enabled,
      child: Material(
        color: enabled ? C.ink : C.ink.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: enabled ? onPressed : null,
          child: SizedBox(
            height: 72,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: busy
                  ? const Center(child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)))
                  : Row(
                      mainAxisAlignment: arrow ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
                      children: [
                        if (icon != null) ...[Icon(icon, color: C.signal, size: 26), const SizedBox(width: 12)],
                        arrow ? Expanded(child: text) : Flexible(child: text),
                        if (arrow) const Icon(Icons.arrow_forward, color: C.signal, size: 26),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 56px white button with the `muted` border.
class SecondaryButton extends StatelessWidget {
  const SecondaryButton(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Material(
        color: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: C.muted, width: 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onPressed,
          child: SizedBox(height: 56, width: double.infinity, child: Center(child: Text(label, style: T.strong))),
        ),
      );
}

/// 56px square icon button (back chevron, camera, close).
class IconSquare extends StatelessWidget {
  const IconSquare(this.icon, {super.key, required this.onPressed, required this.tooltip, this.size = 56, this.dark = false});
  final IconData icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: dark ? C.ink : C.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: dark ? BorderSide.none : const BorderSide(color: C.muted, width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: SizedBox.square(dimension: size, child: Icon(icon, color: dark ? Colors.white : C.ink)),
          ),
        ),
      );
}
