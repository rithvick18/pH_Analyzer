import 'package:flutter/material.dart';

class LabTheme {
  // pH accents used for text and graphics on light surfaces.
  static const Color phAcidicRed = Color(0xFFAB2529);
  static const Color phAcidicOrange = Color(0xFF8E4400);
  static const Color phNeutralGreen = Color(0xFF17663A);
  static const Color phBasicBlue = Color(0xFF00628A);
  static const Color phAlkalinePurple = Color(0xFF743691);

  static Color getPhColor(double ph) {
    if (ph < 3.0) return phAcidicRed;
    if (ph < 5.0) return phAcidicOrange;
    if (ph < 6.5) return const Color(0xFF735A00); // Yellow
    if (ph <= 7.5) return phNeutralGreen;
    if (ph < 10.0) return phBasicBlue;
    if (ph < 12.0) return const Color(0xFF4344A8); // Indigo
    return phAlkalinePurple;
  }

  static String getPhCategory(double ph) {
    if (ph < 3.5) return 'Strongly Acidic';
    if (ph < 6.5) return 'Slightly Acidic';
    if (ph <= 7.5) return 'Neutral';
    if (ph < 10.5) return 'Slightly Alkaline';
    return 'Alkaline';
  }
}
