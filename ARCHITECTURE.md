# ARCHITECTURE.md — Mangrin Technical Architecture

## Design Philosophy
Mangrin combines a dependency-inverted local/remote data core (`lib/data/`) with a sleek 3-tab UI shell (`lib/features/shell/`) built on semantic `MangrinColors` tokens (`lib/core/theme/`).

## Directory Layout
```text
lib/
├── main.dart                     # App entrypoint, theme wiring, MangrinShell
├── core/
│   ├── constants/                # App version, API endpoints, default feeds
│   ├── crash/                    # CrashGuard & route observer
│   ├── navigation/               # MangrinPageRoute transitions & trailer observer
│   ├── personalization/          # On-device personalization engine, rulebook & For You controller
│   ├── services/                 # NativePlatformService, NotificationService (NotificationRoute)
│   ├── theme/                    # MangrinColors (semantic tokens) & MangrinTheme
│   └── utils/                    # HTML cleaner, date formatting, chapter utils, XML helpers
├── data/
│   ├── models/                   # MediaItem, TrackedEntry, NewsItem, source models, enums
│   ├── repositories/             # LibraryRepository, AppPreferencesRepository, MetadataRepository, NewsRepository
│   ├── services/                 # BinaryBackupCodec (.mgb), AppLockService, ChapterDownloadService,
│   │   │                         # download_models.dart, UpdateEventsService, StackContentCache,
│   │   │                         # PersonalizationService, personalization_models.dart, MahomiService
│   │   └── mahomi/               # mahomi_models, mahomi_cache_codec, mahomi_transports, mahomi_adapters, mahomi_service_{bundle,matching,chapters}
│   │   ├── downloads/            # chapter_download_storage.dart, chapter_download_worker.dart
│   │   ├── source_keys/          # source_key_models.dart, source_key_store.dart, source_key_extractor.dart
│   │   └── voting/               # Decentralized Nostr relay client, event codec & vote service
│   └── sources/                  # AniListSource, MalRssSource, MangrinCustomSource
└── features/
    ├── shell/
    │   ├── mangrin_shell.dart                # 3-tab Home / Stack / You shell, notification deep-linking & nav bar
    │   ├── mangrin_shell_scope.dart          # Inherited scope & HomeFilterBridge (filters, tab/queue/notification routes)
    │   └── widgets/
    │       ├── brand_primitives.dart         # InvertedCapsulePainter, SquiggleWavePainter, AnimatedBrandWordmark
    │       ├── mangrin_header.dart           # Inverted-curve collapsing header (morphs per screen)
    │       ├── mangrin_controls.dart         # Shared MangrinPillButton, MangrinSelectChip, SegmentGroup, Card & Badge
    │       ├── mangrin_motion.dart           # MangrinCurves, MangrinPressScale, MangrinEntrance
    │       └── mangrin_floating_nav_bar.dart # Frosted-glass capsule nav bar (supports You PFP)
    ├── home/
    │   ├── home_tab_view.dart                # Home tab orchestrator (synced with UpdateEventsService)
    │   └── widgets/
    │       ├── home_banner_carousel.dart     # Personalized recommendation carousel + opaque '+' Stack button
    │       ├── story_updates_strip.dart      # Squircle Stack updates & news strip + empty/no-new prompts
    │       ├── story_viewer_screen.dart      # Full-screen story viewer (updates + MAL RSS news + standalone news)
    │       ├── rankings_strip.dart           # Netflix-style Top 10 strip
    │       ├── rankings_screen.dart          # Full Top 50 Rankings + morphed header + edge-hold slider
    │       └── expandable_media_section.dart # Inline expandable For You / Famous / New lists
    ├── stack/
    │   ├── stack_tab_view.dart               # Stack tab (secondary category capsule, half-pill filter/sort, +1)
    │   └── widgets/
    │       └── downloads_queue_sheet.dart    # Persisted downloads queue (pause/resume/retry failed/cancel)
    ├── reader/
    │   ├── chapters_screen.dart              # Chapters view synced via ContentActionPill & ContentMenuLauncher
    │   ├── reader_screen.dart                # Gesture-driven reader (vertical & LTR/RTL paged)
    │   └── services/
    │       └── reading_session_launcher.dart # Shared ReaderController builder with offline-first page loading
    ├── you/
    │   ├── you_tab_view.dart                 # You tab (PFP, name, deep search, Accounts, Settings, Data & Security, About)
    │   ├── settings_screen.dart              # Categorised Settings (Appearance, Reading, Feed, Notifications)
    │   ├── data_security_screen.dart         # Binary .mgb Backup/Restore & Password/Biometric lock
    │   ├── about_screen.dart                 # About screen (icon, copyable info, changelog, Mahomi Module)
    │   └── app_lock_screen.dart              # Fallback unlock retry screen
    └── content/
        ├── content_detail_screen.dart        # Full Content View screen (offline-first Read, reading dates)
        ├── media_collection_view.dart        # Reusable List / Cards / Grid renderer
        ├── stack_category_sheet.dart         # Stack category picker modal
        └── widgets/
            ├── content_action_pill.dart      # Shared snapped [Menu | Read] capsule with active download badge
            ├── content_detail_components.dart# PosterAndCoverHero, ContentMorphHeader, SlidingMarqueeTitle, chips/stats
            ├── content_menu_launcher.dart    # Compact pull-up pill menu (Source, Tracking, Downloads, Extras)
            └── sheets/
                ├── content_sheet_shell.dart  # ContentMenuContext, SourceSettingsChanged, frosted sheet shell
                ├── content_source_dialogs.dart# Shared WebView challenge dialog, language picker & load persistence
                ├── content_source_sheet.dart # Strict source selection, language, scanlator & manual search
                ├── content_tracking_sheet.dart# Tracking mode, stack controls, auto/manual reading dates & AniList fetch
                ├── content_downloads_sheet.dart# Verified disk counts, presets, pause/resume/retry/delete & queue link
                └── content_extras_sheet.dart # Re-reads, notes, categories, hide, reader reset & AniList link
```

## Navigation Structure (3-Tab Scope)
1. **Home** — Personalised feeds, news, updates, and Global Search entry point from the header.
2. **Stack** — Unified personal reading tracker & management hub across Manga, Manhwa, Webtoons, and Comics.
3. **You** — Profile (PFP & name), Accounts & Sync (`AniListAuthService` + `TrackingSyncService`), Mahomi (`MahomiService`), Settings, Data & Security (`.mgb` selective backup/restore, lock, permissions, delete all), and About.

## Reading, Sources & Sync (`0.4.2-beta`)
- **Tracking Sync (`TrackingSyncService`):** Saves on-device **Local Tracking** (`status`, `chaptersRead`, `rating`, `rereads`, `startDate`, `endDate`, `notes`, `isHidden`) for every title and syncs to `AniListAuthService` (`SaveMediaListEntry`) only when the title's explicit `anilistTrackingEnabled` toggle is on. Fetches/sends AniList manga custom lists (`Viewer.mediaListOptions.mangaList.customLists`, `MediaList.customLists`, `MediaListCollection.isCustomList`) without clobbering lists during chapter progress updates; `buildSaveMediaListPayload` feeds both the live mutation and the expandable payload preview inside `ContentTrackingSheet`.
- **Shared Selection Chrome (`MangrinSelectionToolbar`):** Borderless matte frosted two-tier long-press toolbar shared across Stack, Chapters, and History screens.
- **Mahomi Sources (`MahomiService` + `lib/data/services/mahomi/`):** Integrates native Dart sources via `mahomi_plugin`, single-file `bundle.json` loading with atomic cache, domain-validated `CookieStore`, WebView challenge handling, and on-device signing key generation (`SourceKeyExtractor.kt` + `source_key_service.dart`). Pinned sources (`sourcePinned` / `strictSource: true`) are strictly honored without silent fallback; Auto manual search queries all sources in parallel while keeping each candidate's `sourceId`.
- **Offline Downloads (`ChapterDownloadService` + `download_models.dart`):** Persists queue state atomically in serialized `queue.json` (restoring interrupted tasks as paused), isolates per-task `pageLoader` and `canonicalKey`, preserves verified offline downloads across source switches via canonical index + legacy folder backfill, and supports pause/resume/retry-failed/cancel-all.
- **Chapters & Reader (`ChaptersScreen`, `ReaderScreen`, `ReaderController`, `ReadingSessionLauncher`):** Reached via pull-up circle-arrow trigger on `ContentDetailScreen` (with Retry on error) or notification deep-links. Both `ContentDetailScreen` and `ChaptersScreen` share `ContentActionPill`, `ContentMenuLauncher`, and `StackContentCache` change notifications so state stays synchronized; `Read` opens downloaded chapters directly from disk offline when available.
- **Notifications & Updates Strip (`ChapterReleaseService`, `UpdateEventsService`, `NotificationService`):** Records chapter release events alongside metadata diff events in `UpdateEventsService` (36h expiry) feeding the Home `Updates & News` squircle strip. Android notifications carry JSON `NotificationRoute` payloads via `MainActivity.kt` / `DownloadForegroundService.kt` (`manga.grin/notification_taps`) to deep-link across App Lock directly to chapters, downloads, updates, stories, news, or the downloads queue.
- **Distributed Permissions (`PermissionControlService`):** Notifications prompt on first Story open and inline in Settings, Install Packages in Extensions, and Storage/Other permissions in Data & Security.
