# TRACKING_AUDIT.md — Tracking, Chapter Progression, Collection & Reading Bugs

> Audit recorded for upcoming redesign and fixes (current version: `0.3.3-alpha+17`).
> Scope: tracking sync, chapter progression/watermarks, Stack collection state, chapter loading, and reader launch flow.

---

## Summary of Core Problem

The current tracking and reading system splits a single concept ("what has the user read and saved?") across too many overlapping fields, duplicated UI sheets, and uncoordinated async writes:

- **4+ competing progress fields** on `TrackedEntry`: `chaptersRead`, `chapterReadWatermark`, `readChapterKeys`, `unreadChapterKeys`, plus an unused `unreadCount`.
- **2 duplicated reader-launch pipelines** (`ContentDetailScreen` and `ChaptersScreen`) that have already drifted.
- **2 duplicated tracking-edit sheets** (`StackEntrySheet` and `ContentMenuSheet`) that have already drifted.
- **Unawaited, racing writes** to both `LibraryRepository` (single-blob `SharedPreferences` JSON) and AniList GraphQL.

---

## Critical Bugs

### 1. Racing, unawaited `syncReadingProgress` calls lose updates
- **Where:**
  - `lib/features/reader/chapters_screen.dart` (`_openReader` → `onChapterChanged`, ~L1076–L1092)
  - `lib/features/content/content_detail_screen.dart` (`_triggerLoadChapters` → `onChapterChanged`, ~L356–L372)
  - `lib/data/services/tracking_sync_service.dart` (`saveAndSyncEntry`, ~L377–L450)
- **Bug:** Opening/swiping through chapters fires `unawaited(TrackingSyncService.syncReadingProgress(...))`. Each call awaits AniList network requests (`fetchMediaListEntry`, `saveMediaListEntry`).
- **Consequences:**
  - Rapid chapter changes race each other out of order.
  - Concurrent-merge logic in `saveAndSyncEntry` calls `library.entryFor(entry.id)` (returns `null` for non-Stack items) and uses `_setEquals(latest, entry)` for `readChapterKeys` / `unreadChapterKeys`, which silently drops edits from one side whenever both sides changed during an in-flight request.
  - No per-title queue or serialization exists.

### 2. `chaptersRead` vs `chapterReadWatermark` mismatch causes phantom read/unread states
- **Where:**
  - `lib/data/repositories/library_repository.dart` (`incrementChapter`, L323–L357; `ensureState`, L191; `trackMedia`, L225)
  - `lib/features/stack/widgets/stack_entry_sheet.dart` (`_save`, L375–L395)
  - `lib/data/services/tracking_sync_service.dart` (`_reconcileAutoHighest`, L133–L138; `_reconcileRemote`, L161; `syncReadingProgress`, L519–L520)
  - `lib/core/utils/chapter_utils.dart` (`isChapterMarkedRead`, L235)
- **Bugs:**
  - `incrementChapter` updates `chaptersRead` but **never** updates `chapterReadWatermark` or `readChapterKeys`. Because `trackMedia` / `ensureState` initialize `chapterReadWatermark: 0`, `isChapterMarkedRead` falls back to `0` instead of `chaptersRead`, so chapters stay **unread** in `ChaptersScreen`.
  - `StackEntrySheet._save` edits `chaptersRead` **without** updating `chapterReadWatermark` (unlike `ContentMenuSheet._saveTrackingAndExtras`, which does update it at ~L614). Editing Ch 10 → 50 in `StackEntrySheet` leaves Ch 11–50 unread.
  - `TrackingSyncService.syncReadingProgress` initializes a `null` watermark from `existing.chaptersRead`, which can retroactively mark earlier unread chapters as read if the user previously jumped ahead.
  - Remote AniList sync overwrites `chapterReadWatermark` with `remote.chaptersRead`, erasing local out-of-order read history.

### 3. Opening a chapter immediately advances `chaptersRead` & pushes to AniList
- **Where:**
  - `lib/features/reader/reader_controller.dart` (`loadChapter`, L283 & L314)
  - `lib/features/reader/chapters_screen.dart` (L1076–L1092)
  - `lib/features/content/content_detail_screen.dart` (L356–L372)
- **Bug:** `onChapterChanged` fires as soon as chapter page URLs are fetched — before the user reads a single page or even finishes loading the first image.
- **Consequences:**
  - Accidentally tapping Ch 150 while on Ch 5 permanently jumps `chaptersRead` to 150 and syncs `progress: 150` to AniList in Global mode.
  - Local downloaded chapters fire `onChapterChanged` immediately before rendering; remote chapters fire it even if image downloads fail in the UI.

### 4. `advanceChapterReadWatermark` freezes on gaps & misbehaves on decimals
- **Where:** `lib/core/utils/chapter_utils.dart` (`advanceChapterReadWatermark`, L123–L163)
- **Bug:** Uses fixed `watermark + 1.0 + 1e-9` step gating (`if (value > watermark + 1.0 + 1e-9) break;`).
- **Consequences:**
  - Any missing chapter number (e.g., Ch 12 → Ch 14) permanently freezes the watermark at 12.
  - Jumping from Ch 12 → Ch 13 automatically marks decimal chapters (e.g., Ch 12.5) as read even though they were never opened.
  - A single non-contiguous jump of 1.0 (e.g., Ch 0 → Ch 1) advances the watermark over any Ch 0.5/Prologue.

---

## High-Severity Bugs

### 5. Mark Read / Mark Unread semantics are inconsistent across the app
- **Where:**
  - `lib/features/reader/chapters_screen.dart` (`_markChaptersUnread`, L530–L544; `_markChaptersRead`, L491–L493)
- **Bugs:**
  - **Mark Unread** adds keys to `unreadChapterKeys` but never lowers `chaptersRead` or `chapterReadWatermark`. Stack, AniList, and `progressFraction` continue showing the chapter as read.
  - **Mark Read** on a single out-of-order chapter (e.g., Ch 50) raises `chaptersRead` to 50 and pushes `progress: 50` to AniList in Global mode even though `watermark` stays low.

### 6. `saveChapterBinding` silently corrupts authoritative `totalChapters`
- **Where:** `lib/data/repositories/library_repository.dart` (`saveChapterBinding`, L253–L256)
- **Bug:** Every chapter load overwrites `entry.media.totalChapters = confirmedChapterCount` whenever the source count differs from metadata.
- **Consequences:** A scanlator missing 2 chapters or including `.5` extras overwrites AniList's official chapter count, breaking `progressFraction`, `autoCompleteOnFinish`, `incrementChapter` clamping, and Stack unread counts.

### 7. `StackEntrySheet` vs `ContentMenuSheet` drift & destructive removal
- **Where:**
  - `lib/features/stack/widgets/stack_entry_sheet.dart` (`_remove`, L433–L436; `_save`, L375–L395)
  - `lib/features/content/widgets/content_menu_sheet.dart` (`_removeFromStack`, L551–L580)
- **Bugs:**
  - `StackEntrySheet._remove` calls `TrackingSyncService.removeEntry` → `library.removeEntry`, wiping all source bindings, notes, read history, and download references **with no confirmation**.
  - `ContentMenuSheet._removeFromStack` prompts `Keep Settings` vs `Delete All`, creating two totally different removal behaviors.
  - `StackEntrySheet._save` forgets to update `chapterReadWatermark`.

### 8. Stack removal & bulk removal leave orphaned or accidentally deleted data
- **Where:** `lib/data/repositories/library_repository.dart` (`removeEntry`, L359–L364; `removeFromStack`, L368–L401; `bulkRemove`, L508–L516)
- **Bugs:**
  - `removeEntry` removes the JSON record and `StackContentCache`, but does **not** remove downloaded chapter files on disk or `HistoryService` entries.
  - `removeFromStack(keepControlState: true)` checks `hasState`, which omits `chaptersRead > 0` and `chapterReadWatermark > 0`, so numeric-only progress is silently deleted.
  - `bulkRemove` deletes any record in `_entries` matching `mediaIds` without checking `inStack` or cleaning disk downloads.

### 9. Duplicated `ReaderController` wiring & fragile `onContinueWithScanlator`
- **Where:**
  - `lib/features/content/content_detail_screen.dart` (L288–L415)
  - `lib/features/reader/chapters_screen.dart` (L1005–L1130)
- **Bugs:**
  - Reader construction, ascending sort, scanlator continuation, `onChapterChanged`, progress sync, auto-delete, download-ahead, and history logging are copy-pasted in two files and have already drifted (e.g., `scope?.anilistAuth` vs `widget.anilistAuth ?? scope?.anilistAuth`).
  - Both `onContinueWithScanlator` callbacks call `Navigator.of(context).pop()` and then perform async refreshes/re-opens against the caller's `BuildContext`, risking stale state or disposed-context errors.
  - `ReaderController.nextChapter` (`reader_controller.dart`, L366 & L401) writes directly to `library!.upsertControlState(...)`, bypassing any unified binding/sync layer.

---

## Medium-Severity / Logic Bugs

### 10. Default untracked category (`Pile`) bypasses tracking rules inconsistently
- **Where:**
  - `lib/data/services/tracking_sync_service.dart` (`isInDefaultUntrackedCategory`, L34–L44; `saveAndSyncEntry`, L240–L244)
  - `lib/features/content/stack_category_sheet.dart` (`_addToDefaultCategory`, L96–L123; `_toggleCustomCategory`, L200–L210)
- **Bugs:**
  - Saving a `Pile` entry returns early from `saveAndSyncEntry`, skipping `_applyAutoComplete` and concurrent-write merging.
  - `_addToDefaultCategory` skips `HistoryService.recordTracked`.
  - `_toggleCustomCategory` silently tracks an untracked title as `ReadingStatus.reading` (whereas Quick Add uses `planToRead`).

### 11. `StackTabView._unreadCount` ignores actual chapter read state
- **Where:** `lib/features/stack/stack_tab_view.dart` (`_unreadCount`, L205–L212)
- **Bug:** Uses `e.unreadCount` (which is never populated anywhere in `lib/`) and otherwise falls back to `(total - e.chaptersRead).round()`, ignoring `chapterReadWatermark`, `readChapterKeys`, and `unreadChapterKeys`.

### 12. Unparseable chapters sort as `0`
- **Where:**
  - `lib/features/reader/chapters_screen.dart` (`_canonicalAscendingChapters`, L437–L444)
  - `lib/features/content/content_detail_screen.dart` (L288–L292)
- **Bug:** `parseEpisodeNumber(...) ?? 0` places unparseable chapters (extras, prologues, specials) before Chapter 1 with unstable ordering.

### 13. `ChapterReleaseService` notifies on stale isolated tracker statuses
- **Where:** `lib/data/services/chapter_release_service.dart` (`_matchesStatus`, L410–L427)
- **Bug:** Checks `entry.trackerStates.values` in addition to `entry.status`. Moving a title to `Completed` or `Dropped` locally keeps firing chapter alerts if an isolated Specific-mode AniList state is still `Reading`.

### 14. `chapterKey` is tied to mutable URLs
- **Where:** `lib/core/utils/chapter_utils.dart` (`chapterKey`, L68–L69)
- **Bug:** `episode.url ?? episode.name ?? episode.episodeNumber`. Any mirror/domain rotation or query parameter change invalidates stored `readChapterKeys`, `unreadChapterKeys`, `bookmarkedChapterKeys`, and `downloadedChapterKeys` for non-numeric or duplicate-number chapters.

### 15. `SharedPreferences` full-library write amplification
- **Where:**
  - `lib/data/repositories/library_repository.dart` (`_persistLibrary`, L649–L652)
  - `lib/data/services/anilist_auth_service.dart` (`importFromAniList`, L491–L518)
- **Bug:** Every mutation serializes the entire `_entries` list (including full `MediaItem` synopsis, tags, staff, external links, and chapter key sets) into one `SharedPreferences` string with no batching or debounce. Importing 200 entries from AniList triggers ~400 full JSON writes (calling `trackMedia` then `upsertEntry` per item).

---

## Suggested Direction for Redesign
1. **Single source of truth for progress:** Separate *source chapter list state* (read/unread per canonical chapter identity) from *user tracker state* (status, numeric progress, rating, dates) with explicit, one-way rules for how they sync.
2. **One `ReadingSessionLauncher` / coordinator:** Replace duplicated `ReaderController` wiring in `ContentDetailScreen` and `ChaptersScreen`.
3. **One entry-management sheet:** Merge `StackEntrySheet` and `ContentMenuSheet` so add/edit/remove behavior is identical everywhere.
4. **Threshold-based "mark as read":** Only advance progress / sync after reading past a page/scroll threshold (or explicit action), never on chapter open.
5. **Serialized per-title sync queue & separate metadata storage:** Stop overwriting `media.totalChapters` with scanlator counts, stop writing the full library JSON on every keystroke/import item, and serialize AniList updates per media ID.
