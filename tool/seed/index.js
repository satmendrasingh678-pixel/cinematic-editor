#!/usr/bin/env node
/**
 * Seeds the Cinematic Editor backend.
 *
 *   npm install
 *   GOOGLE_APPLICATION_CREDENTIALS=./service-account.json npm run seed
 *
 * What it writes
 *   Firestore  templates/{slug}                 (5 docs)
 *              courses/{slug}                   (3 docs)
 *              courses/{slug}/lessons/{lessonId} (14 docs)
 *   Storage    templates/{slug}/v{n}/manifest.json
 *              templates/{slug}/v{n}/<assets>   (only if --assets is given)
 *
 * Options
 *   --dry-run          Validate + write the payload to ./out, touch nothing.
 *   --project <id>     Firebase project id (default: from the credentials file).
 *   --bucket <name>    Storage bucket (default: <project>.firebasestorage.app).
 *   --assets <dir>     Folder with <slug>/luts/*.cube, <slug>/sfx/*, etc.
 *
 * Credentials are never read from this repository: pass them with
 * GOOGLE_APPLICATION_CREDENTIALS (a service account JSON) or run
 * `gcloud auth application-default login` first.
 */

import { promises as fs } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { templates } from './data/templates.js';
import { courses } from './data/courses.js';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const OUT_DIR = path.join(HERE, 'out');

/** xfade transition names FFmpeg accepts — a manifest with anything else would
 *  make the render fail at export time, so we reject it at seed time. */
const XFADE_TYPES = new Set([
  'fade', 'fadeblack', 'fadewhite', 'flash', 'dissolve',
  'wipeleft', 'wiperight', 'wipeup', 'wipedown',
  'slideleft', 'slideright', 'slideup', 'slidedown',
  'circlecrop', 'circleopen', 'circleclose', 'radial',
  'smoothleft', 'smoothright', 'pixelize', 'distance',
  'hlslice', 'hslide', 'squeezeh', 'zoomin', 'zoomslow',
]);

function parseArgs(argv) {
  const args = { dryRun: false, project: undefined, bucket: undefined, assets: undefined };
  for (let i = 0; i < argv.length; i += 1) {
    const a = argv[i];
    if (a === '--dry-run') args.dryRun = true;
    else if (a === '--project') args.project = argv[++i];
    else if (a === '--bucket') args.bucket = argv[++i];
    else if (a === '--assets') args.assets = argv[++i];
    else if (a === '--help' || a === '-h') {
      console.log('Usage: node index.js [--dry-run] [--project <id>] [--bucket <name>] [--assets <dir>]');
      process.exit(0);
    } else throw new Error(`Unknown argument: ${a}`);
  }
  return args;
}

function fail(message) {
  throw new Error(message);
}

/** Validates one manifest and returns the list of asset files it references. */
function validateManifest(slug, manifest) {
  const where = `templates/${slug}`;
  if (!manifest || typeof manifest !== 'object') fail(`${where}: manifest missing`);

  const { clips, grade, transition, timing, export: exp } = manifest;
  if (!clips || typeof clips.min !== 'number' || typeof clips.max !== 'number') {
    fail(`${where}: clips.min / clips.max must be numbers`);
  }
  if (clips.min < 1 || clips.max < clips.min) fail(`${where}: invalid clip range ${clips.min}-${clips.max}`);
  if (!grade || typeof grade.contrast !== 'number') fail(`${where}: grade.contrast missing`);
  if (!transition || !XFADE_TYPES.has(transition.type)) {
    fail(`${where}: transition "${transition?.type}" is not an ffmpeg xfade type`);
  }
  if (!timing || typeof timing.speed !== 'number' || timing.speed <= 0) {
    fail(`${where}: timing.speed must be > 0`);
  }
  if (!exp || exp.width < 16 || exp.height < 16 || exp.fps < 1) fail(`${where}: invalid export preset`);

  const assets = [];
  if (grade.lutPath) assets.push(grade.lutPath);
  for (const cue of manifest.sfx ?? []) if (cue.file) assets.push(cue.file);
  if (manifest.music?.file) assets.push(manifest.music.file);
  return assets;
}

function buildPayload(assetsDir) {
  const templatePayloads = templates.map(({ doc, manifest }) => {
    if (!doc.slug) fail('template is missing a slug');
    if (doc.minClips > doc.maxClips) fail(`${doc.slug}: minClips > maxClips`);
    if (manifest.clips.min !== doc.minClips || manifest.clips.max !== doc.maxClips) {
      fail(`${doc.slug}: manifest clip range and document clip range disagree`);
    }
    if (!doc.manifestPath.endsWith(`${doc.slug}/v${manifest.version}/manifest.json`)) {
      fail(`${doc.slug}: manifestPath does not match templates/${doc.slug}/v${manifest.version}/manifest.json`);
    }
    return {
      id: doc.slug,
      doc: { ...doc, updatedAt: new Date().toISOString() },
      manifest,
      assets: validateManifest(doc.slug, manifest),
      assetsDir: assetsDir ? path.join(assetsDir, doc.slug) : null,
    };
  });

  if (new Set(templatePayloads.map((t) => t.id)).size !== templatePayloads.length) {
    fail('duplicate template slug in data/templates.js');
  }

  const coursePayloads = courses.map(({ doc, lessons }) => {
    const id = doc.title
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '-')
      .replace(/(^-|-$)/g, '');
    const totalDurationSeconds = lessons.reduce((sum, l) => sum + (l.durationSeconds ?? 0), 0);
    return {
      id,
      doc: {
        ...doc,
        lessonCount: lessons.length,
        totalDurationSeconds,
        updatedAt: new Date().toISOString(),
      },
      lessons: lessons.map((l, index) => ({
        ...l,
        courseId: id,
        order: index + 1,
      })),
    };
  });

  if (new Set(coursePayloads.map((c) => c.id)).size !== coursePayloads.length) {
    fail('two courses resolve to the same document id');
  }

  return { templates: templatePayloads, courses: coursePayloads };
}

async function reportMissingAssets(payload) {
  const missing = [];
  for (const t of payload.templates) {
    for (const rel of t.assets) {
      if (!t.assetsDir) {
        missing.push(`${t.id}: ${rel} (no --assets folder given)`);
        continue;
      }
      try {
        await fs.access(path.join(t.assetsDir, rel));
      } catch {
        missing.push(`${t.id}: ${rel}`);
      }
    }
  }
  return missing;
}

async function writeDryRun(payload) {
  await fs.mkdir(OUT_DIR, { recursive: true });
  for (const t of payload.templates) {
    const dir = path.join(OUT_DIR, 'templates', t.id);
    await fs.mkdir(dir, { recursive: true });
    await fs.writeFile(path.join(dir, 'manifest.json'), `${JSON.stringify(t.manifest, null, 2)}\n`);
    await fs.writeFile(
      path.join(dir, 'firestore-doc.json'),
      `${JSON.stringify(t.doc, null, 2)}\n`,
    );
  }
  for (const c of payload.courses) {
    const dir = path.join(OUT_DIR, 'courses', c.id);
    await fs.mkdir(dir, { recursive: true });
    await fs.writeFile(path.join(dir, 'firestore-doc.json'), `${JSON.stringify(c.doc, null, 2)}\n`);
    for (const lesson of c.lessons) {
      await fs.writeFile(
        path.join(dir, `${lesson.id}.json`),
        `${JSON.stringify(lesson, null, 2)}\n`,
      );
    }
  }
  return OUT_DIR;
}

async function runSeed(payload, args) {
  const { initializeApp, applicationDefault } = await import('firebase-admin/app');
  const { getFirestore } = await import('firebase-admin/firestore');
  const { getStorage } = await import('firebase-admin/storage');

  const projectId = args.project ?? process.env.GCLOUD_PROJECT ?? process.env.GOOGLE_CLOUD_PROJECT;
  if (!projectId && !process.env.GOOGLE_APPLICATION_CREDENTIALS) {
    fail(
      'No project configured. Pass --project <id> or set GOOGLE_APPLICATION_CREDENTIALS ' +
        'to a service account JSON (Firebase console → Project settings → Service accounts).',
    );
  }
  const bucketName = args.bucket ?? (projectId ? `${projectId}.firebasestorage.app` : undefined);

  const app = initializeApp({
    credential: applicationDefault(),
    projectId,
    storageBucket: bucketName,
  });
  const db = getFirestore(app);
  const bucket = getStorage(app).bucket();

  for (const t of payload.templates) {
    await db.doc(`templates/${t.id}`).set(t.doc);

    await bucket.file(t.doc.manifestPath).save(
      `${JSON.stringify(t.manifest, null, 2)}\n`,
      { contentType: 'application/json', metadata: { cacheControl: 'public, max-age=300' } },
    );

    if (t.assetsDir) {
      for (const rel of t.assets) {
        const local = path.join(t.assetsDir, rel);
        try {
          await fs.access(local);
        } catch {
          console.warn(`  ! skipped missing asset ${t.id}/${rel}`);
          continue;
        }
        const remote = path.posix.join(
          path.posix.dirname(t.doc.manifestPath),
          rel,
        );
        await bucket.upload(local, {
          destination: remote,
          metadata: { cacheControl: 'public, max-age=86400' },
        });
        console.log(`  ↑ ${remote}`);
      }
    }
    console.log(`✓ template ${t.id}`);
  }

  for (const c of payload.courses) {
    await db.doc(`courses/${c.id}`).set(c.doc);
    for (const lesson of c.lessons) {
      await db.doc(`courses/${c.id}/lessons/${lesson.id}`).set(lesson);
    }
    console.log(`✓ course ${c.id} (${c.lessons.length} lessons)`);
  }

  return {
    templates: payload.templates.length,
    courses: payload.courses.length,
    lessons: payload.courses.reduce((n, c) => n + c.lessons.length, 0),
  };
}

async function main() {
  const args = parseArgs(process.argv.slice(2));
  const payload = buildPayload(args.assets);

  const missing = await reportMissingAssets(payload);

  if (args.dryRun) {
    const dir = await writeDryRun(payload);
    console.log('Dry run — nothing was uploaded.');
    console.log(`  templates: ${payload.templates.length}`);
    console.log(`  courses:   ${payload.courses.length}`);
    console.log(`  lessons:   ${payload.courses.reduce((n, c) => n + c.lessons.length, 0)}`);
    console.log(`  payload:   ${path.relative(process.cwd(), dir)}/`);
    if (missing.length) {
      console.log(`\nAsset files still to add (${missing.length}):`);
      for (const m of missing) console.log(`  - ${m}`);
    }
    return;
  }

  const result = await runSeed(payload, args);
  console.log(
    `\nDone. ${result.templates} templates, ${result.courses} courses, ${result.lessons} lessons.`,
  );
  if (missing.length) {
    console.log(`Note: ${missing.length} referenced asset file(s) were not uploaded.`);
  }
}

main().catch((error) => {
  console.error(`\nSeed failed: ${error.message}`);
  process.exitCode = 1;
});
