import 'package:flutter/material.dart';

const wall = Color(0xffdbe4cb);
const rail = Color(0xffb9c7a3);
const ink = Color(0xff2b1b33);
const soft = Color(0xff66586c);
const line = Color(0xffe6e0e8);
const leaf = Color(0xff53613f);
const bad = Color(0xffb3241b);
const paper = Colors.white;

/// One colour for each person. Strong colour belongs to people only.
const tones = [Color(0xffd63a28), Color(0xff1f4fc4), Color(0xff0c7a5b), Color(0xff8a3a8f)];

/// The key tag as it is drawn on the web. Everything swings from the ring.
const keySize = Size(150, 212), keyRing = 16.0;
const keyOutline = 'M75 30C82 30 86 33 91 39L143 107C149 115 149 123 143 131L91 199C81 211 69 211 59 199L7 131C1 123 1 115 7 107L59 39C64 33 68 30 75 30Z';

const tabular = [FontFeature.tabularFigures()];

final look = ThemeData(
  fontFamily: 'Rubik',
  scaffoldBackgroundColor: wall,
  colorScheme: ColorScheme.fromSeed(seedColor: ink, primary: ink, surface: wall, onSurface: ink, error: bad),
  textTheme: const TextTheme(
    headlineLarge: TextStyle(fontSize: 36, letterSpacing: 0, height: 1.12, fontWeight: FontWeight.w600, color: ink),
    headlineSmall: TextStyle(fontSize: 22, letterSpacing: 0, height: 1.25, fontWeight: FontWeight.w600, color: ink),
    titleMedium: TextStyle(fontSize: 17, letterSpacing: 0, height: 1.4, fontWeight: FontWeight.w600, color: ink),
    bodyLarge: TextStyle(fontSize: 16, letterSpacing: 0, height: 1.5, color: leaf),
    bodyMedium: TextStyle(fontSize: 15, letterSpacing: 0, height: 1.45, color: ink),
    bodySmall: TextStyle(fontSize: 13, letterSpacing: 0, height: 1.4, color: soft),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: const Color(0xfffaf8fb),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: line),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: const BorderSide(color: ink, width: 1.5),
    ),
  ),
);
