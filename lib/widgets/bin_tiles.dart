import 'package:flutter/material.dart';

import '../core/theme.dart';

/// A bin code as split-flap tiles: `C3-B-32-B` → C 3 B 3 2 B, the last part in
/// signal. Tiles shrink from [max] to 36 so long codes still fit and wrap.
class BinTiles extends StatelessWidget {
  const BinTiles(this.code, {super.key, this.max = 56, this.dark = false});
  final String code;
  final double max;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final parts = code.split('-');
    final chars = parts.join().length;
    return LayoutBuilder(builder: (context, c) {
      final size = ((c.maxWidth - (chars - 1) * 4) / chars).clamp(max < 36 ? max : 36.0, max);
      return Semantics(
        label: 'Bin ${parts.join(' ')}',
        excludeSemantics: true,
        child: Wrap(spacing: 4, runSpacing: 4, children: [
          for (final (pi, p) in parts.indexed)
            for (final ch in p.split(''))
              Container(
                width: size * .78,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: pi == parts.length - 1 ? C.signal : (dark ? C.paper : C.ink),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(ch, style: TextStyle(fontFamily: F.mono, fontWeight: FontWeight.w800, fontSize: size * .62, color: pi == parts.length - 1 || dark ? C.ink : Colors.white)),
              ),
        ]),
      );
    });
  }
}
