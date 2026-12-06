/// One bundled cinematic LUT, and the strength the user gave it.
///
/// The look is resolved at render time the same way a template LUT is: the
/// preset names a `.cube` shipped in the APK ([assetPath]), and the command
/// builder turns it into a `lut3d` stage. [intensity] is the blend between the
/// picture as it enters the stage and the fully graded frame, so 0 is the
/// untouched film and 1 is the look at its full strength.
class Look {
  const Look({required this.preset, this.intensity = 1.0});

  /// Below this the grade is invisible on a phone, so the render skips it and
  /// the export command stays exactly what it was before a look was picked.
  static const double minActive = 0.02;

  final LookPreset preset;

  /// 0 = no grade, 1 = the LUT at full strength.
  final double intensity;

  /// Whether this look changes the picture, and so whether the render has to
  /// pay for a `lut3d` stage.
  bool get isActive => intensity > minActive;

  Look withIntensity(double value) =>
      Look(preset: preset, intensity: value.clamp(0.0, 1.0).toDouble());

  @override
  bool operator ==(Object other) =>
      other is Look && other.preset.id == preset.id && other.intensity == intensity;

  @override
  int get hashCode => Object.hash(preset.id, intensity);
}

/// A look shipped in the APK.
class LookPreset {
  const LookPreset({
    required this.id,
    required this.name,
    required this.mood,
    required this.shadowTint,
    required this.highlightTint,
  });

  /// Also the file name: `look_ember` → `assets/luts/look_ember.cube`.
  final String id;

  final String name;

  /// One line on what the look does, shown under the name in the sheet.
  final String mood;

  /// The two tones the swatch on the look card is drawn from. Not the frame:
  /// the sheet uses it so the card reads as "cold" or "warm" before the real
  /// graded preview is rendered.
  final int shadowTint;
  final int highlightTint;

  /// Path inside the template's asset folder, the key the export request uses.
  String get relativePath => 'luts/$id.cube';

  /// Path in the app bundle.
  String get assetPath => 'assets/luts/$id.cube';
}

/// The looks shipped in the APK, in the order the sheet shows them.
///
/// The first two are built in the mood of the films the brief names — rust and
/// gold for the KGF look, cold and held for the Interstellar one — from our own
/// tone rules in `tool/generate_luts.py`, not from a purchased LUT.
const List<LookPreset> bundledLooks = <LookPreset>[
  LookPreset(
    id: 'look_ember',
    name: 'Ember',
    mood: 'Rust shadows, hard gold highlights',
    shadowTint: 0xFF1A1008,
    highlightTint: 0xFFE2A24B,
  ),
  LookPreset(
    id: 'look_frost',
    name: 'Frost',
    mood: 'Cold cyan shade, held highlights',
    shadowTint: 0xFF0B1A26,
    highlightTint: 0xFFCFE6F2,
  ),
  LookPreset(
    id: 'look_teal_orange',
    name: 'Teal & Orange',
    mood: 'Blockbuster skin against cold shade',
    shadowTint: 0xFF0E3B3E,
    highlightTint: 0xFFE08A3C,
  ),
  LookPreset(
    id: 'look_monsoon',
    name: 'Monsoon',
    mood: 'Wet green, soft contrast',
    shadowTint: 0xFF10241A,
    highlightTint: 0xFFA9C4A0,
  ),
  LookPreset(
    id: 'look_golden',
    name: 'Golden Hour',
    mood: 'Low sun, warm skin',
    shadowTint: 0xFF2A1608,
    highlightTint: 0xFFF3C169,
  ),
  LookPreset(
    id: 'look_noir',
    name: 'Noir',
    mood: 'Drained colour, deep blacks',
    shadowTint: 0xFF0A0A0C,
    highlightTint: 0xFFB9B9BE,
  ),
];

LookPreset? lookPresetById(String id) {
  for (final LookPreset preset in bundledLooks) {
    if (preset.id == id) return preset;
  }
  return null;
}
