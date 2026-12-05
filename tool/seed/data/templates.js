/**
 * The 5 launch templates.
 *
 * `doc`  → the Firestore document (users never read the manifest document field)
 * `manifest` → the render recipe uploaded to Storage at `doc.manifestPath`.
 *
 * The manifest is deliberately data, not code: publishing template #51 is a CMS
 * write, not an app store release. Every path inside `manifest` is relative to
 * the template's asset folder: templates/<slug>/v<version>/<path>.
 *
 * Asset files (LUTs, SFX, music beds) are NOT part of this repository. Put them
 * in tool/seed/assets/<slug>/ before running the script with --assets so they
 * get uploaded alongside the manifest; the script prints exactly which files
 * are missing otherwise.
 */

export const templates = [
  {
    doc: {
      name: 'KGF Action Look',
      slug: 'kgf_action',
      category: 'action',
      description:
        'Teal shadows, amber highlights and hard contrast — the Kannada blockbuster grade. Built for fast cuts on punches and dust.',
      isPremium: true,
      minClips: 4,
      maxClips: 5,
      manifestPath: 'templates/kgf_action/v1/manifest.json',
      coverImageUrl: null,
      previewVideoUrl: null,
      minAppVersion: '0.1.0',
      downloadCount: 0,
      order: 10,
      tags: ['action', 'teal-orange', 'high-contrast'],
    },
    manifest: {
      version: 1,
      clips: { min: 4, max: 5, maxSecondsPerClip: 2.2 },
      grade: {
        lutPath: 'luts/kgf_action.cube',
        lutMix: 1.0,
        contrast: 1.12,
        saturation: 0.86,
        brightness: -0.02,
        vignette: true,
      },
      transition: { type: 'flash', duration: 0.18 },
      timing: { speed: 0.9, beatPerClip: 2.2 },
      sfx: [
        { file: 'sfx/whoosh_low.m4a', atClip: 1, gain: 0.4 },
        { file: 'sfx/impact_boom.m4a', atClip: 3, gain: 0.35 },
      ],
      title: { styleId: 'bold_condensed', defaultText: 'CHAPTER ONE', position: 'lowerThird' },
      music: { file: 'music/epic_bed.m4a', gain: 0.5, duckUnderDialogue: true },
      export: { width: 1920, height: 1080, fps: 30, bitrateKbps: 12000, audioBitrateKbps: 192 },
    },
  },
  {
    doc: {
      name: 'Interstellar Sci-Fi Look',
      slug: 'interstellar_scifi',
      category: 'scifi',
      description:
        'Cool desaturated steel with a soft highlight roll-off. Slow pacing, long dissolves, a low drone under everything.',
      isPremium: true,
      minClips: 3,
      maxClips: 4,
      manifestPath: 'templates/interstellar_scifi/v1/manifest.json',
      coverImageUrl: null,
      previewVideoUrl: null,
      minAppVersion: '0.1.0',
      downloadCount: 0,
      order: 20,
      tags: ['sci-fi', 'desaturated', 'slow-burn'],
    },
    manifest: {
      version: 1,
      clips: { min: 3, max: 4, maxSecondsPerClip: 4.0 },
      grade: {
        lutPath: 'luts/interstellar_scifi.cube',
        lutMix: 0.9,
        contrast: 1.04,
        saturation: 0.62,
        brightness: 0.01,
        vignette: true,
      },
      transition: { type: 'fade', duration: 0.6 },
      timing: { speed: 0.8, beatPerClip: 3.6 },
      sfx: [{ file: 'sfx/drone_swell.m4a', atClip: 1, gain: 0.3 }],
      title: { styleId: 'thin_serif_upper', defaultText: 'BEYOND', position: 'center' },
      music: { file: 'music/organ_drone.m4a', gain: 0.45, duckUnderDialogue: true },
      export: { width: 1920, height: 1080, fps: 24, bitrateKbps: 10000, audioBitrateKbps: 192 },
    },
  },
  {
    doc: {
      name: 'Romantic Bollywood Look',
      slug: 'romantic_bollywood',
      category: 'romantic',
      description:
        'Warm skin tones, lifted blacks and a gentle bloom — the monsoon-song grade. Best on golden-hour and wedding footage.',
      isPremium: true,
      minClips: 3,
      maxClips: 5,
      manifestPath: 'templates/romantic_bollywood/v1/manifest.json',
      coverImageUrl: null,
      previewVideoUrl: null,
      minAppVersion: '0.1.0',
      downloadCount: 0,
      order: 30,
      tags: ['romantic', 'warm', 'wedding'],
    },
    manifest: {
      version: 1,
      clips: { min: 3, max: 5, maxSecondsPerClip: 3.0 },
      grade: {
        lutPath: 'luts/romantic_bollywood.cube',
        lutMix: 0.85,
        contrast: 0.98,
        saturation: 1.12,
        brightness: 0.03,
        vignette: false,
      },
      transition: { type: 'smoothleft', duration: 0.45 },
      timing: { speed: 1.0, beatPerClip: 2.8 },
      sfx: [],
      title: { styleId: 'script_thin', defaultText: 'forever', position: 'lowerThird' },
      music: { file: 'music/strings_soft.m4a', gain: 0.55, duckUnderDialogue: true },
      export: { width: 1920, height: 1080, fps: 30, bitrateKbps: 12000, audioBitrateKbps: 192 },
    },
  },
  {
    doc: {
      name: 'Tarantino Crime Look',
      slug: 'tarantino_crime',
      category: 'crime',
      description:
        'Grungy green-yellow cast, crushed blacks and a hard cut on every beat. Made for dialogue-heavy reels.',
      isPremium: true,
      minClips: 3,
      maxClips: 5,
      manifestPath: 'templates/tarantino_crime/v1/manifest.json',
      coverImageUrl: null,
      previewVideoUrl: null,
      minAppVersion: '0.1.0',
      downloadCount: 0,
      order: 40,
      tags: ['crime', 'grunge', 'hard-cuts'],
    },
    manifest: {
      version: 1,
      clips: { min: 3, max: 5, maxSecondsPerClip: 2.0 },
      grade: {
        lutPath: 'luts/tarantino_crime.cube',
        lutMix: 1.0,
        contrast: 1.18,
        saturation: 0.78,
        brightness: -0.03,
        vignette: true,
      },
      transition: { type: 'fadeblack', duration: 0.12 },
      timing: { speed: 1.0, beatPerClip: 1.8 },
      sfx: [{ file: 'sfx/vinyl_needle.m4a', atClip: 1, gain: 0.28 }],
      title: { styleId: 'bold_condensed', defaultText: 'CHAPTER TWO', position: 'lowerThird' },
      music: { file: 'music/surf_rock.m4a', gain: 0.6, duckUnderDialogue: true },
      export: { width: 1920, height: 1080, fps: 24, bitrateKbps: 11000, audioBitrateKbps: 192 },
    },
  },
  {
    doc: {
      name: 'Retro Bollywood 90s',
      slug: 'retro_bollywood',
      category: 'retro',
      description:
        'Free template: warm halation, soft grain and a slow zoom — the 90s print look. Good first run on 3 clips.',
      isPremium: false,
      minClips: 3,
      maxClips: 3,
      manifestPath: 'templates/retro_bollywood/v1/manifest.json',
      coverImageUrl: null,
      previewVideoUrl: null,
      minAppVersion: '0.1.0',
      downloadCount: 0,
      order: 50,
      tags: ['retro', 'free', 'grain'],
    },
    manifest: {
      version: 1,
      clips: { min: 3, max: 3, maxSecondsPerClip: 3.5 },
      grade: {
        lutPath: 'luts/retro_bollywood.cube',
        lutMix: 0.8,
        contrast: 1.02,
        saturation: 1.06,
        brightness: 0.02,
        vignette: false,
      },
      transition: { type: 'circlecrop', duration: 0.4 },
      timing: { speed: 0.95, beatPerClip: 3.2 },
      sfx: [],
      title: { styleId: 'retro_fill', defaultText: 'EK BAAR', position: 'top' },
      music: { file: 'music/retro_bed.m4a', gain: 0.5, duckUnderDialogue: true },
      export: { width: 1920, height: 1080, fps: 30, bitrateKbps: 12000, audioBitrateKbps: 192 },
    },
  },
];
