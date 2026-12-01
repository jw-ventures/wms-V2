import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/theme.dart';
import 'buttons.dart';

/// Every screen: paper background, 16/24/24/24 padding, scrolling body and
/// the actions pinned at the bottom within thumb reach.
class AppPage extends StatelessWidget {
  const AppPage({super.key, required this.children, this.actions = const [], this.top, this.background = C.paper});
  final Widget? top;
  final List<Widget> children;
  final List<Widget> actions;
  final Color background;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
            child: Column(children: [
              ?top,
              Expanded(
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
                ),
              ),
              for (final (i, a) in actions.indexed) ...[if (i > 0) const SizedBox(height: 8), a],
            ]),
          ),
        ),
      );
}

/// Eyebrow · title + Hindi echo · supporting line.
class TitleBlock extends StatelessWidget {
  const TitleBlock({super.key, this.eyebrow, required this.title, this.hindi, this.body, this.eyebrowColor});
  final String? eyebrow, hindi, body;
  final String title;
  final Color? eyebrowColor;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (eyebrow != null) Text(eyebrow!.toUpperCase(), style: T.eyebrow.copyWith(color: eyebrowColor)),
        const SizedBox(height: 8),
        Semantics(header: true, child: Text(title, style: T.title)),
        if (hindi != null) Text(hindi!, style: T.hindi),
        if (body != null) ...[const SizedBox(height: 6), Text(body!, style: T.body)],
      ]);
}

/// Top row: back chevron (or nothing) and an optional right-side widget.
class TopBar extends StatelessWidget {
  const TopBar({super.key, this.back = true, this.trailing, this.onBack});
  final bool back;
  final Widget? trailing;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 24),
        child: Row(children: [
          if (back) IconSquare(Icons.chevron_left, tooltip: 'Back', onPressed: onBack ?? () => context.pop()),
          const Spacer(),
          ?trailing,
        ]),
      );
}

/// The J W L tiles.
class JwlMark extends StatelessWidget {
  const JwlMark({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'JWL Warehouse',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (l, bg) in [('J', C.ink), ('W', C.ink), ('L', C.signal)]) ...[
            Container(
              width: 24,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
              child: Text(l, style: TextStyle(fontFamily: F.mono, fontSize: 22, fontWeight: FontWeight.w800, color: bg == C.ink ? Colors.white : C.ink)),
            ),
            const SizedBox(width: 3),
          ],
          const SizedBox(width: 9),
          const Text('Warehouse', style: TextStyle(fontFamily: F.sans, fontSize: 15, fontWeight: FontWeight.w700, color: C.ink)),
        ]),
      );
}

/// Small uppercase chip: NOT SET UP, IT ONLY, TEMPORARY PASSWORD, URGENT.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = C.signal, this.textColor = C.ink});
  final String text;
  final Color color, textColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
        child: Text(text.toUpperCase(), style: TextStyle(fontFamily: F.sans, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1, color: textColor)),
      );
}

/// Green online dot + word (status never by colour alone).
class OnlineChip extends StatelessWidget {
  const OnlineChip({super.key, this.online = true});
  final bool online;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.circle, size: 8, color: online ? C.ok : C.label),
        const SizedBox(width: 6),
        Text(online ? 'Online' : 'Offline', style: TextStyle(fontFamily: F.sans, fontSize: 13, fontWeight: FontWeight.w600, color: online ? C.okText : C.label)),
      ]);
}

/// Yellow warning box (unsynced work, etc).
class WarnBox extends StatelessWidget {
  const WarnBox({super.key, required this.title, required this.body});
  final String title, body;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: C.warnBg, border: Border.all(color: C.warnLine, width: 1.5), borderRadius: BorderRadius.circular(16)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFFB07800)),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: T.strong), Text(body, style: T.body)])),
        ]),
      );
}

/// Shows an error under a form, in words with an icon.
class ErrorLine extends StatelessWidget {
  const ErrorLine(this.message, {super.key});
  final String? message;

  @override
  Widget build(BuildContext context) => message == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Semantics(
            liveRegion: true,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.error_outline, color: C.danger, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(message!, style: T.body.copyWith(color: C.danger))),
            ]),
          ),
        );
}
