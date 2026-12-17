# PROGRESS.md — Project Plan & Status

## Current Version: `0.0.1-alpha` (`0.0.1-alpha+1`)

### Milestone 1: Foundation & Working Data Core (`0.0.1-alpha`)
- [x] Define multi-file management structure (`AGENTS.md`, `IDEA.md`, `PROGRESS.md`, `ARCHITECTURE.md`, `DESIGN_SYSTEM.md`, `BRANDING.md`)
- [x] Configure Termux local Flutter + Android SDK/NDK/CMake build pipeline + `swiftshader` (`flutter test`) + `librsvg`
- [x] Initialize Git repository and Flutter project (`com.mangrin.mangrin`)
- [x] Implement Local Library Store (`SharedPreferences` JSON persistence, status tracking, `+1` chapter increment, notes, score, format & custom tags)
- [x] Implement AniList GraphQL client (`AniListSource`) & MAL RSS parser (`MalRssSource`) behind repository abstractions

---

### Milestone 2: Brand Identity & Sleek Curved UI Shell (`0.0.2-alpha`)
- [x] Lock official Mangrin brand identity (`BRANDING.md`): `#E00001` primary, `#BED050` secondary, `#98938B` tertiary/silhouette, `#FFFFFF` / `#000000` light/dark backgrounds
- [x] Design ~30° tilted anime smile icon + matching editorial light/dark banners (`assets/branding/`) and dynamic Android adaptive launcher icon
- [x] Define UI scope & semantic `MangrinColors` token system (`primary`, `secondary`, `tertiary`, `background`, `onBackground`) + bundled **Nunito** font (`assets/fonts/`)
- [x] Build inverted-curve collapsing `MangrinSliverHeader` (animated `mangrin` Nunito wordmark with squiggling `#BED050` underline under `grin` + sleek circular Global Search button; collapses fully on scroll)
- [x] Build floating frosted-glass capsule `MangrinFloatingNavBar` for the 3 tabs (`Home`, `Stack`, `You`) with smooth icon-to-label morphing on the active tab
- [ ] Design & wire **Home** tab interior (personalised feeds, MAL RSS news, updates, Universal Search integration)
- [ ] Design & wire **Stack** tab interior (tracked manga/manhwa/webtoons/comics management, lists, quick progress)
- [ ] Design & wire **You** tab interior (settings, theme toggle, JSON backup/export, future account management)

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Add dedicated Comic / Western / Indie Webtoon metadata sources
- [ ] Optional sync & personalized update alerts
