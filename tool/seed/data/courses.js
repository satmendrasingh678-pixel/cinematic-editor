/**
 * The 3 launch courses and their lessons.
 *
 * Lesson videos are NOT bundled and not fabricated here: `hlsPath` stays null
 * until the real HLS playlist is uploaded to Storage, and the app shows the
 * lesson as "coming soon" instead of failing. Once a lesson is encoded, set
 * its path by editing the lesson document (console or the app's admin tooling)
 * — nothing else has to change.
 */

export const courses = [
  {
    doc: {
      title: 'Cinematic Foundations',
      description:
        'The grammar behind every Hollywood frame: lens choice, blocking, motivated light and why a cut feels right. Start here before touching a template.',
      level: 'beginner',
      isPremium: false,
      order: 10,
      tags: ['fundamentals', 'hollywood', 'free'],
      coverImageUrl: null,
      language: 'en',
      instructorName: 'A. Rao',
    },
    lessons: [
      {
        id: 'l01',
        title: 'Why films look like films',
        durationSeconds: 428,
        isFree: true,
        summary: 'Frame rate, shutter angle and motion blur — the 180-degree rule explained with clips.',
        hlsPath: null,
      },
      {
        id: 'l02',
        title: 'Contrast and the exposure triangle',
        durationSeconds: 512,
        isFree: true,
        summary: 'Reading a histogram, protecting highlights on skin, and what "crushed blacks" actually costs you.',
        hlsPath: null,
      },
      {
        id: 'l03',
        title: 'Blocking for the cut',
        durationSeconds: 604,
        isFree: false,
        summary: 'Coverage that edits itself: eye-lines, match cuts and 30/60-degree changes.',
        hlsPath: null,
      },
      {
        id: 'l04',
        title: 'Motivated light on a budget',
        durationSeconds: 655,
        isFree: false,
        summary: 'Practical sources, negative fill and one-hard-light setups that read as expensive.',
        hlsPath: null,
      },
      {
        id: 'l05',
        title: 'Your first 20-second scene',
        durationSeconds: 720,
        isFree: false,
        summary: 'A guided cut: 5 shots, one LUT, one transition, exported at 1080p.',
        hlsPath: null,
      },
    ],
  },
  {
    doc: {
      title: 'Bollywood Colour & Drama',
      description:
        'How Hindi cinema grades emotion: warm skin under cool shadows, the monsoon palette, and the song-sequence look that survives compression on Instagram.',
      level: 'intermediate',
      isPremium: true,
      order: 20,
      tags: ['bollywood', 'colour', 'hindi'],
      coverImageUrl: null,
      language: 'hi',
      instructorName: 'S. Kulkarni',
    },
    lessons: [
      {
        id: 'l01',
        title: 'The warm-cool split',
        durationSeconds: 540,
        isFree: true,
        summary: 'Split-toning skin against shadow without turning faces orange.',
        hlsPath: null,
      },
      {
        id: 'l02',
        title: 'Monsoon palette on any footage',
        durationSeconds: 618,
        isFree: false,
        summary: 'Desaturating greens, lifting blue in the blacks, and adding wet highlights.',
        hlsPath: null,
      },
      {
        id: 'l03',
        title: 'Song sequence rhythm',
        durationSeconds: 702,
        isFree: false,
        summary: 'Beat-matching cuts to a 4/4 track and using speed ramps on the downbeat.',
        hlsPath: null,
      },
      {
        id: 'l04',
        title: 'Skin tones under LED and neon',
        durationSeconds: 588,
        isFree: false,
        summary: 'Fixing magenta cast from mixed lighting with a three-node correction.',
        hlsPath: null,
      },
      {
        id: 'l05',
        title: 'Grading a wedding film',
        durationSeconds: 810,
        isFree: false,
        summary: 'Full pass on 40 clips: consistency, shot matching and a final print emulation.',
        hlsPath: null,
      },
    ],
  },
  {
    doc: {
      title: 'The Action Cut',
      description:
        'KGF to John Wick: impact framing, sound design that sells a punch, and the 6-frame rule that keeps fast cuts readable on a phone screen.',
      level: 'advanced',
      isPremium: true,
      order: 30,
      tags: ['action', 'sound-design', 'kgf'],
      coverImageUrl: null,
      language: 'hi',
      instructorName: 'V. Menon',
    },
    lessons: [
      {
        id: 'l01',
        title: 'Impact framing',
        durationSeconds: 495,
        isFree: false,
        summary: 'Where to place the hit in frame so a 0.2s cut still lands.',
        hlsPath: null,
      },
      {
        id: 'l02',
        title: 'Sound before picture',
        durationSeconds: 566,
        isFree: false,
        summary: 'Layering whoosh, body impact and room tone — the three-track punch.',
        hlsPath: null,
      },
      {
        id: 'l03',
        title: 'Speed ramps that do not stutter',
        durationSeconds: 640,
        isFree: false,
        summary: 'Optical-flow pitfalls and when to shoot 60fps for a 24fps timeline.',
        hlsPath: null,
      },
      {
        id: 'l04',
        title: 'The 90-second action reel',
        durationSeconds: 900,
        isFree: false,
        summary: 'Build the whole reel in the app: 5 clips, KGF Action Look, 1080p60 export.',
        hlsPath: null,
      },
    ],
  },
];
