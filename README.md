# Mangrin

![Mangrin feature graphic](store_assets/feature_graphic.jpg)

**Minimal reading tracker & editorial updates for manga, manhwa, webtoons, and comics.**

Mangrin is an offline-first Android app built with Flutter. It pairs a quiet, editorial interface with fast chapter tracking, on-device personalization, live industry news, and optional AniList sync — no accounts or login walls required to get started.

**Current version:** `0.4.0-beta+24` · **Platform:** Android · **App ID:** `manga.grin`

## Features

- **Stack** — One library for manga, manhwa, webtoons, and comics. Track reading status, chapter progress, ratings, notes, re-reads, and custom categories, with per-title AniList sync toggles.
- **Home** — A personalized discovery feed backed by an on-device taste profile (`For You`), banner carousel, Top 10 / Top 50 rankings, and an updates-and-news story strip powered by AniList metadata and MyAnimeList RSS.
- **Chapters & Reader** — Vertical-scroll and LTR/RTL paged reading, exact page resume, offline chapter downloads with a persistent queue, release notifications, and reader settings (E-Ink flash, tinting, gestures).
- **Sources & Extensions** — Mahomi source engine with strict source pinning, language/scanlator selection, WebView challenge handling, extension management, and on-device source signing keys.
- **AniList Sync** — Optional OAuth sign-in, explicit per-title sync, custom list support, and AniList list import.
- **Data & Security** — Local-first storage with selective `.mgb` backup/restore, password/biometric app lock, and one-tap data deletion.
- **Interface** — A 3-tab `Home / Stack / You` shell with light and dark themes, semantic brand colors, Nunito typography, and borderless frosted glass surfaces.

## Screenshots

| Discover & Vote | Stack (Light) |
| :---: | :---: |
| ![Discover](store_assets/promo_discover_vote.jpg) | ![Stack](store_assets/promo_stack_light.jpg) |

## Tech Stack

- **Flutter / Dart** (Dart SDK `^3.15.0-118.1.beta`) targeting Android, with native Kotlin components for notifications, WebView extraction, downloads, and APK updates
- **Metadata & News:** AniList GraphQL API, MyAnimeList RSS
- **Sources:** [Mahomi](https://github.com/Ripaya/Mahomi) Dart plugin
- **Storage:** `shared_preferences` with JSON serialization and local file storage
- **Other packages:** `flutter_web_auth_2`, `local_auth`, `permission_handler`, `path_provider`, `archive`, `http`, `xml`, `dart_nostr`

## Getting Started

### Prerequisites

- Flutter SDK using the Dart version required by `pubspec.yaml` (currently `^3.15.0-118.1.beta`)
- Android SDK, build tools, NDK, and CMake
- A sibling checkout of the **Mahomi** repository, because `pubspec.yaml` references its Dart plugin by relative path:

  ```text
  parent/
  ├── Mangrin/   # this repository
  └── Mahomi/    # provides reference/dart (mahomi_plugin)
  ```

### Run & Test

```bash
flutter pub get
flutter test
flutter run
```

### Release Build

Release signing reads `android/key.properties` (kept out of version control; see `AGENTS.md` for the local setup). Configure it before building:

```bash
flutter build apk --release
# Optional: strip native debug symbols and re-sign a minimal APK
scripts/minimize_apk.sh
```

## Project Structure

```text
lib/
├── main.dart      # Entry point, themes, MangrinShell
├── core/          # Constants, navigation, theme tokens, notifications, utilities
├── data/          # Models, repositories, services, Mahomi integration, sources
└── features/      # Shell, Home, Stack, Content, Chapters/Reader, You
android/           # Android/Kotlin host, manifests, icons, Gradle config
assets/            # Branding assets and bundled Nunito fonts
test/              # Unit and widget tests
store_assets/      # Promotional graphics for store listings (not bundled in APK)
scripts/           # Local build helper scripts
```

## Documentation

- [ARCHITECTURE.md](ARCHITECTURE.md) — Data flow, modules, sources, and sync design
- [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) — Color tokens, typography, and component rules
- [BRANDING.md](BRANDING.md) — Brand mark geometry, palette, and icon rules
- [PROGRESS.md](PROGRESS.md) — Completed milestones and release notes
- [IDEA.md](IDEA.md) — Product vision and roadmap
- [AGENTS.md](AGENTS.md) — Contributor and Termux build guide
- [TRACKING_AUDIT.md](TRACKING_AUDIT.md) — Tracking behavior audit

## Status

`0.4.0-beta` is under active development. Planned work includes the custom Mangrin personalization backend, dynamic rankings, and expanded account/feedback features — see [PROGRESS.md](PROGRESS.md) and [IDEA.md](IDEA.md).

## Disclaimer

Mangrin does not host or distribute manga, manhwa, webtoons, or comics. Metadata is provided by AniList, news by MyAnimeList RSS, and reading content is fetched through user-configured Mahomi sources. Respect copyright and the laws applicable in your region.
