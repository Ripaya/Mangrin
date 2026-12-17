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
    │   ├── mangrin_shell.dart                # 3-tab Home / Stack / You shell + Global Search sheet
    │   └── widgets/
    │       ├── mangrin_header.dart           # Inverted-curve collapsing header + animated wordmark
    │       └── mangrin_floating_nav_bar.dart # Frosted-glass capsule nav bar
    └── (legacy alpha prototype screens retained cleanly during UI rebuild)
```

## Navigation Structure (3-Tab Scope)
1. **Home** — Personalised feeds, news, updates, and Global Search entry point from the header.
2. **Stack** — Unified personal reading tracker & management hub across Manga, Manhwa, Webtoons, and Comics.
3. **You** — Future account management and app settings.
