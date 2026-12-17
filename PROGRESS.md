# PROGRESS.md — Project Plan & Status

## Current Version: `0.0.1-alpha` (`0.0.1-alpha+1`)

### Milestone 1: Foundation & Working Alpha (`0.0.1-alpha`)
- [x] Define multi-file management structure (`AGENTS.md`, `IDEA.md`, `PROGRESS.md`, `ARCHITECTURE.md`, `DESIGN_SYSTEM.md`)
- [x] Configure Termux local Flutter + Android SDK/NDK/CMake build pipeline
- [x] Initialize Git repository and Flutter project (`com.mangrin.mangrin`)
- [x] Implement Minimal Editorial Design System (Light "Warm Paper" & Dark "Obsidian Ink" themes)
- [x] Implement Local Library Store (`SharedPreferences` JSON persistence, status tracking, `+1` chapter increment, notes, score, format & custom tags)
- [x] Implement AniList GraphQL client (search manga/manhwa/webtoons/novels, trending, media preview)
- [x] Implement MAL RSS parser (`news.xml` + `featured.xml`, double-encoded HTML entity cleanup, category classification)
- [x] Build 4 core minimal screens:
  1. **Library** (status & format/tag filter pills, search, quick `+1` chapter button, manual custom title entry for comics/webtoons)
  2. **Updates** (ongoing/releasing titles tracker + quick chapter bump + recent activity)
  3. **Discover** (AniList search & trending + manual comic/webtoon entry)
  4. **News** (MAL RSS reader with clean article preview & external link launch)
- [x] Verify static analysis (`flutter analyze` — 0 issues) and compile release APK locally (`build/app/outputs/flutter-apk/app-release.apk`)
- [x] Run full Flutter test suite (`flutter test` — 7/7 tests passing natively on Termux after installing `swiftshader`)
- [x] Trigger Termux install prompt via `termux-open` / `termux-notification`

---

### Milestone 2: Brand Identity & Brand UI (`0.0.2-alpha`)
- [x] Lock official Mangrin brand identity (`BRANDING.md`): `#E00001` primary, `#BED050` secondary, `#98938B` silhouette touches, `#FFFFFF` / `#000000` light/dark backgrounds
- [x] Design ~30° tilted anime smile icon (safe-zone sized for Android adaptive masks) + matching editorial light/dark banners (`assets/branding/`)
- [x] Configure dynamic light/dark Android adaptive launcher icon (`res/values/colors.xml`, `res/values-night/colors.xml`, `drawable/ic_launcher_foreground.xml`, `mipmap-anydpi-v26/`)
- [ ] Apply brand color palette (`#E00001`, `#BED050`, `#98938B`, `#FFFFFF`, `#000000`) and banner into the Flutter app UI (`MangrinTheme` & screens)
- [ ] Custom user lists/collections beyond standard reading statuses
- [ ] Library JSON export / import backup
- [ ] Detail sheet enhancements (chapter milestones, reading history log)

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Add dedicated Comic / Western / Indie Webtoon metadata sources
- [ ] Optional sync & personalized update alerts
