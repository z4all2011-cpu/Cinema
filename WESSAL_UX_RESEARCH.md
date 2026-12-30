# Wessal (وِصال) — Product & UX Research Report

> **Research Scope & Compliance:** Conducted strictly via safe ADB inspection (`pm list packages`, `dumpsys package`, `uiautomator dump`, `screencap`) on public UI flows for UX research and original feature inspiration for `cinema_party_app`. No private user data, proprietary question copy, or visual assets were extracted or reproduced.

---

## 1. Technical & Structural Snapshot (`dumpsys package`)

- **Package Name:** `com.shehadeh.lovestory` (`versionName=1.0.16`, `versionCode=16`, `minSdk=29`, `targetSdk=37`)
- **Primary Activity:** `app.couples.android.MainActivity` (single-activity **Compose Multiplatform** architecture)
- **Deep Linking & Sharing:**
  - Verified HTTPS App Links (`https://getwessal.com/i/...`, `autoVerify=true`) + custom fallback scheme (`couples://i`).
  - Declares `ACTION_SEND` (`text/plain`) so users can share links/text straight into the app from other apps.
- **Retention & System Surface:**
  - **10 Jetpack Glance Home Screen Widgets:** relationship counter, daily prompt, partner mood, meetup countdown, distance, quick snap, shared photo, upcoming events, stats/streaks, and shared note board.
  - **Background/Media Stack:** Firebase Cloud Messaging (`CouplesMessagingService`), Media3 (`MediaSessionService`), and WorkManager.
- **Top-Level Navigation (6-Tab RTL Bottom Bar):**
  `رحلتنا` (Home Hub) · `الألعاب` (Games) · `مشاهدة` (Watch Together) · `قصتنا` (Timeline) · `دفترنا` (Shared Archive) · `الإعدادات` (Settings)

---

## 2. Core Concept & Engagement Loop

Wessal retains two users by solving the hardest problem in two-player apps: **asynchronous cold start and repeated conversation triggers**.

1. **Zero Dead-End Solo Start ("Start Before Partner Joins"):**
   - Before pairing completes, the home screen surfaces a dedicated solo-ready section (*"You can start on your own"*). One user can immediately prepare a personal quiz, set preferences, or browse play modes so the partner receives ready-made content the moment they join.
2. **Low-Friction Dual-Fallback Pairing:**
   - The invite modal presents an illustrated envelope with a single-tap HTTPS link **plus** a short alphanumeric fallback code right underneath (*"Link didn't work? Code: ..."*), a pulsing waiting indicator, and a non-blocking *"Continue solo for now"* exit.
3. **Secret Answer → Simultaneous Reveal Loop:**
   - Instead of trivia speed-tests, most games ask each player to select an answer privately (marked with a lock/privacy indicator) and reveal both picks together. The payoff is **comparing alignment and sparking discussion**, not just winning points.
4. **Ephemeral Play → Persistent Shared Archive (`دفترنا`):**
   - Agreed answers and discussion-worthy mismatches from daily prompts and planning games automatically roll into a shared notebook, turning one-off game rounds into an emotional keepsake.
5. **Milestone-Gated Progression:**
   - Future-planning packs are visibly teased in the Games grid behind relationship milestones (e.g., engagement unlock badges), creating long-term curiosity.
6. **Watch-Together Synergy:**
   - Wessal explicitly places a Watch Together card right on its main hub alongside games, confirming that **co-watching + short interactive couples/friends games** belong in the same shared evening ritual.

---

## 3. Feature & Category Breakdown

The **Games Hub** groups activities into three clear behavioral tiers using a clean 2-column gradient card grid:

| Tier | Game Archetypes Observed | Core Interaction Mechanic |
| :--- | :--- | :--- |
| **1. Discovery & Q&A** *(اكتشفوا بعض)* | • Conversation card deck (~15 cards, ~20 min)<br>• "How well do you know me?" 10-question quiz builder<br>• "What would you do if...?" 10-round secret scenarios<br>• Partner-prediction quiz | • Linear progress bar (`1 of 10`)<br>• 4 large full-width radio-pill choices<br>• Secret-answer privacy cue before reveal<br>• Inline customization chips (swap prompt, edit choices, pick from presets) |
| **2. Play Together** *(العبوا سوا)* | • Collaborative photo jigsaw puzzle<br>• Act-it-out / Charades word guessing | • Synchronous tactile or voice/camera interaction for active breaks |
| **3. Plan Tomorrow** *(خططوا لبكرا)* | • Future-life alignment prompts<br>• Event/wedding style picks<br>• Hidden/surprise date scratch cards | • Stage-locked cards with subtle lock icons and unlock condition text |

**Pre-Game Launch Sheet Pattern:**
Every game opens a clean pre-launch sheet displaying:
1. Hero illustrated gradient card
2. Clear session scope & duration estimate (e.g., *"10 scenarios, answered in secret"* or *"15 cards, ~20 minutes"*)
3. Play-mode selector (*Pass-and-Play on one phone* vs. *Synced across two phones*)
4. Full-width bottom primary CTA

---

## 4. UX & Visual Highlights

- **Cozy Dark-Plum Aesthetic:** Deep dark gradient surfaces with subtle floating ambient accents feel intimate and cinema-friendly — aligning naturally with `cinema_party_app`'s existing dark `#0B0B0F` / `#7C3AED` palette.
- **High-Contrast Card Ergonomics:** Distinct color-coded category cards (rose, amber, indigo, cobalt, emerald) with crisp minimalist icons make scanning effortless without text clutter.
- **Answer-Card Hierarchy:** Options are stacked as wide, generous-padding translucent pills with subtle 1dp borders, a radio indicator on the trailing edge (left side in RTL), and a muted primary CTA that activates only after selection.
- **Authentic Conversational Arabic & RTL Polish:**
  - Uses warm, approachable conversational phrasing rather than stiff formal Arabic.
  - Proper RTL layout throughout: progress bar fills right-to-left, back/close navigation sits cleanly in the top-right corner (`→`), and question counters align cleanly opposite it.
- **Inline Player Agency:** During quiz setup, quick pill chips (*swap question*, *edit options*, *pick from presets*) let users personalize rounds in place without modal friction.

---

## 5. Actionable Adaptation Plan for `Cinema Party`

We can build an **original "استراحة" (Intermission & Couples/Friends Games)** experience directly inside `cinema_party_app`, leveraging our already-shipped **MQTT over TLS + AES-GCM 256-bit** `WatchPartySyncService`!

### 5.1 Why This Fits Cinema Party Perfectly
- **Zero-Friction Intermissions:** Users can launch a quick 5-minute game **while a torrent is buffering**, **during a movie pause**, or **after an episode ends** — without leaving the room or sharing another invite link.
- **Works Both Solo/Pass-and-Play and Remote-Synced:** If disconnected from a room, players can still play Pass-and-Play on one phone; when connected to a room, every round syncs in real time over AES-GCM encrypted MQTT.

### 5.2 Suggested UI Placement in `cinema_party_app`
1. **4th Bottom Navigation Tab (`استراحة` / `الألعاب`):** Add an `Icons.sports_esports_outlined` destination alongside `المكتبة`, `إضافات Stremio`, and `الدردشة` in `lib/main.dart`.
2. **Quick-Control Chip (`استراحة 🎲`):** Add an `ActionChip` in the player's horizontal quick-control bar (next to `مزامنة الآن` and `الترجمة`) that opens the Games tab or launches a quick 3-card buffering mini-round.
3. **Buffering Hook (Optional Phase 2):** While `_resolvingStream == true` (torrent preparing), show a subtle non-intrusive pill button: *"بانتظار التحميل؟ العب جولة سريعة 🎲"*.

### 5.3 Original Game Modes (MVP Scope — 100% Original Content)

1. **جاوب بالسر (Secret Scenarios — 8 rounds, ~5 min):**
   - Original movie-night, travel, everyday life, and friendship/couples dilemmas with 4 choices.
   - Both players pick secretly on their own devices (`🔒 إجابتك مخفية حتى يجاوب شريكك`).
   - Once both answers arrive, both cards flip/reveal simultaneously with a match highlight + end-of-game compatibility percentage.
2. **بطاقات استراحة (Intermission Talk Cards — 12 cards, ~10 min):**
   - Original conversation prompts across 3 original decks: **ليلة سينما** (Cinema & Movies), **تعارف خفيف** (Light Icebreakers), and **أعمق شوي** (Deeper Talks).
   - Includes a *"بدّل البطاقة"* (Swap Card) button and a *"أرسل للدردشة"* (Post to Room Chat) action that drops the prompt into `WatchPartySyncService.chatMessages` so both players can reply or react.
3. **من فينا؟ (Who's More Likely — 10 fast votes, ~3 min):**
   - Two big side-by-side vote buttons (`أنا` vs. `شريكي`) with instant synced reveal — ideal for quick pauses between episodes.

### 5.4 Encrypted Event Schema (`WatchPartySyncService`)

All game events travel over the existing AES-GCM encrypted MQTT channel (`WatchPartySyncService.sendEvent`) with **no new backend or broker required**:

```json
// 1. Host (or initiating peer) starts/syncs a game session
{
  "type": "game_state",
  "sessionId": "g_8f2a9c",
  "mode": "secret_scenarios",
  "deckId": "cinema_night",
  "cardIds": ["sc_01", "sc_04", "sc_07", "sc_12", "sc_15", "sc_19", "sc_22", "sc_25"],
  "cardIndex": 0,
  "phase": "answering"
}

// 2. Each player submits their secret choice (UI hides partner's pick until both answer)
{
  "type": "game_answer",
  "sessionId": "g_8f2a9c",
  "cardIndex": 0,
  "choiceIndex": 2,
  "submittedAtMs": 1798660000000
}

// 3. Round progression / deck actions (honors hostLocked via isSenderAuthorized)
{
  "type": "game_action",
  "sessionId": "g_8f2a9c",
  "action": "next",
  "cardIndex": 1
}
```

**Sync & Race-Condition Safety Rules:**
- **Simultaneous Reveal Integrity:** Both clients store `myChoice` and `partnerChoice` locally per `(sessionId, cardIndex)`. The UI remains in `waiting_partner` state (`بانتظار اختيار شريكك...`) until both values are non-null, then renders the reveal view deterministically.
- **Late Join / Reconnect Sync:** On `peer_joined` or `request_state`, the host re-emits the current `game_state` (plus whether the host has already answered, without revealing `choiceIndex` early).
- **Host-Lock Compatibility:** `game_state` and `game_action` respect `_sync.isSenderAuthorized(data)` when `hostLocked` is enabled, while `game_answer` is always accepted from the connected peer.

### 5.5 Clean Modular File Plan (Zero Bloat to `main.dart`)

| File | Responsibility |
| :--- | :--- |
| `lib/models/intermission_game_models.dart` | `GameMode`, `GameDeck`, `GamePrompt`, `GameSessionState`, `RoundResult` |
| `lib/data/original_game_decks.dart` | Curated 100% original Arabic decks (Cinema Night, Light Discovery, Deep Scenarios, Who's More Likely) |
| `lib/services/intermission_game_controller.dart` | `ChangeNotifier` / `ValueNotifier` controller subscribing to `WatchPartySyncService.events`, managing pass-and-play & synced state machines |
| `lib/screens/intermission_games_tab.dart` | 2-column gradient game hub matching Cinema Party's dark purple theme + pre-game launcher sheet |
| `lib/widgets/intermission_game_play_sheet.dart` | Active gameplay sheet (RTL progress bar, privacy badge, radio-pill options, reveal animation, end-of-round match summary) |

### 5.6 Phased Rollout Roadmap

- **MVP (Phase 1):**
  - Implement the 4th tab (`استراحة`), `IntermissionGameController`, and the first 2 modes (**جاوب بالسر** + **بطاقات استراحة**) with ~45 original Arabic prompts.
  - Support both **Pass-and-Play** (offline/solo) and **Live Room Sync** (over `WatchPartySyncService`), plus unit tests for the state machine and secret-reveal transitions.
- **Phase 2 (Engagement Polish):**
  - Add **من فينا؟** quick-vote mode, inline prompt-swap / custom-option editor chips, and a one-tap *"تثبيت في الدردشة"* highlight card.
  - Add a subtle buffering-screen shortcut (*"العب جولة سريعة أثناء التحميل"*) and an optional end-of-session compatibility recap card.
