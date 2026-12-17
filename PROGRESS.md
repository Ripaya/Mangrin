# PROGRESS.md — Project Plan & Status

## Current Version: `0.0.1-alpha`

### Milestone 1: Foundation & Working Alpha (`0.0.1-alpha`)
- [x] Define multi-file management structure (`AGENTS.md`, `IDEA.md`, `PROGRESS.md`, `ARCHITECTURE.md`, `DESIGN_SYSTEM.md`)
- [ ] Configure Termux local Flutter + Android SDK build pipeline
- [ ] Initialize Git repository and Flutter project (`com.mangrin.app`)
- [ ] Implement Minimal Editorial Design System (Light & Dark themes)
- [ ] Implement Local Library Store (status tracking, `+1` chapter increment, notes, score, format tags)
- [ ] Implement AniList GraphQL client (search manga/manhwa/webtoons, trending/releasing, media detail)
- [ ] Implement MAL RSS parser (news feed + recent manga updates, clean HTML stripping)
- [ ] Build 4 core minimal screens:
  1. **Library** (status filter chips, search, quick `+1` chapter button, manual/custom add for comics/webtoons)
  2. **Updates / Feed** (releasing titles tracker + quick chapter bump)
  3. **Discover** (AniList search & trending across Manga / Manhwa / One-shot / Novel)
  4. **News** (MAL RSS reader with clean article preview & external link launch)
- [ ] Write unit tests for models, RSS parser, and local repository
- [ ] Compile Android APK locally on Termux and send Termux install prompt

---

### Next Up: Milestone 2 (`0.0.2-alpha` — Brand UI Polish)
- [ ] Custom Mangrin app icon, splash identity, and typography polish
- [ ] Custom user lists/collections beyond standard reading statuses
- [ ] Library JSON export / import backup
- [ ] Detail sheet enhancements (chapter milestones, reading history log)

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter
- [ ] Add dedicated Comic / Western / Indie Webtoon metadata sources
- [ ] Optional sync & personalized update alerts
