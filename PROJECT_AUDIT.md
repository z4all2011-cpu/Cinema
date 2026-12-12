# Cinema Party App (`cinema_party_app`) — Architectural & Security Audit

---

## 1. Executive Summary

- **Overall Health Score:** **5.5 / 10** (Functional prototype with solid torrent session isolation and good unit test coverage for pure-Dart helpers, but blocked from production readiness by debug release signing, cleartext HTTP allowance, custom/weak sync cryptography, and a 1,560-line God Widget).
- **Tech Stack Overview:**
  - **UI & App Layer:** Flutter (`sdk: ^3.12.0`), `media_kit` (`^1.2.6`) + `media_kit_video` (`^2.0.1`), `app_links` (`^6.3.3`), `share_plus` (`^13.3.1`), `youtube_explode_dart` (`3.1.0`), `mqtt_client` (`^10.14.0`), `shared_preferences` (`^2.5.6`).
  - **Android Native Layer:** Kotlin (`JVM 17`, AGP `9.0.1`, Kotlin `2.3.20`), `TorrentStream-Android` (`3.0.0`) with an embedded `ServerSocket`-based `LocalTorrentHttpServer`, `FileProvider` APK installer bridge (`AppUpdateBridge.kt`), `minSdk >= 21`.
  - **Sync & Catalog:** Stremio JSON API (`Cinemeta`, `Torrentio`, `OpenSubtitles`), public MQTT TLS broker (`broker.emqx.io:8883`) with room-code-derived symmetric keys.

### Top 3 Architectural Strengths
1. **Clean Native Bridge Isolation for Torrents:** `TorrentBridge.kt` isolates each stream in a monotonic `sessionCounter` folder (`cacheDir/torrents/s_<id>`) and serializes lifecycle commands via a single-thread `controlExecutor`, preventing rapid episode-switching race conditions.
2. **Defensive Path & ABI Selection in In-App Updater:** `AppUpdateBridge.kt` uses `FileProvider` scoped strictly to `cacheDir/updates/` (`file_paths.xml`) and `AppUpdateService.selectApkUrlForAbis` selects the optimal APK for `Build.SUPPORTED_ABIS`.
3. **Resilient Stremio Fallback & Caching:** `StremioService` provides built-in fallback manifests when offline/timed out and caches catalog results in memory with a 10-minute TTL.

### Top 3 Architectural Weaknesses
1. **Monolithic UI/State Layer:** `lib/main.dart` (`_HomeWatchPartyScreenState`, ~1,560 lines) couples video playback, torrent monitoring, MQTT event handling, subtitle parsing, deep linking, catalog browsing, and app updates in a single `State` object.
2. **Insecure Transport & Custom Sync Crypto:** `AndroidManifest.xml` permits global cleartext HTTP (`usesCleartextTraffic="true"`), while `WatchPartySyncService` uses a custom SHA-256 XOR stream cipher keyed only by a 6-character room code over an unauthenticated public MQTT broker.
3. **Production Build & Lifecycle Gaps:** Release builds are signed with debug keys with R8/ProGuard disabled, `LocalTorrentHttpServer` uses an unbounded `CachedThreadPool`, and paused video playback incorrectly triggers a full-screen buffering overlay.

---

## 2. Critical Issues (P0 - Fix Immediately)

### P0-1: Release Build Signed With Debug Keystore and R8/ProGuard Disabled
- **File & Line:** [android/app/build.gradle.kts:29-36](android/app/build.gradle.kts#L29-L36)
- **Problem:** The `release` build type assigns `signingConfig = signingConfigs.getByName("debug")` and disables minification/shrinking (`isMinifyEnabled = false`, `isShrinkResources = false`). Debug keys are publicly known and rejected by app stores; anyone can forge an update signed with the standard Android debug key if the user installs debug-signed APKs. Additionally, `proguard-rules.pro` is never applied.
- **Suggested Fix:** Configure a dedicated release keystore via `key.properties` (excluded from VCS) and enable R8 with the existing `proguard-rules.pro`:
```kotlin
release {
    signingConfig = signingConfigs.getByName("release")
    isMinifyEnabled = true
    isShrinkResources = true
    proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
}
```

### P0-2: Global Cleartext HTTP Traffic Enabled (`usesCleartextTraffic="true"`)
- **File & Line:** [android/app/src/main/AndroidManifest.xml:10](android/app/src/main/AndroidManifest.xml#L10)
- **Problem:** `android:usesCleartextTraffic="true"` allows any `http://` request across the entire app (Stremio addons, subtitle downloads, direct video URLs) to travel unencrypted, exposing users to MITM tampering and malicious stream/subtitle injection. It is only actually required for `LocalTorrentHttpServer` on `127.0.0.1`.
- **Suggested Fix:** Remove `android:usesCleartextTraffic="true"` and add `android:networkSecurityConfig="@xml/network_security_config"` permitting cleartext **only** for `127.0.0.1`/`localhost`:
```xml
<!-- res/xml/network_security_config.xml -->
<network-security-config>
    <base-config cleartextTrafficPermitted="false" />
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="false">127.0.0.1</domain>
        <domain includeSubdomains="false">localhost</domain>
    </domain-config>
</network-security-config>
```

### P0-3: Home-Rolled Stream Cipher & Deterministic Public MQTT Topic Keyed by 6-Char Room Code
- **File & Line:** [lib/services/watch_party_sync_service.dart:28-30](lib/services/watch_party_sync_service.dart#L28-L30), [lib/services/watch_party_sync_service.dart:61-136](lib/services/watch_party_sync_service.dart#L61-L136)
- **Problem:**
  1. `_xorStream` implements custom cryptography (`SHA-256(key || nonce || counter)` XORed with plaintext) instead of standard AEAD (`AES-GCM` or `ChaCha20-Poly1305`).
  2. Both the encryption/MAC keys and the MQTT topic (`cinemaparty/v1/<sha256_prefix>`) are derived solely from a 6-character code (`32^6 ≈ 1.07 × 10^9` combinations) on the public unauthenticated `broker.emqx.io:8883`. Anyone can enumerate active topics and offline-brute-force the 6-char code, then decrypt chat/streams or spoof `host_lock` / `load_stream` events.
- **Suggested Fix:** Use a longer cryptographic room secret (e.g., 128-bit token embedded in the invite link alongside a short display ID, or an authenticated relay backend) and replace `_xorStream` + manual HMAC with a vetted AEAD cipher (`cryptography` package `AesGcm.with256bits()`).

### P0-4: Unvalidated Remote `load_stream` & `subtitle_data` Execution From MQTT Peers
- **File & Line:** [lib/main.dart:363-391](lib/main.dart#L363-L391), [lib/main.dart:509-527](lib/main.dart#L509-L527)
- **Problem:** `_handleSyncEvent` executes `load_stream` (opening arbitrary URLs/magnets in `mpv` or `TorrentStream`) and writes `subtitle_data` directly to `Directory.systemTemp` without validating sender authority (even when `hostLocked.value == true`), URL scheme allowlists (`https://`, `magnet:`), or maximum subtitle payload size.
- **Suggested Fix:** Track the host's `senderId` on room join; when `hostLocked.value` is true, ignore `load_stream`/`subtitle_data`/`sync` from non-host senders. Enforce URL scheme validation (`https`, `magnet`) and cap `subtitle_data` payload size (e.g., `<= 2 MB`).

### P0-5: Unauthenticated Local HTTP Server (`LocalTorrentHttpServer`)
- **File & Line:** [android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt:223](android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt#L223), [TorrentBridge.kt:289-345](android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt#L289-L345)
- **Problem:** `LocalTorrentHttpServer` serves `http://127.0.0.1:<port>/video` without checking the request path or a per-session secret token. Any other local process or WebView on the device can probe localhost ports and stream the active torrent content.
- **Suggested Fix:** Generate a random per-session token (`UUID.randomUUID().toString()`) and require `/video/<token>` in `handleClient`, returning `403 Forbidden` for mismatched paths.

### P0-6: In-App APK Updater Lacks Cryptographic Hash / Signature Verification
- **File & Line:** [lib/services/app_update_service.dart:142-186](lib/services/app_update_service.dart#L142-L186), [android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/AppUpdateBridge.kt:39-75](android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/AppUpdateBridge.kt#L39-L75)
- **Problem:** `downloadAndInstallApk` downloads APKs from `update.json`, GitHub Releases, or arbitrary user-pasted URLs and passes them directly to Android's package installer without verifying a SHA-256 checksum or signing certificate fingerprint.
- **Suggested Fix:** Add an optional `sha256` field to `update.json` and verify the downloaded file digest before calling `installApk`; additionally, validate the APK's signing certificate matches the currently installed app's signature in `AppUpdateBridge.kt` before launching `ACTION_VIEW`.

### P0-7: `android:autoVerify="true"` Without Hosted `assetlinks.json` & Unconstrained URI Parsing
- **File & Line:** [android/app/src/main/AndroidManifest.xml:49-55](android/app/src/main/AndroidManifest.xml#L49-L55), [lib/main.dart:711-723](lib/main.dart#L711-L723)
- **Problem:**
  1. `android:autoVerify="true"` on `z4all2011-cpu.github.io` fails Android 12+ App Link verification unless `https://z4all2011-cpu.github.io/.well-known/assetlinks.json` is served with the app's release SHA-256 cert fingerprint.
  2. `_parseRoomIdFromUri` accepts any URI with `room`/`roomId`/`code` query parameters without verifying `uri.scheme`/`uri.host` or restricting characters (`^[A-Z0-9]{4,12}$`), allowing arbitrary strings into `MqttServerClient` client IDs and topic hashes.
- **Suggested Fix:** Restrict `_parseRoomIdFromUri` to valid schemes/hosts and enforce `RegExp(r'^[A-Z0-9]{4,12}$').hasMatch(normalized)`.

---

## 3. High-Priority Improvements (P1 - Performance & Stability)

### P1-1: Buffering Overlay Shown Whenever Video Is Paused
- **File & Line:** [lib/main.dart:1081-1099](lib/main.dart#L1081-L1099)
- **Problem:** The overlay condition is `if (_nowPlayingTitle != null && !_player.state.playing && !_resolvingStream)`. Whenever a user pauses playback, `_player.state.playing` becomes `false`, causing a full-screen blocking `"جاري التخزين المؤقت قبل التشغيل..."` spinner to cover the paused video frame.
- **Suggested Fix:** Listen to `_player.stream.buffering` (or `_player.state.buffering`) instead of `!_player.state.playing`.

### P1-2: Unbounded Thread Pool & Active Socket Leaks in `LocalTorrentHttpServer`
- **File & Line:** [android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt:294-328](android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt#L294-L328)
- **Problem:**
  1. `Executors.newCachedThreadPool()` can spawn an unbounded number of OS threads when `mpv` issues rapid HTTP Range requests during seeking.
  2. `stop()` calls `executor.shutdownNow()`, which only interrupts threads; blocking `Socket` reads/writes or `torrent.videoStream.read()` may remain stuck until timeout.
  3. `controlExecutor` in `TorrentBridge` (`line 34`) is never shut down in `MainActivity.onDestroy()` ([MainActivity.kt:32-35](android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/MainActivity.kt#L32-L35)).
- **Suggested Fix:** Replace `newCachedThreadPool()` with a bounded `Executors.newFixedThreadPool(8)`, track active client `Socket`s in a synchronized set and close them on `stop()`, and add a `dispose()` method on `TorrentBridge` called from `MainActivity.onDestroy()`.

### P1-3: Blocking `Thread.sleep` Polling in `TorrentBridge.startStream`
- **File & Line:** [android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt:106-146](android/app/src/main/kotlin/com/cinemaparty/cinema_party_app/TorrentBridge.kt#L106-L146)
- **Problem:** `startStream` blocks `controlExecutor` using `Thread.sleep(350)` and a `Thread.sleep(50)` polling loop up to 5 seconds (`waitedMs < 5000`). If the user switches episodes rapidly, queued `stopStream()` / `startStream()` tasks back up behind the sleeping thread.
- **Suggested Fix:** Use `ScheduledExecutorService` or Kotlin `CoroutineScope(Dispatchers.IO)` with cancellable `Job`s per `activeSessionId` so cancelled sessions abort immediately without sleeping.

### P1-4: Async `disconnect()` Called From Sync `dispose()` & Unbounded Chat List
- **File & Line:** [lib/services/watch_party_sync_service.dart:224-228](lib/services/watch_party_sync_service.dart#L224-L228), [lib/services/watch_party_sync_service.dart:296-299](lib/services/watch_party_sync_service.dart#L296-L299)
- **Problem:** `dispose()` invokes async `disconnect()` without awaiting, then immediately closes `_eventController.close()`. Any in-flight MQTT callback arriving before `_updatesSub?.cancel()` completes can throw `Bad state: Cannot add new events after calling close`. Additionally, `chatMessages.value` grows indefinitely (`[...chatMessages.value, ...]`) in long sessions.
- **Suggested Fix:** Guard `_eventController.add(...)` with `if (!_eventController.isClosed)`, cancel `_updatesSub` synchronously before closing `_eventController`, and cap `chatMessages` to the most recent e.g. 200 entries.

### P1-5: Duplicate `progressStream` Subscriptions & Permanent 3s Speed Timer
- **File & Line:** [lib/main.dart:127-129](lib/main.dart#L127-L129), [lib/main.dart:569-596](lib/main.dart#L569-L596)
- **Problem:** `_HomeWatchPartyScreenState` subscribes to `_resolver.progressStream` **twice** (once in `_initAll` and again in `_startNetworkSpeedMonitor`), triggering two separate `setState()` rebuilds on every progress tick, and runs `_speedTestTimer` every 3 seconds even when idle.
- **Suggested Fix:** Merge both updates into a single `_resolver.progressStream.listen(...)` call and remove the redundant 3-second `Timer.periodic`.

### P1-6: Unclosed `http.Client` & Unbounded In-Memory Catalog Cache in `StremioService`
- **File & Line:** [lib/services/stremio_service.dart:24](lib/services/stremio_service.dart#L24), [lib/services/stremio_service.dart:33-34](lib/services/stremio_service.dart#L33-L34)
- **Problem:** `_client` is never closed (no `dispose()` method), and `_catalogCache` never evicts expired entries unless the exact same cache key is queried again.
- **Suggested Fix:** Add `void dispose() => _client.close();` (invoked from `_HomeWatchPartyScreenState.dispose()`) and prune expired entries or cap cache size (e.g., max 25 entries).

### P1-7: Software Video Decoding Forced (`hwdec: 'no'`) by Default
- **File & Line:** [lib/main.dart:69-74](lib/main.dart#L69-L74), [lib/main.dart:162-176](lib/main.dart#L162-L176)
- **Problem:** Forcing `hwdec: 'no'` (software CPU decoding) on all Android devices causes high battery drain, thermal throttling, and dropped frames on 1080p/4K streams, whereas `mediacodec-copy` only caused color distortion on specific older devices.
- **Suggested Fix:** Persist the user's `_safeColorMode` preference in `SharedPreferences` and consider defaulting to `mediacodec-copy` or surfacing an explicit toggle tooltip.

---

## 4. Code Quality & Refactoring (P2 - Maintainability)

### P2-1: God Widget (`_HomeWatchPartyScreenState`) Violates Separation of Concerns
- **File & Line:** [lib/main.dart:56-1560](lib/main.dart#L56-L1560)
- **Problem:** A single `State` class handles UI rendering, player lifecycle, subtitle VTT parsing/shifting, torrent progress, deep links, Stremio catalog/search/addons, MQTT sync, chat, and update dialogs.
- **Suggested Fix:** Extract dedicated controllers/services: `PlayerController`, `SubtitleService` (pure Dart, unit-testable), `DeepLinkCoordinator`, and split `_buildLibraryTab`, `_buildAddonsTab`, `_buildChatTab`, and `_showUpdateDialog` into separate widget files under `lib/screens/` and `lib/widgets/`.

### P2-2: Duplicated Google Drive URL Normalization Logic
- **File & Line:** [lib/services/app_update_service.dart:132-140](lib/services/app_update_service.dart#L132-L140), [lib/services/stream_resolver_service.dart:80-90](lib/services/stream_resolver_service.dart#L80-L90)
- **Problem:** Both services independently implement regexes to rewrite `drive.google.com` URLs into `drive.usercontent.google.com` download URLs with slightly inconsistent patterns.
- **Suggested Fix:** Extract a shared `GoogleDriveUrlHelper.toDirectDownloadUrl(String raw)` utility in `lib/utils/`.

### P2-3: Per-Call `http.Client` Allocation in `AppUpdateService`
- **File & Line:** [lib/services/app_update_service.dart:42](lib/services/app_update_service.dart#L42), [lib/services/app_update_service.dart:62](lib/services/app_update_service.dart#L62), [lib/services/app_update_service.dart:155](lib/services/app_update_service.dart#L155)
- **Problem:** Uses top-level `http.get` and inline `http.Client()` instead of accepting an injected `http.Client` (unlike `StremioService` at line 34), preventing mocked HTTP unit tests for `checkForUpdate` and `downloadAndInstallApk`.
- **Suggested Fix:** Inject `final http.Client _client;` via constructor `AppUpdateService({http.Client? client}) : _client = client ?? http.Client();`.

### P2-4: Leftover Template Comments, Legacy Gradle Flags, and Unused iOS Skeleton
- **File & Line:** [android/app/build.gradle.kts:18,30](android/app/build.gradle.kts#L18), [android/gradle.properties:4-6](android/gradle.properties#L4-L6), `ios/` directory
- **Problem:** `build.gradle.kts` retains Flutter template `TODO` comments; `gradle.properties` sets `android.newDsl=false` and `android.builtInKotlin=false`; the `ios/` runner exists despite Android-only native bridges (`TorrentBridge`, `AppUpdateBridge`).
- **Suggested Fix:** Clean up template `TODO`s, evaluate migrating to AGP's built-in Kotlin/new DSL when ready, and document Android-only status or remove unused iOS artifacts if iOS is permanently out of scope.

### P2-5: Temp Subtitle File Not Cleaned on `dispose()` & Local File Errors Uncaught
- **File & Line:** [lib/main.dart:449-456](lib/main.dart#L449-L456), [lib/main.dart:888-916](lib/main.dart#L888-L916)
- **Problem:** `_openSubtitlesPicker` (`choice == 'file'`) does not wrap `FilePicker.pickFiles` / `File.readAsBytes` in `try/catch`, and `_lastSubFile` is never deleted when `dispose()` runs.
- **Suggested Fix:** Wrap file picking/reading in `try/catch` with user toast feedback, and delete `_lastSubFile` inside `dispose()`.

---

## 5. Actionable Execution Plan

Follow this sequence so each step keeps the build green and passes `flutter analyze` and `flutter test`:

1. **P0 — Android Security & Manifest Hardening:**
   - Create `android/app/src/main/res/xml/network_security_config.xml` allowing cleartext only for `127.0.0.1` and `localhost`, and replace `android:usesCleartextTraffic="true"` in `AndroidManifest.xml`.
   - Configure release signing (`key.properties`) and enable `isMinifyEnabled = true` + `proguardFiles` in `android/app/build.gradle.kts`.
   - Host `assetlinks.json` on GitHub Pages (`docs/.well-known/assetlinks.json`) with the release keystore SHA-256 fingerprint.
2. **P0 — Local HTTP Server Token & Deep Link Validation:**
   - Add a per-session random path token to `LocalTorrentHttpServer` in `TorrentBridge.kt`.
   - Restrict `_parseRoomIdFromUri` in `lib/main.dart` to `RegExp(r'^[A-Z0-9]{4,12}$')` and allowed schemes/hosts.
3. **P0 — Sync Protocol & Update Integrity:**
   - Enforce host-lock authorization and URL/size validation in `_handleSyncEvent` (`lib/main.dart`).
   - Replace `_xorStream` in `WatchPartySyncService` with standard AEAD (`AES-GCM`) and upgrade room tokens beyond 6 characters (or separate display code from room secret).
   - Add SHA-256 verification to `AppUpdateService.downloadAndInstallApk` and signature verification to `AppUpdateBridge.kt`.
4. **P1 — Playback, Concurrency & Lifecycle Fixes:**
   - Fix the paused-state buffering overlay in `lib/main.dart` to check `_player.stream.buffering`.
   - Deduplicate `_resolver.progressStream` listeners and remove `_speedTestTimer`.
   - Bound `LocalTorrentHttpServer` thread pool (`newFixedThreadPool(8)`), track/close active client sockets on `stop()`, and replace `Thread.sleep` loops in `TorrentBridge.kt` with cancellable scheduling/coroutines.
   - Fix `WatchPartySyncService.dispose()` ordering, cap `chatMessages`, and add `StremioService.dispose()`.
5. **P2 — Modular Refactor & Test Expansion:**
   - Extract `SubtitleService` and `GoogleDriveUrlHelper` into `lib/services/` / `lib/utils/`, inject `http.Client` into `AppUpdateService`, and split `_HomeWatchPartyScreenState` tabs into dedicated widgets.
   - Add unit tests for `SubtitleService`, `GoogleDriveUrlHelper`, deep link URI parsing, and mocked `AppUpdateService.checkForUpdate`.
   - Run `flutter analyze`, `flutter test`, and `flutter build apk --release --target-platform android-arm64` to verify the final build.
