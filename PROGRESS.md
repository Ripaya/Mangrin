# PROGRESS.md — Project Plan & Status

## Current Version: `0.0.1-alpha` (`0.0.1-alpha+1`)

### Milestone 1: Foundation & Working Data Core (`0.0.1-alpha`)
- [x] Define multi-file management structure (`AGENTS.md`, `IDEA.md`, `PROGRESS.md`, `ARCHITECTURE.md`, `DESIGN_SYSTEM.md`, `BRANDING.md`)
- [x] Configure Termux local Flutter + Android SDK/NDK/CMake build pipeline + `swiftshader` (`flutter test`) + `librsvg`
- [x] Initialize Git repository and Flutter project (`com.mangrin.mangrin`)
- [x] Implement Local Library Store (`SharedPreferences` JSON persistence, status tracking, `+1` chapter increment, notes, score, format & custom tags)
- [x] Implement AniList GraphQL client (`AniListSource` with `bannerImage`, Top 50, & sorted feeds) & MAL RSS parser (`MalRssSource`)

---

### Milestone 2: Brand Identity & Sleek Curved UI (`0.0.2-alpha`)
- [x] Lock official Mangrin brand identity (`BRANDING.md`): `#E00001` primary, `#BED050` secondary, `#98938B` tertiary/silhouette, `#FFFFFF` / `#000000` light/dark backgrounds
- [x] Design ~30° tilted anime smile icon + matching editorial light/dark banners (`assets/branding/`) and dynamic Android adaptive launcher icon
- [x] Define UI scope & semantic `MangrinColors` token system (`primary`, `secondary`, `tertiary`, `background`, `onBackground`) + bundled **Nunito** font (`assets/fonts/`)
- [x] Build inverted-curve collapsing `MangrinSliverHeader` + scroll-hiding frosted capsule `MangrinFloatingNavBar` (`Home`, `Stack`, `You`)
- [x] Build **Home** tab:
  - [x] Shuffled Recommendation Banner Carousel (banner/cover fallback, rating/status/chapters, "Show more" description popup, top-right opaque `+` Stack category picker, tap -> `ContentDetailScreen`)
  - [x] Instagram-Story-Style Updates & News Squircle Strip (ranked by activity count) + Full Story Viewer (inverted-curve `tertiary` top bar, `onBackground`/`primary` progress bars, squiggling `secondary` underline on MAL RSS news panels, blurred banner background, AniList updates first then MAL RSS news)
  - [x] Netflix-style Top 10 horizontal strip + Full Top 50 `RankingsScreen` (header morphing to `Rankings`, in-ranking search, Top 3 showcase carousel, `#4`–`#50` list, invisible edge-hold quick-jump slider on both sides)
  - [x] Expandable inline exposure lists (`Famous`, `Best`, `New`) with `"Show more"` downward expansion
- [ ] Design & wire **Stack** tab interior (tracked manga/manhwa/webtoons/comics management, categories, quick progress)
- [ ] Design & wire **You** tab interior (settings, theme toggle, JSON backup/export, future account management)

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Custom dynamic ranking algorithm replacing temporary AniList Top 50 fetch
- [ ] Custom Stack category creation/management & personalized update alerts
