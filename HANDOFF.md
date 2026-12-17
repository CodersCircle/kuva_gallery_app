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
| Video | media_kit + ffmpeg_kit |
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

## Current state (1.0.22+23)

- **Viewer:** delete, remove background, edit, share buttons. Edit opens `pro_image_editor` directly; a popup then offers "Save copy" to `Pictures/Kuva Gallery[/sub-folder]` (sub-folder set in Settings). The sticker picker is grouped by folder.
- **Delete:** single (viewer), bulk (album selection) and whole album, always to the system Bin (`ui/widgets/delete_to_bin.dart`); Bin screen under Settings restores or deletes forever.
- **Open with / share to Kuva:** `ui/viewer/external_view_screen.dart` + `MainActivity.kt`. Flutter deep linking is disabled in the manifest so shared URIs don't hit go_router.
- **Drive backup:** `core/services/drive_backup_service.dart`. Uploads chosen albums to `Kuva Gallery/<album>/`, reuses folders, skips files with the same name and size, shows progress, optional auto sync.
- **Theme / UI:** follows the system by default, sun/moon toggle in Settings, text wordmark (`ui/widgets/app_wordmark.dart`), Commissioner font, Huge Icons, one button height.

## Google Drive setup

Google Cloud project `KuvaGallery`: Drive API enabled, plus an **Android** OAuth client for package `com.kuva_gallery_app.kuva_gallery_app` and the SHA-1 of the signing key. No JSON file goes into the app. A new signing key (or another PC's debug key) needs its SHA-1 added there, otherwise sign-in fails with `ApiException: 10`.

## Release workflow

- Bump `version:` in `pubspec.yaml` on every update.
- **Never change the signing key.** Release is signed with the debug key of the original PC; a different key cannot update the installed app.
- Install with `adb install -r <apk>` only, so app data is kept (`flutter install` wipes it).
- Build smallest APK for git (`~59.6 MB`):
  `flutter build apk --release --split-per-abi --target-platform android-arm64 --obfuscate --split-debug-info=build/app/outputs/symbols`
- **APK naming in `apk/` folder:** always save as `apk/KuvaGallery-v-<version>.apk` (e.g. `apk/KuvaGallery-v-1.0.2.apk`) and remove the previous APK so only the latest versioned APK stays in git.

## Gotchas

- **Do not re-enable R8 shrinking** in release without keep rules. It breaks `shared_preferences` and the app hangs on the splash screen.
- Some files use CRLF (a few have doubled CR); keep line endings when editing by script.
- Settings "Data saver" and "Backup vault items" are not used by Drive backup; they only affect the older S3 / Cloudinary queue.

## Not verified / open

- Not hand-tested on the phone: delete buttons, sticker folder picker, saving an edit, dark-theme wordmark, the progress bar while running, auto sync.
- No notification on/off setting (the app sends no notifications).
- iOS has never been built.

## Debugging tips

```powershell
adb logcat -c
adb shell monkey -p com.kuva_gallery_app.kuva_gallery_app -c android.intent.category.LAUNCHER 1
adb logcat -d -v brief | Select-String "flutter|AndroidRuntime|FATAL"
```
