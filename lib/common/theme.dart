import 'package:flutter/material.dart';

final ThemeData appTheme = ThemeData(
  scaffoldBackgroundColor: const Color(
    0xFFF2F2F7,
  ), // Light gray background like Apple Settings
  useMaterial3: true,
  fontFamily: 'SF Pro Display', // Apple's system font
  colorScheme: const ColorScheme.light(
    primary: Color(0xFF007AFF), // Apple's system blue
    secondary: Color(0xFF5856D6), // Apple's system purple
    surface: Color(0xFFF2F2F7),
    onPrimary: Colors.white,
    onSecondary: Colors.white,
    onSurface: Colors.black,
  ),
  textTheme: const TextTheme(
    // Large title like "Dream Avatar"
    headlineLarge: TextStyle(
      fontSize: 34,
      fontWeight: FontWeight.bold,
      color: Colors.black,
      letterSpacing: -0.5,
    ),
    // Section headers
    titleLarge: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w600,
      color: Colors.black,
    ),
    // Body text
    bodyMedium: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w400,
      color: Colors.black,
    ),
    // Button text
    labelLarge: TextStyle(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    ),
  ),
  appBarTheme: const AppBarTheme(
    elevation: 0,
    backgroundColor: Color(0xFFF2F2F7),
    foregroundColor: Colors.black,
    centerTitle: false,
    titleTextStyle: TextStyle(
      fontSize: 34,
      fontWeight: FontWeight.bold,
      color: Colors.black,
      letterSpacing: -0.5,
    ),
  ),
  elevatedButtonTheme: ElevatedButtonThemeData(
    style: ElevatedButton.styleFrom(
      backgroundColor: const Color(0xFF007AFF), // Apple blue
      disabledBackgroundColor: const Color(
        0xFF007AFF,
      ).withAlpha((0.6 * 255).toInt()),
      foregroundColor: Colors.white,
      elevation: 0,
      shadowColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14), // Soft rounded corners
      ),
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
      textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
    ),
  ),
  cardTheme: const CardThemeData(
    color: Colors.white,
    elevation: 0,
    shadowColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.all(
        Radius.circular(16),
      ), // Soft rounded corners
    ),
    margin: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
  ),
);
