# PROGRESS.md — Project Plan & Status

## Current Version: `0.3.2-alpha` • App ID: `manga.grin`

### Milestone 1: Foundation & Working Data Core (`0.0.1-alpha`)
- [x] Define multi-file management structure (`AGENTS.md`, `IDEA.md`, `PROGRESS.md`, `ARCHITECTURE.md`, `DESIGN_SYSTEM.md`, `BRANDING.md`)
- [x] Configure Termux local Flutter + Android SDK/NDK/CMake build pipeline + `swiftshader` (`flutter test`) + `librsvg`
- [x] Initialize Git repository and Flutter project (`com.mangrin.mangrin`)
- [x] Implement Local Library Store (`SharedPreferences` JSON persistence, status tracking, notes, score, format & custom tags)
- [x] Implement AniList GraphQL client (`AniListSource`) & MAL RSS parser (`MalRssSource`)

---

### Milestone 2: Brand Identity & Complete 3-Tab UI (`0.0.2-alpha`)
- [x] Lock official Mangrin brand identity (`BRANDING.md`): `#E00001` primary, `#BED050` secondary, `#98938B` tertiary/silhouette, `#FFFFFF` / `#000000` light/dark backgrounds
- [x] Design ~30° tilted anime smile icon + matching editorial light/dark banners (`assets/branding/`) and dynamic Android adaptive launcher icon
- [x] Define UI scope & semantic `MangrinColors` token system + bundled **Nunito** font (`assets/fonts/`)
- [x] Persistent disk-cached `MetadataRepository` & `NewsRepository` + `IndexedStack` shell preservation
- [x] Expandable header search (`HeaderSearchController`) with Filter & Sort chips
- [x] Static-width floating frosted capsule `MangrinFloatingNavBar` (`Home`, `Stack`, `You` with PFP icon replacement)
- [x] **Home**, **Stack**, and **You** (`Settings`, `Data & Security`, `About`)

---

### Milestone 3: Accounts, AniList Sync & Content View (`0.0.3-alpha`)
- [x] `RequestEngine` rate-limited HTTP queue + AniList metadata diff updates (`MediaUpdateEvent.diff`) + seen-story discoloration
- [x] Redesigned `ContentDetailScreen` with morphing marquee header, dominant-color poster, and snapped-in-two `[+/Edit | Read]` pill
- [x] **Accounts** & **AniList Account** (`flutter_web_auth_2` OAuth via `mangrin://auth/anilist`, Client ID `60588`, Viewer hero, service settings, import, `days:hrs:min` timer, logout)
- [x] Selective binary `.mgb` backup/restore and `Delete All Data`

---

### Milestone 4: Global/Specific Tracking, Extensions, Chapters & Reader (`0.0.4-alpha`)
- [x] `Global Tracking` (`Auto-Update (Highest)` / `Priority Update`) & `Specific Tracking` (isolated per-service panels, exception auto-shift to Global, `TrackingSyncService` with AniList `SaveMediaListEntry`)
- [x] Extended `TrackedEntry` (`startDate`, `endDate`, `rereads`, `isHidden`, `sourceExtensionId`, `trackerStates`) + Hidden Content management in `AccountsScreen`
- [x] AniList `GenreCollection` & `MediaTagCollection` multi-select filters + clickable Genre/Tag redirects from Content View to Home Search
- [x] Larger Content View banner/cover with natural `ShaderMask` dissolve, larger Home Top 10 & Rankings #1–#3, `2`/`3`/`4` Grid column presets, circular PFP `FittedBox` fit, and keyboard-locked nav bar
- [x] **Extensions** screen (`MihonExtensionService.shared` via `DartotsuExtensionBridge`): Repo Store, Extension List (WebView check, sub-extensions, disable/default/delete), per-format benchmark, uptime check, and DoH/privacy toggles
- [x] **ChaptersScreen** (pull-up circle-arrow trigger from Content View with Retry on failure, filters/sort, 3-dot chapter actions, long-press mass toolbar) & gesture-driven **ReaderScreen**
- [x] Distributed permission prompts: Notifications on first Story open and inline in Settings, Install Packages in Extensions, Storage/Others in Data & Security
- [x] Mahomi chapter-release notifications: Settings Notification controls (enable, status chips, cadence, Wi-Fi-only, permission action, manual Check now), persisted baselines/dedupe, foreground/lifecycle checks, and `mangrin_chapters` Android channel
- [x] Resilient networking: classified friendly errors and bounded retry/backoff for reader pages, downloads, metadata, and Mahomi requests
- [x] Cross-source chapter progress sync (watermarks, status, downloads, bindings)
- [x] `Read till here` chapter action (3-dot menu + selection toolbar)
- [x] Content/chapter/page caching with stale-while-revalidate instant opens
- [x] Multi-chapter reader byte cache (LRU bounded by chapters/bytes) with next-chapter prefetch
- [x] Mahomi bundle refresh single-flight; automatic one-shot retry after signing key rotation
- [x] WebView credential capture: Set-Cookie parsing (Domain/Expires/Max-Age), per-host cookie sync, persisted WebView user-agent override

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service & Accounts)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Enable **Accounts**, feedback, & error reporting
- [ ] Custom dynamic ranking algorithm replacing temporary AniList Top 50 fetch
