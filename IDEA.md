# IDEA.md — Core Vision for Mangrin

## The Core Idea
**Mangrin** is a minimal, fast, distraction-free reading tracker and update companion for sequential art across formats:
- **Manga** (Japanese)
- **Manhwa** (Korean)
- **Manhua / Webtoons** (Vertical scroll & serialized)
- **Comics & Graphic Novels** (Western & Indie)

Most existing trackers are either cluttered, anime-first with manga bolted on, or locked tightly to a single account ecosystem. Mangrin starts from a quiet editorial aesthetic: crisp typography, instant chapter `+1` tracking, clean personal lists, and live industry/release news.

## Phased Evolution Strategy
1. **Phase 1 — Style & Working Foundation (`0.0.1-alpha`)**
   - Establish a clean, minimal, readable UI style (light "Ink & Paper" and dark "Obsidian Ink" themes).
   - No accounts, no login walls, no auth complexity.
   - Local-first library with Reading Statuses (`Reading`, `Plan to Read`, `Completed`, `On Hold`, `Dropped`), chapter progress, personal notes/scores, and custom format tags (`Manga`, `Manhwa`, `Webtoon`, `Comic`).
   - Live metadata search & discovery powered by **AniList GraphQL**.
   - Live news & update feeds powered by **MAL RSS**.

2. **Phase 2 — Brand UI & Personalization Identity (`0.0.2-alpha` - `0.1.0`)**
   - Refine Mangrin's signature brand identity (custom iconography, editorial cover grids, subtle motion transitions, reading streaks/stats).
   - Introduce custom reading lists/collections, release-day reminders, and export/import (JSON backup).

3. **Phase 3 — Custom Mangrin Service (`0.2.0+`)**
   - Introduce our own Mangrin backend/personalization service alongside AniList & MAL RSS.
   - Cross-source normalization (covering comics & indie webtoons that AniList/MAL miss).
   - Personalized recommendations, update notifications, and optional account sync.
