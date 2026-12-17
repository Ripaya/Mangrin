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
- [ ] Run Flutter widget test suite on a host/device with `libvk_swiftshader.so` (Termux `flutter_tester` lacks `libvk_swiftshader.so`)
- [x] Trigger Termux install prompt via `termux-open` / `termux-notification`

---

### Next Up: Milestone 2 (`0.0.2-alpha` — Brand UI Polish)
- [ ] Custom Mangrin app icon, splash identity, and typography polish
- [ ] Custom user lists/collections beyond standard reading statuses
- [ ] Library JSON export / import backup
- [ ] Detail sheet enhancements (chapter milestones, reading history log)

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Add dedicated Comic / Western / Indie Webtoon metadata sources
- [ ] Optional sync & personalized update alerts
