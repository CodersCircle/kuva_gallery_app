# Kuva Gallery — Handoff Guide

Flutter gallery + media vault app (Android-first). Branch: `dev`.

## Run it

```powershell
flutter pub get
flutter devices                      # find the phone (USB or wireless adb)
flutter run --release -d <device-id> # use release: debug is much slower for the photo grid
```

- Tested on: motorola edge 20 fusion, Android 13 (wireless debugging).
- Build toolchain (already in repo): Gradle 9.9.4, AGP 9.5.3, Kotlin 2.3.20.
- Needs media permission on first launch, otherwise "No albums found".

## Running on a Mac

The commands above are PowerShell; on a Mac use the same `flutter` commands in Terminal.

```bash
flutter pub get
flutter devices
flutter run --release -d <device-id>
```

- **Android phone from a Mac:** works the same (USB or wireless adb). Needs Android Studio / Android SDK and a JDK. Gradle 9.9.4 / AGP 9.5.3 are pinned in `android/`.
- **iPhone / iOS simulator:** needs Xcode and CocoaPods (`sudo gem install cocoapods` or `brew install cocoapods`). There is no `Podfile` in the repo yet, so `flutter pub get` / the first `flutter run` generates it. The project's deployment target is iOS 13.0; some plugins (`media_kit_libs_ios_video`, `ffmpeg_kit_flutter_new_min_gpl`) may need a higher target in the Podfile.
- **iOS has never been built or tested for this project.** All testing so far was on Android. Expect to fix signing (set your Team in Xcode: `ios/Runner.xcworkspace`), permission strings in `Info.plist` (photo library, Face ID) and possibly pod errors on the first run.
- The Android-only fix (R8 off in release) does not affect iOS.

## Stack

| Area | Package |
|---|---|
| State / routing | flutter_riverpod, go_router |
| Media access | photo_manager (+ image_provider) |
| Local DB | isar (album cover cache, locks, vault, upload queue) |
| Video | media_kit + ffmpeg_kit (proxy transcode for heavy 4K HEVC) |
| Security | flutter_secure_storage, local_auth, encrypt (PIN, vault) |
| Backup | Google Drive / S3 / Cloudinary uploaders, workmanager (every 15 min) |

## Code map (`lib/`)

- `main.dart` — init order: MediaKit → Isar → PIN migration → Workmanager → app.
- `core/services/thumbnail_cache_service.dart` — grid thumbnail pipeline (memory + disk cache, priority queue, retries).
- `core/services/thumbnail_prefetch_service.dart` — background warm-up (starts 4 s after albums load).
- `core/services/album_cover_service.dart` — home album covers (Isar cached, 4 retries).
- `ui/home/home_screen.dart` — album cards. `ui/album_view/album_screen.dart` — photo grid.
- `ui/viewer/media_viewer_screen.dart` — full-screen viewer.
- `core/theme/app_theme.dart` — `cardRadius` (10) and `tileRadius` (8); shapes are squircles (`RoundedSuperellipseBorder` / `ClipRSuperellipse`).

## What changed in the last session

- Cards: smaller radius, squircle shape (home cards, grid tiles, selection border).
- Thumbnail loading: newest tile loads first, scrolled-away tiles are skipped, disk cache no longer scans the folder on every write, JPEG quality 80, static placeholder instead of 30+ shimmer animations, auto-retry (2x) on failure, timeout 12 s.
- Viewer: opens a 1600px version instead of the full original (fast), shows the grid thumbnail meanwhile, pre-caches neighbours. Zoom is slightly less sharp than the original.
- Album covers: retry up to 4 times instead of caching a failure.
- Default theme is now Light (Settings still has System / Light / Dark).
- `android/app/build.gradle.kts`: release has `isMinifyEnabled = false`.

## Gotchas

- **Do not re-enable R8 shrinking** in release without keep rules. It breaks `shared_preferences` (`NoSuchMethodError ... SharedPreferencesApiRegistrar.getAll`) and the app hangs on the splash screen.
- `flutter install` uninstalls the old build first, so app data (PIN, vault, saved settings) is wiped each time.
- Cloud-only photos (not downloaded to the phone) show a cloud-off icon; this is expected.
- Release builds are signed with the debug key (see the TODO in `android/app/build.gradle.kts`). Add a real keystore before publishing.

## Not verified / ideas

- The latest fixes were only checked with `flutter analyze` and a quick look on the device. Check a large album (e.g. WhatsApp Images, 930 items) for any remaining blank tiles after fast scrolling.
- If zoom sharpness matters, load the original on zoom or on double-tap in the viewer.
- Many `info` lints from `flutter analyze` (deprecated `material.dart` import, underscores) are not addressed.

## Debugging tips

```powershell
adb logcat -c
adb shell monkey -p com.kuva_gallery_app.kuva_gallery_app -c android.intent.category.LAUNCHER 1
adb logcat -d -v brief | Select-String "flutter|AndroidRuntime|FATAL"
```
