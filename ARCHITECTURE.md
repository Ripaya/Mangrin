# ARCHITECTURE.md — Mangrin Technical Architecture

## Design Philosophy
Mangrin `0.0.1-alpha` is built with a clean, modular, dependency-inverted structure inside `lib/` so that external data sources (AniList, MAL RSS) and local storage can evolve independently—especially when we plug in our custom Mangrin personalization service later.

## Directory Layout
```text
lib/
├── main.dart                     # App entrypoint, state bootstrap, theme & shell
├── core/
│   ├── constants/                # App version, API endpoints, default feeds
│   ├── theme/                    # Design tokens & light/dark ThemeData
│   └── utils/                    # HTML cleaner, date formatting, XML helpers
├── data/
│   ├── models/
│   │   ├── tracked_entry.dart    # User library item (status, chapters, format, score, notes)
│   │   ├── media_item.dart       # Normalized metadata model (AniList / Custom / Manual)
│   │   └── news_item.dart        # Normalized news/update entry (MAL RSS / Custom)
│   ├── repositories/
│   │   ├── library_repository.dart   # Local persistence (SharedPreferences JSON)
│   │   ├── metadata_repository.dart  # Abstract interface + aggregated resolver
│   │   └── news_repository.dart      # Abstract interface for news/updates
│   └── sources/
│       ├── anilist_source.dart       # AniList GraphQL client (search, trending, byId)
│       ├── mal_rss_source.dart       # MAL RSS XML parser (news & updates)
│       └── mangrin_custom_source.dart# Future Mangrin backend stub/contract
└── features/
    ├── library/                  # Reading lists, status tabs, quick +1, manual add
    ├── updates/                  # Releasing tracker & recent chapter check-ins
    ├── discover/                 # AniList search, trending & format filtering
    ├── news/                     # MAL RSS news reader & article viewer
    └── shared/                   # Reusable minimal widgets (cover card, status pill, detail sheet)
```

## Key Data Contracts

### 1. Normalized `MediaItem`
Every external source (AniList today, our custom Mangrin service tomorrow, or manual entry for comics/indie webtoons) maps into `MediaItem`:
- `id`: namespaced source ID (e.g., `anilist:105778`, `manual:173448...`)
- `source`: `anilist` | `mangrin_service` | `manual`
- `title`: primary display title
- `subtitle`: native or alternative title
- `format`: `manga` | `manhwa` | `webtoon` | `comic` | `novel`
- `publishingStatus`: `releasing` | `finished` | `hiatus` | `upcoming`
- `totalChapters`: nullable `int`
- `coverUrl`: nullable `String`
- `genres`: `List<String>`
- `averageScore`: nullable `double`
- `nextReleasingNote`: optional release cadence/status string

### 2. Future Custom Service Hook (`MangrinCustomSource`)
`MetadataRepository` takes a list/delegate of sources. When our own service launches, it implements `MetadataSource` and `NewsSource` and slots in as the primary personalized provider while keeping AniList/MAL as fallbacks or enrichment sources—zero UI rewrites required.

### 3. Local Storage (`0.0.1-alpha`)
- No auth, no remote DB dependency.
- `LibraryRepository` persists `List<TrackedEntry>` as JSON in `SharedPreferences` under `mangrin_library_v1`, plus lightweight theme preference (`mangrin_theme_mode`).
- Designed so exporting/importing the full JSON array is trivial in `0.0.2-alpha`.
