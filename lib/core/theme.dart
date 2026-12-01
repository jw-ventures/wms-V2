import 'package:flutter/material.dart';

/// Tokens from the FigCraft file (JWL-WMS-v2). Light theme only for now.
abstract final class C {
  static const paper = Color(0xFFF4F2EE); // screen background
  static const card = Color(0xFFFFFFFF);
  static const ink = Color(0xFF111111); // text, primary button, status board
  static const signal = Color(0xFFFF5A1F); // the one accent per screen
  static const body = Color(0xFF3A3833);
  static const label = Color(0xFF5A5752);
  static const muted = Color(0xFFCFCAC2); // field/secondary borders (passes 3:1)
  static const line = Color(0xFFEEEAE3); // dividers inside cards
  static const boardLine = Color(0xFF2A2A2A); // hairlines on the ink board
  static const boardLabel = Color(0xFFB5B0A8);
  static const ok = Color(0xFF1B7A2B);
  static const okText = Color(0xFF1B5E20);
  static const danger = Color(0xFFC62828);
  static const warnBg = Color(0xFFFFF4D6);
  static const warnLine = Color(0xFFE2B33C);
}

/// Font families named in the design. The TTFs are not bundled yet, so Flutter
/// falls back to the platform font until they are added under assets/fonts.
abstract final class F {
  static const sans = 'Space Grotesk';
  static const mono = 'JetBrains Mono';
  static const hindi = 'Noto Sans Devanagari';
}

abstract final class T {
  static const eyebrow = TextStyle(fontFamily: F.sans, fontSize: 13, fontWeight: FontWeight.w600, letterSpacing: 1.56, color: C.label);
  static const title = TextStyle(fontFamily: F.sans, fontSize: 32, fontWeight: FontWeight.w700, letterSpacing: -0.64, color: C.ink, height: 1.15);
  static const hindi = TextStyle(fontFamily: F.hindi, fontSize: 16, color: C.label);
  static const body = TextStyle(fontFamily: F.sans, fontSize: 15, color: C.body, height: 1.35);
  static const strong = TextStyle(fontFamily: F.sans, fontSize: 15, fontWeight: FontWeight.w600, color: C.ink);
  static const button = TextStyle(fontFamily: F.sans, fontSize: 20, fontWeight: FontWeight.w700);
  static const value = TextStyle(fontFamily: F.mono, fontSize: 20, fontWeight: FontWeight.w700, color: C.ink);
  static const monoSmall = TextStyle(fontFamily: F.mono, fontSize: 15, fontWeight: FontWeight.w700, color: C.ink);
}

ThemeData buildTheme() => ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: C.paper,
      fontFamily: F.sans,
      colorScheme: ColorScheme.fromSeed(seedColor: C.signal, primary: C.ink, surface: C.paper),
      textSelectionTheme: const TextSelectionThemeData(cursorColor: C.signal),
    );
