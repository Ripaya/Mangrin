# PROGRESS.md — Project Plan & Status

## Current Version: `0.4.2-beta+26` • App ID: `manga.grin`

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
- [x] Release signing, version & stability pass (`0.3.2-alpha+16`): Gradle release signing wired to `android/key.properties` (+ `minimize_apk.sh` release signing & `zipalign`), PKCS12 `keyPassword` fix, `CookieStore` domain-validated expiry/pruning & `_CookieAwareTransport` full `Set-Cookie` parsing, Mahomi bundle origin cache invalidation & WebView solved check, `advanceChapterReadWatermark` unread guard, `MalRssSource` UTF-8 + dedupe, CBZ isolate encoding & orphaned `.part` cleanup, `TrackingSyncService` set equality merge, silent `updateMediaMetadata` preventing duplicate 36h diff alerts, Reader focal double-tap zoom across paged/continuous modes + pan-safe paging + custom cover persistence, Chapters progress bar/empty state/scanlator continuation fix, Reader jump sheet search & auto-scroll, You reading stats row, Settings `Download ahead` control, dark-mode `onSecondary`/`secondaryInk` contrast fixes, and carousel parallax/micro-animations
- [x] On-device source signing key generation: native isolated Android WebView extractor (`SourceKeyExtractor.kt` + `com.mangrin/source_keys` channel), Dart `MangafireKeyExtractor`, atomic `FileSourceKeyStore` with `.bak` recovery, `SelfHealingSourceKeyProvider` blending local vs bundle keys (preferring fresher timestamps, auto-creating keys on missing/rotated keys with bundle fallback), `MahomiScreen` key status + manual regenerate button, and `DataSecurityScreen` cleanup on Delete All Data
- [x] Reliability, offline-first downloads, notifications & refactor pass (`0.3.3-alpha+17`):
  - Strict source pinning (`sourcePinned` / `strictSource: true`) and parallel all-source manual search (`searchAllSources`) without silent fallback; fixed `FanfoxAdapterClient` missing HTTP status checks and split-page fallback skipping page 1
  - Hardened `ChapterDownloadService` with serialized `queue.json` persistence/restore, per-task `pageLoader`/`canonicalKey`/`sourceId`, retry-failed/cancel-all controls, legacy folder backfill, and cross-source canonical preservation; offline-first `Read` launches straight from disk
  - Auto-set and AniList-backfill reading `startDate`/`endDate` across `LibraryRepository`, `TrackingSyncService`, `AniListAuthService`, and clickable Started/Finished stat boxes on `ContentDetailScreen`
  - Android notification deep-linking (`MainActivity.kt`, `DownloadForegroundService.kt`, `NotificationRoute`, `manga.grin/notification_taps`) queued across App Lock, plus shared `UpdateEventsService` syncing chapter releases and news with the Home `Updates & News` squircle strip
  - Replaced monolithic `content_menu_sheet.dart` and orphaned `stack_entry_sheet.dart` with shared `ContentActionPill`, compact pull-up pill `ContentMenuLauncher`, and focused `widgets/sheets/*` popups synced via `StackContentCache` change notifications
  - Extracted `lib/data/services/mahomi/` submodules, `download_models.dart`, `content_source_dialogs.dart`, and `content_detail_components.dart`; polished motion curves (`MangrinMotion`) and press/tab animations

- [x] File-size modularization & release build (`0.3.4-alpha+18`): split the 10 largest files (`mahomi_service.dart`, `chapters_screen.dart`, `reader_screen.dart`, `content_detail_screen.dart`, `settings_screen.dart`, `chapter_download_service.dart`, `app_preferences_repository.dart`, `stack_tab_view.dart`, `source_key_service.dart`, `media_collection_view.dart`) into cohesive submodules and `part` files so every Dart file stays under 1,000 lines; bumped version to `0.3.4-alpha+18` and compiled release APK

- [x] UI consistency, contrast, symmetrical icon & minimal APK pass (`0.3.5-alpha+19`):
  - Replaced modal pill menu sheet with staggered expanding capsule buttons (`Source`, `Tracking`, `Downloads`, `Extras`) anchored straight to the Menu button beside `Read` (auto-expands upward/downward)
  - Upgraded `MangrinColors` & `MangrinTheme` with `surfaceControl`, `borderSubtle`, `primaryTint`/`primaryInk`, `secondaryTint`/`secondaryInk`, sharper `mutedInk`, and full Material 3 component themes (`chipTheme`, `switchTheme`, `checkboxTheme`, `radioTheme`, buttons, dialogs, sheets, popups)
  - Introduced shared `mangrin_controls.dart` (`MangrinPillButton`, `MangrinSelectChip`, `MangrinSegmentGroup`, `MangrinSectionCard`, `MangrinSectionHeader`, `MangrinSheetHandle`, `MangrinBadge`) and adopted them across Settings, Accounts, Stack, Chapters, Reader Settings, Mahomi, Content sheets, Downloads Queue, and About
  - Redesigned app icon, adaptive icon, monochrome icon, `24dp` notification icon, and banners around a single mathematically symmetrical Manga-M Grin Crest (removed tilt, echo shadow, stray dot, and mismatched wink)
  - Fixed chapter count provenance (`b8dab8c`) so source-extracted totals update and yield cleanly to AniList
  - Enabled R8 (`isMinifyEnabled`), `isShrinkResources`, `useLegacyPackaging` compressed `.so`, `--split-debug-info`, compact in-app icons, and level-9 ZIP repack for minimal APK size

- [x] M-heart face icon, trailer accuracy/40%-pause, squiggle progress, page-level tracker & consent pass (`0.3.6-alpha+20`):
  - Redesigned app, monochrome, `24dp` notification, mipmap, and banner icons around Concept 4 (symmetrical crimson M-heart mask with hidden `"M"` brow, happy crescent eyes, and chartreuse grin)
  - Fixed `TrailerService` matching (desktop Chrome UA, expanded official publisher list, stop-word filtering, synonym-aware scoring, format-aware queries, noise rejection, v2 cache key, session-only misses) and added `setPaused` WebView control pausing trailers whenever `>40%` clipped off-screen (`visibleFraction < 0.60`) or backgrounded
  - Added `MangrinSquiggleProgressBar` (animated sinusoidal fill with glow + progress head dot) statically beneath the Read pill in Chapters View and across Content View & Stack cards
  - Removed Downloads Queue button from Chapters View header and upgraded Chapters View to the hybrid inline+floating `[Menu | Read]` pill at the top
  - Added page-level reading tracker (`lastPage*` fields on `TrackedEntry`, `savedPageForChapter`, `saveReadingPageProgress`, debounced saves, exact page resume across local/remote and continuous/paged modes, and automatic reset when source/language/scanlator/match changes)
  - Enforced explicit user consent with stated reasons before auto-switching bound sources (`showSourceSwitchConsentDialog`), languages (`showMahomiLanguagePickerSheet`), or scanlators (`showScanlatorLimitDialog`), including cached direct-Read launch
  - Removed `"App background"` and `"Default format"` settings (plus unused `_BackgroundSwatchButton` and deep-search entry) and upgraded remaining muted labels/icons to `colors.mutedInk` / `colors.primaryInk`

- [x] Manga Panels icon, full UI glitch/anomaly pass & reconstructed Reader Settings (`0.3.7-alpha+21`):
  - Shipped minimal **Manga Panels** app icon (3 rounded panels with slanted gutter) across adaptive XMLs, `24dp` notification icon, mipmaps, SVG/PNG brand assets, banners, and `BRANDING.md`
  - Reconstructed `ReaderSettingsSheet` using shared `MangrinSegmentGroup`, `MangrinSectionCard`, `MangrinSelectChip`, and `MangrinSheetHandle`; removed 9 unimplemented no-op toggles while preserving model fields for backwards-compatible JSON deserialization
  - Added live `Reset`, `Series`/`Global` badge, `Custom` tint swatch picker, `Overscroll Pull Distance` (`56–160 px`) and `E-Ink Flash Duration` (`40–400 ms`) sliders, contextual visibility for mode/feature-gated controls, immediate revert when turning off per-series override, and true alternating White & Black E-Ink flash
  - Fixed app-wide UI glitches across theme, controls, shell, You, Home, Content, Reader, Chapters, Stack, History, and `TrailerWebViewFactory.kt`: invisible `activeThumbColor` switches, transparent modal sheets, dark-mode contrast tokens, occluded `InkWell` ripples, `ImageStream`/controller/timer leaks, `Visibility(maintainState: true)` behind `AppLockScreen`, inline/floating Chapters Filter/Sort layout, light-mode reader canvas contrast, accurate tap-zone guide, narrow-screen toolbar/queue overflows, and `PopScope` selection dismissal

- [x] Carousel crash fix, full on-device personalization & liquid-glass UI (`0.3.8-alpha+22`):
  - Fixed Home banner carousel drag crash (`_applyCarouselTransform` subtree teardown mid-gesture) and added `!mounted` guard to `MangrinPressScale._setPressed`
  - Added smooth scroll-anchored inline expansion/collapse in `ExpandableMediaSection` (no blank void, overscroll bounce, or `Opacity` threshold flicker) and `AnimatedCrossFade` synopsis transition in `ContentDetailScreen`
  - Built full on-device `PersonalizationService` + `UserTasteProfile` (genres, genre-pair synergy, tags, format, creators, ratings, negative `dropped`/dismissed signals, 14-day recent mood drift, corpus ubiquity lift damping, score-band calibration, carousel impression fatigue, `incognitoMode` & toggle gating, and Settings → Feed taste trait chips + reset)
  - Replaced Home `Best` with personalized **`For You`** directly below the squircle strip, powered by real targeted AniList discovery queries, disk-cached per profile signature, and wired into the banner carousel (with long-press `More like this` / `Not interested` sheet) and Search ranking
  - Introduced `mangrin_glass.dart` liquid-glass and gloss primitives (`MangrinGlassSurface`, `MangrinGlassRimPainter`, `MangrinGlossOverlay`, `MangrinGlossSheen`, `MangrinCapsuleGloss`) and applied them across ambient background, floating nav bar, header/sheets, controls, cards, carousel, squircle/rankings strips, `[Menu | Read]` pill, and content sheets
  - Updated brand app, adaptive, monochrome, and notification icons; stabilized chip border widths across toggle states; verified `flutter analyze` (0 issues), XML/SVG integrity, and all 219 tests passing

- [x] Minimal About, app + Mahomi updates, frosted Gaussian/motion blur & icon dot cleanup:
  - Redesigned `AboutScreen` to display strictly `App ID`, `Version`, and active `Mahomi` module alongside casual `Auto-updates` and `Check for updates` controls (removed description, build number, changelog, and Mahomi Sources blurb)
  - Added `AppUpdateService` + `ApkManifestInspector` (HTTP `Range` binary `AndroidManifest.xml` inspection) + native Android APK info/verification/FileProvider installer channels in `MainActivity.kt` and `file_paths.xml`
  - Checks Google Drive APK link (`last-modified` date first, in-file manifest inspection when newer/missing/size changed), supports per-version Ignore or Update for both Mangrin and Mahomi, and warns whenever Mahomi's `min_app_version` exceeds the installed app version
  - Added casual frosted `showMangrinUpdateSheet` prompt (triggered once per session when auto-updates find actionable updates or warnings) and inline incompatibility banner inside `MahomiScreen`
  - Replaced all glossy highlights (`MangrinGlossOverlay`, `MangrinGlossSheen`, `MangrinCapsuleGloss`) with matte frosted glassmorphism, deeper Gaussian blur, directional swipe/scroll/tab/route motion blur (`MangrinGlassSurface`, `MangrinMotionBlur`, `MangrinDirectionalBlurVeil`, `MangrinScrollBlurTracker`)
  - Removed the small top-right chartreuse circle from `ic_launcher_foreground.xml` and `mangrin_icon_{foreground,light,dark}.svg`, and regenerated all branding and mipmap PNGs
  - Removed all thin white rims/borders across glass surfaces, cards, chips, buttons, pills, nav bar, header, dialogs, sheets, carousel meta pills, and reader overlays (`MangrinGlassSurface.rimWidth` defaults to `0.0`); fixed `MangrinFloatingNavBar` `+2px` asymmetric border padding
  - Fixed `HomeBannerCarousel` swipe fog wash, nested `BackdropFilter`/`Opacity` drag glitches over `AndroidView` trailers, overflow under scaled text, proportional >12 indicator dots, stable slot keys & `PageController` index sync on repo-banner/dismiss updates, and kept newly tracked cards visible on Home so `+` smoothly morphs into `✓`
  - Unified all modal sheets/dialogs (`YouTabView`, `StackCategorySheet`, `stack_tab_sheets`, `DownloadsQueueSheet`, `ChaptersScreen`, `ReaderSettingsSheet`, `ReaderChapterJumpSheet`) and card shadows/radii (`YouTabView`, `MahomiScreen`, `DataSecurityScreen`, `AboutScreen`, `RankingsScreen`, `AppLockScreen`, `CrashFallbackScreen`) around borderless matte frosted `MangrinGlassSurface` / `MangrinSectionCard`

- [x] Finish-only chapter completion, AniList custom lists, per-title tracking popup & unified selection toolbar (`0.3.9-alpha+23`):
  - Fixed `ReaderController` and `ReaderScreen` so chapters are marked finished **only** when reaching the final page via active reading/scrolling (continuous scroll `>= 98.5%` / bottom `32px`) or advancing past a 1-page chapter via `nextChapter()` — never at 50%, on load/resume, or while scrubbing preview
  - Separated `ReadingStatus` from Stack Categories app-wide: removed status tabs from Stack's secondary Category capsule bar (now strictly `All` + `#Category` tags), added dedicated `Reading Status` filter section inside Filter & Sort, renamed tri-state group to `Filters` (`Finished` strictly checks publishing status, `AniList` checks per-title sync toggle), separated `Reading Status` and `Categories` headings in `StackCategorySheet`, changed Content View status badge icon off `Icons.layers_rounded`, and renamed AniList import label to `Import AniList Lists to Stack`
  - Added full AniList custom list support: fetches `Viewer.mediaListOptions.mangaList.customLists`, `MediaList.customLists`, and `MediaListCollection.lists.isCustomList` + `entries.customLists` (deduplicating titles across multiple lists without clobbering local progress, adding custom lists to Stack categories and `trackerStates['AniList'].customLists`), shows custom lists + refresh in `AniListAccountScreen`, and sends `customLists` via `SaveMediaListEntry` strictly when explicitly supplied
  - Removed Global/Specific tracking mode settings, exception services, dead conflict priority, and unused AniList `autoUpdateProgress`/`autoMarkCompleted` toggles from `AccountsScreen`, `AniListAccountScreen`, and `AppPreferencesRepository`; replaced with explicit per-title `anilistTrackingEnabled` flag (migrating legacy `trackerStates['AniList']` entries automatically)
  - Redesigned `ContentTrackingSheet` (shared in Content View & Chapter View menus) to clearly separate Stack membership + title info, Local on-device tracking, and AniList tracking with toggle switch, custom list chips, and an expandable live `SaveMediaListEntry` payload inspector (exact variables from `buildSaveMediaListPayload`, remote diffs, floored decimal note, Pull remote, Copy JSON)
  - Added shared borderless matte frosted two-tier `MangrinSelectionToolbar` (`mangrin_selection_toolbar.dart`) across Stack, Chapters, and History screens plus frosted reader page long-press menu
  - Fixed `HistoryScreen` multi-select "Add to Stack" calling `ensureState` (`inStack: false`) instead of `trackMedia`, fixed `ChaptersScreen._markChaptersUnread` leaving stale `chaptersRead` when unreading highest chapter, and cleaned up stale You deep-search `Conflict Priority` entry

- [x] Expanded banner refinement, Data & Security grouping, root Back navigation & beta bump (`0.4.0-beta+24`):
  - Refined in-place expanded banner overlay (`HomeBannerCarousel`): tapping anywhere on the expanded body (image, title, pills, or synopsis) opens Content View while preserving scroll; replaced `Open Title` with `Read` and `Collapse` with live `Save in Stack` ↔ `In Stack` button (instant auto-save + spring morph)
  - Reorganized `DataSecurityScreen` into grouped `Data`, `Security`, and `Permissions` `MangrinSectionCard` blocks with clear subtitles, icon badges, destructive tint on `Delete All Data`, and staggered `MangrinEntrance` animations
  - Removed the lone header back button from `RankingsScreen` to match all other subscreens
  - Added single-`PopScope` root navigation in `MangrinShell` (coordinated cleanly with `StackTabView` selection dismissal): Back from `Stack`/`You` returns to `Home`; active Home search clears first; double-back within 2s on `Home` exits via `SystemNavigator.pop()`
  - Polished tab transition motion (`AnimatedScale` + `AnimatedSlide` using `MangrinCurves.expressive`) and generated Play Store promotional assets in `store_assets/` (excluded from APK bundle)

- [x] On-device personalization engine, AniList sync toggle & official service icons (`0.4.1-beta+25`):
  - Added modular on-device personalization engine in `lib/core/personalization/` (Mahomi `bundle.json` rulebook parser with safe fallbacks, 4-dataset `SharedPreferences` storage, non-blocking signal capture & exact Nostr vote reversal, `Isolate.run` dynamic TF-IDF + dual-decay cosine + 9-feature online logistic SGD + MMR diversity + explainability, cooldown/429-aware AniList/Jikan/extension/Nostr discovery)
  - Rendered cached personalized shelves with `"Why this"` labels and quick dismiss on Home, plus Exploration slider (`0.2×`–`2.0×`), Muted Tags list, and `Reset Taste Profile` in Settings
  - Changed AniList sync inside the shared Stack edit sheet (`ContentTrackingSheet`) to an explicit toggle (OFF by default) with a manual refresh button visible only when toggled ON
  - Added offline-first vector `ServiceBrandIcon` with official marks & brand colors for AniList, MyAnimeList, Kitsu, Google, Google Drive, GitHub, MangaDex, MangaUpdates, WEBTOON, MANGA Plus, Reddit, X, Discord, and Wikipedia across Accounts, AniList Account, You search, Content Sources, Extras, Settings, Mahomi, and Story News

- [x] Official SVG brand icons, AniList delete, Content/Stack UX, two-layer `For You` feed & update checker fixes (`0.4.2-beta+26`):
  - Upgraded `ServiceBrandIcon` to exact official SVG paths with a pure-Dart path parser, restyled the AniList sync tile to `MangrinSectionCard`, and added AniList entry removal inside the edit sheet plus optional removal checkboxes on single & bulk Stack delete
  - Content View: collapsed `Sources` by default with animated expand/collapse, added metadata-only pull-to-refresh (`AniListSource.fetchById` / `MetadataRepository.refreshMedia` + votes + reading dates, excluding chapters), and pinned the banner/shader/trailer backdrop stationary on overscroll
  - Stack: replaced the bottom half-capsule with a split Filter/Sort pill right under the Status capsule, added organic fade/vanish edge ramps, inline `+` shelf creation, long-press animated `Organize` / `Rename` / `Delete` (with undo), and persisted direct drag-and-drop shelf order (including `'Pile'`)
  - Home: removed legacy `For You` & reason-labeled shelves, added a persisted two-layer horizontal `For <Name>` section directly below Updates & News (favorable upper layer, neutral untried lower layer avoiding disliked tags, unlimited pagination, Settings-layout-aware cards, top-right refresh button), and made `Famous` & `New` more compact
  - Update & release checks: added Drive `GET Range: bytes=0-0` fallback for `HEAD` rejections, stopped silencing retries on failed checks, fixed false rebuild detection, preserved `metadata` on inner `MangrinShellScope`, and named exact failing targets (`Mangrin app`, `Mahomi`, and manga titles) across notifications and popups

### Future: Milestone 3 (`0.1.0+` — Mangrin Personalization Service & Accounts)
- [ ] Introduce custom Mangrin metadata & personalization backend adapter (`MangrinCustomSource`)
- [ ] Enable **Accounts**, feedback, & error reporting
- [ ] Custom dynamic ranking algorithm replacing temporary AniList Top 50 fetch
