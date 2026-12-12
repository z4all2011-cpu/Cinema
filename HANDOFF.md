# HANDOFF.md — `cinema_party_app`

**Repo:** `C:\Users\Lenovo\.gemini\antigravity\scratch\cinema_party_app` (no `.git` initialized)
**Audit:** `PROJECT_AUDIT.md` | **Target:** Production-ready Android release

## Step 1 Status (P0-1, P0-2, P0-7 partial) — DONE (pending real keystore)
- **R8 APK:** `build/app/outputs/flutter-apk/app-release.apk` (99.3 MB, built 2026-12-12 01:10) with `isMinifyEnabled=true` & `isShrinkResources=true` (signed with debug fallback; `android/key.properties` not yet created).
- **Files touched:**
  - `android/app/src/main/res/xml/network_security_config.xml` (new: cleartext only for `127.0.0.1`, `localhost`)
  - `android/app/src/main/AndroidManifest.xml:10` (`networkSecurityConfig`, removed `usesCleartextTraffic`)
  - `android/app/build.gradle.kts:9-21,44-82` (`key.properties` release signing + debug fallback, R8 + `proguard-rules.pro`)
  - `android/app/proguard-rules.pro`, `android/key.properties.example`, `.gitignore`
  - `docs/.well-known/assetlinks.json`, `docs/.nojekyll`, `tool/print_release_sha256.ps1` (needs real release SHA-256 once `key.properties` is added)

## Remaining Task Packets (Execute A -> F)
| Packet | Scope (Audit IDs) | Model | Target Files | Verify |
|---|---|---|---|---|
| **A** | Local HTTP token, bounded pool, socket close, `dispose()`, cancellable `startStream` (P0-5, P1-2, P1-3) | Claude Sonnet | `TorrentBridge.kt`, `MainActivity.kt` | `.\android\gradlew.bat :app:compileDebugKotlin` |
| **B** | Replace `_xorStream` w/ `AesGcm`, strong room secret, safe `dispose()`, cap chat=200 (P0-3, P1-4) | Claude Sonnet | `lib/services/watch_party_sync_service.dart`, `pubspec.yaml` | `flutter analyze` + `flutter test` |
| **C** | APK SHA-256 + cert sig check, `http.Client` DI, `GoogleDriveUrlHelper` (P0-6, P2-2, P2-3) | Claude Sonnet | `app_update_service.dart`, `stream_resolver_service.dart`, `google_drive_url_helper.dart`, `AppUpdateBridge.kt` | `flutter analyze` + `flutter test` |
| **D** | Host-lock/URL/size checks, URI regex, buffering overlay, dedupe `progressStream`, `StremioService.dispose()`, `_safeColorMode` persist, sub cleanup (P0-4, P0-7, P1-1, P1-5, P1-6, P1-7, P2-5) | Gemini Flash | `lib/main.dart`, `lib/services/stremio_service.dart` | `flutter analyze` |
| **E** | Extract `SubtitleService` & tab/dialog widgets from `main.dart` (P2-1) | Gemini Flash | `lib/main.dart`, `lib/services/subtitle_service.dart`, `lib/widgets/*` | `flutter analyze` |
| **F** | Unit tests (Subtitle, Drive URL, URI, UpdateService), clean TODOs (P2-4), final APK build | Gemini Flash | `test/*`, `android/app/build.gradle.kts` | `flutter analyze` + `flutter test` + `flutter build apk --release --target-platform android-arm64` |
