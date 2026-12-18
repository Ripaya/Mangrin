# PROGRESS.md — Project Plan & Status

## Current Version: `0.0.2-alpha` (`0.0.2-alpha+2`)

### Milestone 1: Foundation & Working Data Core (`0.0.1-alpha`)
- [x] Define multi-file management structure (`AGENTS.md`, `IDEA.md`, `PROGRESS.md`, `ARCHITECTURE.md`, `DESIGN_SYSTEM.md`, `BRANDING.md`)
- [x] Configure Termux local Flutter + Android SDK/NDK/CMake build pipeline + `swiftshader` (`flutter test`) + `librsvg`
- [x] Initialize Git repository and Flutter project (`com.mangrin.mangrin`)
- [x] Implement Local Library Store (`SharedPreferences` JSON persistence, status tracking, `+1` chapter increment, notes, score, format & custom tags)
- [x] Implement AniList GraphQL client (`AniListSource` with `bannerImage`, Top 50, & sorted feeds) & MAL RSS parser (`MalRssSource`)

---

### Milestone 2: Brand Identity & Complete 3-Tab UI (`0.0.2-alpha`)
- [x] Lock official Mangrin brand identity (`BRANDING.md`): `#E00001` primary, `#BED050` secondary, `#98938B` tertiary/silhouette, `#FFFFFF` / `#000000` light/dark backgrounds
- [x] Design ~30° tilted anime smile icon + matching editorial light/dark banners (`assets/branding/`) and dynamic Android adaptive launcher icon
- [x] Define UI scope & semantic `MangrinColors` token system (`primary`, `secondary`, `tertiary`, `background`, `onBackground`) + bundled **Nunito** font (`assets/fonts/`)
- [x] Persistent disk-cached `MetadataRepository` & `NewsRepository` + `IndexedStack` shell preservation for smooth offline/tab transitions
- [x] Expandable header search (`HeaderSearchController`) with opaque background-color search button, arrow submit, Filter & Sort chips, and preserved active state across collapse
- [x] Static-width floating frosted capsule `MangrinFloatingNavBar` (`Home`, `Stack`, `You` with PFP icon replacement)
- [x] **Home** tab (`HomeBannerCarousel`, `Updates & News` squircle strip with 36h/50h expiry, `Top 10` & Top 50 `RankingsScreen`, layout-aware `Famous`/`Best`/`New`)
- [x] **Stack** tab (morphed `Stack` header, fixed `secondary` category capsule, delicate auto-shifting half-pill Filter/Sort dropdown, layout-aware entries, no add button)
- [x] **You** tab (morphed `You` header, deep search across You/Settings/Data & Security/About, local PFP & name, `Accounts` disabled):
  - [x] **Settings** screen (morphed `Settings` header, `Theme`, `Preferred format` List/Cards/Grid, reading & feed toggles)
  - [x] **Data & Security** screen (morphed `Data & Security` header, binary `.mgb` Backup & Restore, `Use password to Unlock`, `Use biometrics to Unlock`, `AppLockScreen` fallback)
  - [x] **About** screen (morphed `About` header, app icon, long-press-to-copy fields, changelog, developer `Ripaya` & GitHub info)
- [x] Top-edge frosted blur transition on `ContentDetailScreen`

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service & Accounts)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Enable **Accounts**, feedback, & error reporting
- [ ] Custom dynamic ranking algorithm replacing temporary AniList Top 50 fetch
