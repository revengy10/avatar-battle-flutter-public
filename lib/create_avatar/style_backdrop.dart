import 'package:flutter/material.dart';

/// Backdrop shown behind the (now transparent) sprite on the creation screen.
///
/// The battle scene deliberately does NOT use these — there the sprite sits on
/// the arena, so anything painted behind it would be a second background.
/// Gradients stand in until real arena art exists; swapping them for assets
/// later means changing this map and nothing else.
const Map<String, List<Color>> styleBackdrops = {
  'knight': [Color(0xFF2C3E50), Color(0xFF5D7A94)],
  'samurai': [Color(0xFF4A1C1C), Color(0xFF9C4A3C)],
  'viking': [Color(0xFF1F3A4D), Color(0xFF6E8CA0)],
  'spartan': [Color(0xFF5C2018), Color(0xFFB5764A)],
  'barbarian': [Color(0xFF3B2A18), Color(0xFF8A6A3F)],
  'ninja': [Color(0xFF14121F), Color(0xFF463C63)],
  'gladiator': [Color(0xFF4A3520), Color(0xFFA8834E)],
  'ranger': [Color(0xFF1B3323), Color(0xFF5A8B5E)],
  'battlemage': [Color(0xFF23163F), Color(0xFF6E4BA8)],
  'cyber': [Color(0xFF0C1E2E), Color(0xFF1E7A94)],
  'pirate': [Color(0xFF12212E), Color(0xFF44708A)],
  'crusader': [Color(0xFF3A2222), Color(0xFF8E6A5A)],
};

/// Gradient for [style], falling back to a neutral one so a newly added style
/// never renders on a blank screen.
LinearGradient backdropFor(String style) => LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: styleBackdrops[style] ?? const [Color(0xFF232733), Color(0xFF4A5162)],
);
