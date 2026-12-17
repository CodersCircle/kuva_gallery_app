# Kuva Gallery: next work list (A to M)

Finalized by Circle on 17 Dec 2026. Notes only, no build started yet.

## Rules
- The app must stay very light. Heavy parts (converter etc.) as on-demand modules; prefer built-in Android APIs.
- Gallery is the main feature and must stay a real gallery. Extra features must never weaken it.

## Important
- D. Instant cold start, no shimmer after the first load.

## Fixes from the code report
1. Vault: album lock removable without PIN; app not locked on cold start; hide doesn't verify PIN.
2. Hidden photos still stay in the phone gallery (Circle's call whether to delete originals).
3. Cloud backup never uploads (backup queue never filled).
4. Placeholder app ID and debug signing key (signing key must not change for updates).
5. Isar 3 unmaintained (now isar_community; keep an eye).
6. Open PRs for the 3 fix branches once the Claude GitHub App is on the repo.

## Circle's items
- A. In-app local notification system.
- B. Own full file manager (device storage and memory card): create/delete folders, move and copy files and folders, create files with different extensions, open and read many file types inside the app (.md, PDF and more).
  - Bottom bar: 1 Gallery (home), 2 File manager, 3 Document scanner, 4 Converter.
  - Document scanner: real scan like Adobe Scan (detects the page, flattens it, crisp black on white). Hands-free auto-capture, keeps adding pages (100+), saved as one PDF. Route 1: ML Kit scanner screen with auto-capture. Route 2 (fallback): own camera screen that auto-captures when the page is steady. Output: PDF plus ebook formats like EPUB; text via ML Kit Text Recognition (OCR, on-device, supports Hindi).
  - Converter: audio from video, photos to PDF, full PDF/document toolkit like iLovePDF (PDF to PNG, PDF to Word, etc.). PDF to Word fully offline is hard; decide at planning.
- C. Selection visibility: selection border and tick in reverse of the theme (white on dark, black on light).
- D. Instant cold start: cache gallery data after first load; reopen with no shimmer. Shimmer only on the very first open.
- E. Nearby app-to-app sharing (Bluetooth + WiFi, like SHAREit/AirDrop), very fast. Entry "Share data" in Settings, and a Share button in the top app bar.
- F. Inside a folder, selecting an image shows only Delete; add Copy and Move too.
- G. Top app bar: remove Backup (stays in Settings only); put Vault in its place, and Share data first.
- H. Backend + online friends sharing:
  - Username-only anonymous registration; app makes a device ID and user ID and sends device info.
  - Friends: send a request by username; friends only after the other accepts.
  - Friends can share gallery data and any files online, big files 1-2 GB too.
  - Transfer instant, end-to-end encrypted, direct phone to phone; the file never goes through the server. A small signaling server is still needed to connect the phones, and both must be online.
- I. Vault icon: replace the circle-with-key icon with a proper vault icon (Huge Icons).
- J. Chat inside Share: Telegram/Signal-style instant chat with online status, for short texts while sharing.
- K. Converter screen gets 2 tabs: Converter and Downloader. Downloader: paste any video link (Instagram, YouTube, Pinterest, etc.), download video or audio only. Saved to "Kuva Downloader" folder; converted files to "Kuva Converter" folder; both show in the gallery. Note: YouTube/Instagram downloader apps often get rejected on Play Store; decide at planning.
- L. Received shares go to a "Kuva Share" folder, a separate subfolder per sender, shown in gallery and file manager.
- M. File manager APK section (like Google Files): finds and lists every APK on device storage and memory card, with the count.
