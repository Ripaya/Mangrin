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
│   ├── repositories/             # LibraryRepository, MetadataRepository, NewsRepository
│   └── sources/                  # AniListSource, MalRssSource, MangrinCustomSource
└── features/
    ├── shell/
    │   ├── mangrin_shell.dart                # 3-tab Home / Stack / You shell, scroll-hiding nav bar & Global Search
    │   └── widgets/
    │       ├── brand_primitives.dart         # InvertedCapsulePainter, SquiggleWavePainter, AnimatedBrandWordmark
    │       ├── mangrin_header.dart           # Inverted-curve collapsing header
    │       └── mangrin_floating_nav_bar.dart # Frosted-glass capsule nav bar
    ├── home/
    │   ├── home_tab_view.dart                # Home tab orchestrator
    │   └── widgets/
    │       ├── home_banner_carousel.dart     # Shuffled recommendation carousel + opaque '+' Stack button
    │       ├── story_updates_strip.dart      # Squircle Stack updates & news strip
    │       ├── story_viewer_screen.dart      # Full-screen story viewer (AniList updates + MAL RSS news)
    │       ├── rankings_strip.dart           # Netflix-style Top 10 strip
    │       ├── rankings_screen.dart          # Full Top 50 Rankings + morphed header + edge-hold slider
    │       └── expandable_media_section.dart # Inline expandable Famous / Best / New lists
    └── content/
        ├── content_detail_screen.dart        # Full Content View screen
        └── stack_category_sheet.dart         # Stack category picker modal
```

## Navigation Structure (3-Tab Scope)
1. **Home** — Personalised feeds, news, updates, and Global Search entry point from the header.
2. **Stack** — Unified personal reading tracker & management hub across Manga, Manhwa, Webtoons, and Comics.
3. **You** — Future account management and app settings.
