# ARCHITECTURE.md — Mangrin Technical Architecture

## Design Philosophy
Mangrin combines a dependency-inverted local/remote data core (`lib/data/`) with a sleek 3-tab UI shell (`lib/features/shell/`) built on semantic `MangrinColors` tokens (`lib/core/theme/`).

## Directory Layout
```text
lib/
├── main.dart                     # App entrypoint, theme wiring, MangrinShell
├── core/
│   ├── constants/                # App version, API endpoints, default feeds
│   ├── theme/                    # MangrinColors (semantic tokens) & MangrinTheme
│   └── utils/                    # HTML cleaner, date formatting, XML helpers
├── data/
│   ├── models/                   # MediaItem, TrackedEntry, NewsItem, enums
│   ├── repositories/             # LibraryRepository, AppPreferencesRepository, MetadataRepository, NewsRepository
│   ├── services/                 # BinaryBackupCodec (.mgb), AppLockService (local_auth)
│   └── sources/                  # AniListSource, MalRssSource, MangrinCustomSource
└── features/
    ├── shell/
    │   ├── mangrin_shell.dart                # 3-tab Home / Stack / You shell, scroll-hiding nav bar & Global Search
    │   └── widgets/
    │       ├── brand_primitives.dart         # InvertedCapsulePainter, SquiggleWavePainter, AnimatedBrandWordmark
    │       ├── mangrin_header.dart           # Inverted-curve collapsing header (morphs per screen)
    │       └── mangrin_floating_nav_bar.dart # Frosted-glass capsule nav bar (supports You PFP)
    ├── home/
    │   ├── home_tab_view.dart                # Home tab orchestrator
    │   └── widgets/
    │       ├── home_banner_carousel.dart     # Shuffled recommendation carousel + opaque '+' Stack button
    │       ├── story_updates_strip.dart      # Squircle Stack updates & news strip + empty/no-new prompts
    │       ├── story_viewer_screen.dart      # Full-screen story viewer (36h updates + 50h MAL RSS news)
    │       ├── rankings_strip.dart           # Netflix-style Top 10 strip
    │       ├── rankings_screen.dart          # Full Top 50 Rankings + morphed header + edge-hold slider
    │       └── expandable_media_section.dart # Inline expandable Famous / Best / New lists
    ├── stack/
    │   ├── stack_tab_view.dart               # Stack tab (secondary category capsule, half-pill filter/sort, +1)
    │   └── widgets/
    │       └── stack_entry_sheet.dart        # Frosted curved entry editor
    ├── you/
    │   ├── you_tab_view.dart                 # You tab (PFP, name, deep search, Accounts, Settings, Data & Security, About)
    │   ├── settings_screen.dart              # Categorised Settings (Appearance, Reading, Feed, Notifications)
    │   ├── data_security_screen.dart         # Binary .mgb Backup/Restore & Password/Biometric lock
    │   ├── about_screen.dart                 # About screen (icon, copyable info, changelog, Mahomi Module)
    │   └── app_lock_screen.dart              # Fallback unlock retry screen
    └── content/
        ├── content_detail_screen.dart        # Full Content View screen with top-edge frosted blur
        ├── media_collection_view.dart        # Reusable List / Cards / Grid renderer
        └── stack_category_sheet.dart         # Stack category picker modal
        ├── content_detail_screen.dart        # Full Content View screen
        └── stack_category_sheet.dart         # Stack category picker modal
```

## Navigation Structure (3-Tab Scope)
1. **Home** — Personalised feeds, news, updates, and Global Search entry point from the header.
2. **Stack** — Unified personal reading tracker & management hub across Manga, Manhwa, Webtoons, and Comics.
3. **You** — Profile (PFP & name), Accounts & Sync (`AniListAuthService` + `TrackingSyncService`), Extensions (`MihonExtensionService.shared` via `DartotsuExtensionBridge`), Settings, Data & Security (`.mgb` selective backup/restore, lock, permissions, delete all), and About.

## Reading, Extensions & Sync (`0.0.4-alpha`)
- **Tracking Sync (`TrackingSyncService`):** Reconciles `TrackedEntry` (`status`, `chaptersRead`, `rating`, `rereads`, `startDate`, `endDate`, `notes`, `isHidden`) between `LibraryRepository` and `AniListAuthService` (`SaveMediaListEntry`) using either `Global Tracking` (`Auto-Update (Highest)` / `Priority Update`) or `Specific Tracking` (isolated per-service panels + exception auto-shift).
- **Extensions (`MihonExtensionService.shared`):** Wraps `DartotsuExtensionBridge` (`ItemType.manga`) with GetX `ExtensionState` stream bindings for live Repo Store, extension installation/management, WebView bot-check launching, uptime checks, and per-format benchmarking.
- **Chapters & Reader (`ChaptersScreen`, `ReaderScreen`, `ReaderController`):** Reached via pull-up circle-arrow trigger on `ContentDetailScreen` (with Retry on error), supporting chapter filtering/sorting, long-press mass selection, vertical webtoon & LTR/RTL paged modes, double-tap zoom, and edge tap-zones.
- **Chapter Release Notifications (`ChapterReleaseService`, `NotificationService`):** Checks selected Stack statuses (Reading / Plan to Read / On Hold) sequentially through Mahomi with per-source/language/scanlator/match baselines, silent first-run seeding, dedupe keys, capped rotating checks, foreground/lifecycle/manual scheduling, Wi-Fi-only option, and Settings controls under Notifications; Android posts on the `mangrin_chapters` channel.
- **Distributed Permissions (`PermissionControlService`):** Notifications prompt on first Story open and inline in Settings, Install Packages in Extensions, and Storage/Other permissions in Data & Security.
