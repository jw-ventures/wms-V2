import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'theme.dart';

/// Hardware scanners in keyboard-wedge mode type the code then Enter. This
/// catches those keystrokes app-wide while [child] is on screen.
// ponytail: wedge only. DataWedge intent mode needs a platform channel; add it
// when the fleet's scanner models are known (open question in requirements).
class ScanListener extends StatefulWidget {
  const ScanListener({super.key, required this.onScan, required this.child});
  final ValueChanged<String> onScan;
  final Widget child;

  @override
  State<ScanListener> createState() => _ScanListenerState();
}

class _ScanListenerState extends State<ScanListener> {
  final _buf = StringBuffer();

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    // Ignore typing into text fields.
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) return false;
    if (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final code = _buf.toString().trim();
      _buf.clear();
      if (code.isNotEmpty) widget.onScan(code);
      return true;
    }
    final ch = e.character;
    if (ch != null && ch.isNotEmpty) _buf.write(ch);
    return false;
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Full-screen camera scan; returns the first code read, or null.
Future<String?> scanWithCamera(BuildContext context, {String prompt = 'Point at the code'}) =>
    Navigator.of(context).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _CameraScan(prompt)));

class _CameraScan extends StatefulWidget {
  const _CameraScan(this.prompt);
  final String prompt;

  @override
  State<_CameraScan> createState() => _CameraScanState();
}

class _CameraScanState extends State<_CameraScan> {
  bool _done = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white, title: Text(widget.prompt, style: const TextStyle(fontFamily: F.sans))),
        body: MobileScanner(
          onDetect: (c) {
            final v = c.barcodes.firstOrNull?.rawValue;
            if (_done || v == null) return;
            _done = true;
            HapticFeedback.mediumImpact();
            Navigator.of(context).pop(v);
          },
        ),
      );
}
