/// One transition preset, and the per-gap override the user picked.
///
/// The editor used to take a single transition from the template manifest for
/// the whole film. A [ClipTransition] overrides the join that follows one clip,
/// so a film can fade into its middle and hit a flash at the end. Both are
/// resolved through [EditorProject.transitionAtJoin], which clamps whatever the
/// user asked for against the clips on either side.
library;

/// The shortest transition the sheet offers, and the one the model falls back
/// to when a slot would otherwise be a hard cut. A zero-length `xfade` is not a
/// valid FFmpeg command.
const double minTransitionSeconds = 0.1;

/// The longest transition the sheet offers.
const double maxTransitionSeconds = 1.0;

/// A join's own transition: which clip it follows, the FFmpeg `xfade` type and
/// how long the two shots overlap.
class ClipTransition {
  const ClipTransition({
    required this.leftClipId,
    required this.type,
    required this.seconds,
  });

  /// Id of the clip on the left of the join. Keyed by clip rather than by index
  /// so deleting, splitting or reordering clips cannot silently move a
  /// transition onto a different cut.
  final String leftClipId;

  /// Canonical FFmpeg `xfade` name: fade, fadeblack, slideleft, zoomin,
  /// circleopen, fadewhite.
  final String type;

  final double seconds;

  ClipTransition copyWith({String? type, double? seconds}) => ClipTransition(
        leftClipId: leftClipId,
        type: type ?? this.type,
        seconds: seconds ?? this.seconds,
      );

  @override
  bool operator ==(Object other) =>
      other is ClipTransition &&
      other.leftClipId == leftClipId &&
      other.type == type &&
      other.seconds == seconds;

  @override
  int get hashCode => Object.hash(leftClipId, type, seconds);
}

/// A card in the transition sheet.
class TransitionPreset {
  const TransitionPreset({
    required this.type,
    required this.name,
    required this.blurb,
    required this.icon,
  });

  /// The FFmpeg `xfade` filter's own transition name. Storing it directly means
  /// the builder never translates, and an unknown name from an old manifest
  /// degrades to a fade instead of failing the render.
  final String type;

  final String name;

  /// One line under the name in the sheet.
  final String blurb;

  /// Name of the Material icon the card draws; kept as a string so this file
  /// stays free of Flutter imports like the rest of the domain.
  final String icon;
}

const List<TransitionPreset> transitionPresets = <TransitionPreset>[
  TransitionPreset(
    type: 'fade',
    name: 'Fade',
    blurb: 'The two shots dissolve through each other',
    icon: 'blur_on',
  ),
  TransitionPreset(
    type: 'fadeblack',
    name: 'Dip to Black',
    blurb: 'Down to black and back up — a held breath',
    icon: 'brightness_3',
  ),
  TransitionPreset(
    type: 'slideleft',
    name: 'Slide',
    blurb: 'The next shot pushes the last one out of frame',
    icon: 'swap_horiz',
  ),
  TransitionPreset(
    type: 'zoomin',
    name: 'Zoom',
    blurb: 'The incoming shot rushes forward',
    icon: 'zoom_in',
  ),
  TransitionPreset(
    type: 'circleopen',
    name: 'Circle',
    blurb: 'An iris opens onto the next shot',
    icon: 'camera',
  ),
  TransitionPreset(
    type: 'fadewhite',
    name: 'Flash',
    blurb: 'A white hit between shots',
    icon: 'flare',
  ),
];

/// Old manifests and old documents call a white flash `flash`, which is not an
/// `xfade` name — FFmpeg rejects it with "const_values array too small". Fold
/// the aliases onto the real filters so a template written before this feature
/// renders instead of failing.
const Map<String, String> _legacyAliases = <String, String>{
  'flash': 'fadewhite',
  'dip': 'fadeblack',
  'dissolve': 'fade',
  'wipeleft': 'slideleft',
};

/// The `xfade` name to actually pass to FFmpeg, or `fade` when the name is not
/// one this app knows.
String canonicalTransitionType(String type) {
  final String name = _legacyAliases[type] ?? type;
  for (final TransitionPreset preset in transitionPresets) {
    if (preset.type == name) return name;
  }
  return 'fade';
}

/// The preset for a type, for the sheet and for the timeline marker's label.
TransitionPreset? transitionPresetFor(String type) {
  final String name = canonicalTransitionType(type);
  for (final TransitionPreset preset in transitionPresets) {
    if (preset.type == name) return preset;
  }
  return null;
}
