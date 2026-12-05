/**
 * Guards `test/fixtures/seed_catalogue.json` against drifting from the seed
 * data. Run with: cd tool/seed && node --test
 *
 * The Dart contract test (`test/seed_catalogue_contract_test.dart`) validates
 * the fixture; this test is what makes that validation mean something, by
 * failing the moment `data/templates.js` changes without regenerating it.
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

import { templates } from './data/templates.js';

const fixtureUrl = new URL('../../test/fixtures/seed_catalogue.json', import.meta.url);
const fixture = JSON.parse(readFileSync(fixtureUrl, 'utf8'));

const expected = templates.map((t) => ({
  slug: t.doc.slug,
  doc: {
    minClips: t.doc.minClips,
    maxClips: t.doc.maxClips,
    manifestPath: t.doc.manifestPath,
  },
  manifest: t.manifest,
}));

test('the fixture is generated from the current seed templates', () => {
  assert.deepEqual(fixture.templates, expected);
});

test('slugs are unique and manifest paths follow templates/<slug>/v<n>/manifest.json', () => {
  const slugs = templates.map((t) => t.doc.slug);
  assert.equal(new Set(slugs).size, slugs.length, 'duplicate slug');
  for (const t of templates) {
    assert.equal(
      t.doc.manifestPath,
      `templates/${t.doc.slug}/v${t.manifest.version}/manifest.json`,
      `${t.doc.slug}: manifestPath does not match slug + version`,
    );
  }
});

test('clip gates in the document agree with the manifest', () => {
  for (const t of templates) {
    assert.equal(t.doc.minClips, t.manifest.clips.min, `${t.doc.slug}: minClips`);
    assert.equal(t.doc.maxClips, t.manifest.clips.max, `${t.doc.slug}: maxClips`);
    assert.ok(t.manifest.clips.min <= t.manifest.clips.max, `${t.doc.slug}: min > max`);
  }
});
