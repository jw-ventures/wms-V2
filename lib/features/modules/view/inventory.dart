import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme.dart';
import '../../../widgets/buttons.dart';
import '../../../widgets/layout.dart';
import '../../../widgets/status_board.dart';
import 'outbound.dart' show ModuleHead;

/// Find item (RFID locator): 10-bar strength meter.
class FindItemScreen extends StatefulWidget {
  const FindItemScreen({super.key, this.code = 'P-00412'});
  final String code;
  @override
  State<FindItemScreen> createState() => _FindItemScreenState();
}

class _FindItemScreenState extends State<FindItemScreen> {
  int _strength = 3;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    // Simulated signal until the RFID SDK is wired.
    _t = Timer.periodic(const Duration(seconds: 1), (_) => setState(() => _strength = (_strength + Random().nextInt(3) - 0).clamp(1, 10)));
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppPage(
        top: ModuleHead(kicker: 'Find · pallet', title: widget.code, close: true),
        actions: [PrimaryButton('Found it · scan pallet', onPressed: () => context.pushReplacement('/scan/result?code=${widget.code}'))],
        children: [
          TitleBlock(title: _strength > 7 ? 'Very close' : _strength > 4 ? 'Getting warmer' : 'Keep looking', hindi: 'आप पास हैं', body: 'Hold the trigger and point the device around you.'),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: C.ink, borderRadius: BorderRadius.circular(20)),
            child: Column(children: [
              Semantics(
                label: 'Signal $_strength of 10',
                excludeSemantics: true,
                child: SizedBox(
                  height: 160,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (var i = 1; i <= 10; i++)
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          height: 30.0 + i * 13,
                          decoration: BoxDecoration(color: i < _strength ? C.paper : i == _strength ? C.signal : const Color(0xFF2A2A2A), borderRadius: BorderRadius.circular(3)),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              BoardRow('Signal', '$_strength / 10'),
              const BoardRow('Last seen', 'Zone C2'),
            ]),
          ),
          const SizedBox(height: 8),
          Text('The beep gets faster as you get closer. Hearing protection on? Watch the bars.', style: T.body.copyWith(fontSize: 13)),
        ],
      );
}
