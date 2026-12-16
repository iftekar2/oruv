import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Palette for the Waterllama-inspired Oruv redesign.
class OC {
  static const bg = Colors.white;
  static const ink = Color(0xFF1B2433);
  static const inkSoft = Color(0xFF4E5A6B);
  static const muted = Color(0xFF98A3B3);
  static const line = Color(0xFFEDF1F6);
  static const field = Color(0xFFF4F6FA);

  static const blue = Color(0xFF1273EB);
  static const blueDeep = Color(0xFF0B4FB3);
  static const navy = Color(0xFF0E2A5C);

  static const sky = Color(0xFFCFE7FF);
  static const skyDeep = Color(0xFFA6D2FF);

  static const purple = Color(0xFF8B7CF6);
  static const pink = Color(0xFFF062A8);
}

TextStyle oText(
  double size, {
  FontWeight w = FontWeight.w800,
  Color c = OC.ink,
  double? h,
  double ls = 0,
}) =>
    GoogleFonts.nunito(
      fontSize: size,
      fontWeight: w,
      color: c,
      height: h,
      letterSpacing: ls,
    );

String fmtMin(num minutes) {
  final m = minutes.round();
  if (m < 60) return '${m}m';
  final h = m ~/ 60;
  final r = m % 60;
  return r == 0 ? '${h}h' : '${h}h ${r.toString().padLeft(2, '0')}m';
}
