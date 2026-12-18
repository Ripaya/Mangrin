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
- [x] Build inverted-curve collapsing `MangrinSliverHeader` + scroll-hiding frosted capsule `MangrinFloatingNavBar` (`Home`, `Stack`, `You` with PFP icon replacement)
- [x] Build **Home** tab:
  - [x] Shuffled Recommendation Banner Carousel (`+` opaque Stack category & custom-category picker, `"Show more"` description popup, tap -> `ContentDetailScreen`)
  - [x] `Updates & News` Story Squircle Strip (always visible with `"You have nothing in your stack"` / `"No new Updates or News to check"` prompts; 36h update & 50h news auto-expiration) + Full Story Viewer
  - [x] Netflix-style `Top 10` horizontal strip + Full Top 50 `RankingsScreen` (morphed `Rankings` header, in-ranking search, Top 3 showcase carousel, `#4`–`#50` list, edge-hold quick-jump slider)
  - [x] Expandable inline exposure lists (`Famous`, `Best`, `New`)
- [x] Build **Stack** tab (`StackTabView`, status & custom category pills, format filters, `+1` chapter bump, `StackEntrySheet`, `StackManualAddSheet`)
- [x] Build **You** tab (`YouTabView` with morphed `You` header, local PFP & display name, `Accounts` & `About` placeholders):
  - [x] **Settings** screen (morphed `Settings` header, in-screen search, categorised System/Dark/Light theme & reading/feed controls without extra descriptive text)
  - [x] **Data & Security** screen (morphed `Data & Security` header, in-screen search, `.mgb` binary Backup & Restore, `Use password to Unlock`, `Use biometrics to Unlock`, and `AppLockScreen` fallback)
- [x] Remove legacy `0.0.1-alpha` prototype UI files and bump version to `0.0.2-alpha+2`

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service & Accounts)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Enable **Accounts** & **About** screens
- [ ] Custom dynamic ranking algorithm replacing temporary AniList Top 50 fetch
