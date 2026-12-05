# Cinematic Editor (Flutter + Firebase + FFmpeg)

A cinematic editing app in three modules: **Learn** (streamed courses),
**Templates** (preset looks with transitions and SFX), and **Editor**
(multi-layer timeline with trim / split / speed / rotate, then a
hardware-accelerated export).

Everything is built without a development machine: GitHub Actions produces the
APK, you install it on the phone.

## What is in here

```
lib/
  core/            theme, router, Firebase bootstrap, FFmpeg command builder,
                   render service, platform bridges
  domain/          entities (Course, Template, TimelineClip, EditorProject,
                   ExportSettings) + repository interfaces
  data/            Firestore DTOs and repository implementations
  presentation/    screens, providers (Riverpod), painters, widgets
test/              unit, contract and screen tests
tool/seed/         Node script that uploads courses/templates to Firestore
.github/workflows/ ci.yml (analyze + tests) and build-apk.yml (release APK)
android/ ios/      native shells (minSdk 24, compileSdk 36)
assets/            fonts and LUT slots (drop your .cube files in assets/luts/)
firestore.rules storage.rules firebase.json
```

## 1. Put the code on GitHub (from the phone)

1. Install the **GitHub** app (or open github.com in Chrome and request the
   desktop site).
2. Create a repository, for example `cinematic-editor`, **private** is fine.
3. Upload the extracted source folder: on github.com → the repo → **Add file →
   Upload files** → select the files from your file manager (Chrome on Android
   can pick a folder). Commit to `main`.
4. Open the **Actions** tab once and allow workflows if GitHub asks.

No other setup is needed to get an APK — the app builds and starts without
Firebase, showing its "backend not linked" state.

## 2. Build the APK on GitHub Actions

The workflow `.github/workflows/build-apk.yml` runs on every push to `main`
and can be started by hand:

1. Repo → **Actions** → **Build APK** → **Run workflow** → **Run**.
2. Wait 8–15 minutes (first run compiles Gradle and downloads FFmpeg).
3. Open the finished run → **Artifacts** → download **cinematic-editor-apk**.
   On the phone this saves a `.zip`; unzip it with any file manager.
4. Install `app-arm64-v8a-release.apk` (every phone from about 2016 on).
   `app-armeabi-v7a-release.apk` is for older/cheap devices, `app-x86_64` is
   for emulators only.
5. Android will warn about installing from an unknown source — allow it for
   the browser/file manager once.

The APK is signed with the debug key, which is fine for installing on your own
phones. Play Store uploads need a real keystore (`key.properties` +
`signingConfigs` in `android/app/build.gradle.kts`).

## 3. Build with Codemagic instead (optional)

New app → connect the same GitHub repo → **Flutter App** workflow →
`flutter build apk --release --split-per-abi` → start the build. Artifacts are
listed on the finished build page. It builds on Linux machines, so no Mac is
needed, and the free plan comes with a monthly build-minutes allowance.

## 4. Link Firebase (needed for courses, templates, sign-in)

The app runs offline-but-empty until this is done.

1. [console.firebase.google.com](https://console.firebase.google.com) → add
   project → add an **Android** app with package name
   `com.cineforge.cinematic_editor`.
2. Download `google-services.json`.
3. Commit it to `android/app/google-services.json`. The Gradle plugin switches
   itself on as soon as the file is there — no other build change.
4. In the console: **Authentication** → enable Email/Password;
   **Firestore** → create database; **Storage** → create bucket.
5. Upload the seed data (needs Node and a service-account key from
   **Project settings → Service accounts**):
   `cd tool/seed && npm install && GOOGLE_APPLICATION_CREDENTIALS=./service-account.json npm run seed -- --project <your-project-id>`
   Preview it first with `npm run seed:dry`.
6. Publish the rules: `firebase deploy --only firestore:rules,storage:rules`.

## 5. Local checks

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

## Known gaps

- `assets/luts/` ships empty: add real `.cube` LUT files and reference them in
  the template manifest. Until then the grade applies only its built-in
  adjustments and no 3D LUT.
- Video work happens on device only — nothing is uploaded for rendering.
- Course videos are played from their Firebase Storage URL; the app never
  bundles media.
