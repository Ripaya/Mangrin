# DESIGN_SYSTEM.md — Mangrin Minimal UI Style Guide (`0.0.1-alpha`)

## Aesthetic Direction: "Editorial Ink & Paper"
Mangrin is designed to feel like a calm, tactile reading index—inspired by Japanese print catalogs, clean editorial magazines, and minimal e-ink/paper interfaces.

### Core Principles
1. **Content First, Chrome Last:** Covers, titles, and chapter progress lead every row. No bloated gradients or glassy clutter.
2. **Hairline Structure:** Use `1px` crisp borders (`outlineVariant`) instead of heavy elevation shadows to separate cards and sections.
3. **One-Tap Progress:** Incrementing a chapter (`+1`) from the library or updates list must take a single, immediate tap with clear visual feedback.
4. **Format Clarity:** Distinguish `Manga`, `Manhwa`, `Webtoon`, and `Comic` via restrained, uppercase micro-badges.

## Official Brand Identity Palette (Locked for Phase 2 Brand UI)
Defined in `BRANDING.md` and applied to launcher iconography & banners (UI code remains on `0.0.1-alpha` editorial baseline until Brand UI phase):
- **Primary Brand:** `#E00001` (Crimson Lipstick)
- **Secondary Brand:** `#BED050` (Acid Chartreuse)
- **Silhouette / Touches:** `#98938B` (Warm Stone)
- **Light Background:** `#FFFFFF` (Pure White)
- **Dark Background:** `#000000` (OLED Black)

## Color Palette (`0.0.1-alpha` Editorial Baseline)

### Light Mode ("Warm Paper")
- **Canvas Background:** `#FAF9F6`
- **Surface / Card:** `#FFFFFF`
- **Surface Subtle / Pill:** `#F1EFEA`
- **Primary Ink:** `#141413`
- **Secondary Ink:** `#66645E`
- **Hairline Border:** `#E4E1DA`
- **Brand Accent (Vermilion Ink):** `#D9482B` (sparingly used for active status, `+1` action, and primary highlights)
- **Success / Completed:** `#2B7A54`

### Dark Mode ("Obsidian Ink")
- **Canvas Background:** `#101010`
- **Surface / Card:** `#181817`
- **Surface Subtle / Pill:** `#232321`
- **Primary Ink:** `#F3F1EC`
- **Secondary Ink:** `#9E9B93`
- **Hairline Border:** `#2B2A27`
- **Brand Accent (Warm Coral):** `#E86144`
- **Success / Completed:** `#4BA87A`

## Typography & Hierarchy
- **Display / App Header:** Bold, tight tracking (`-0.5`), sentence case.
- **Entry Titles:** SemiBold `15sp`, max 2 lines, clean ellipsis.
- **Metadata / Subtitles:** Regular `12.5sp`, muted secondary ink.
- **Micro-badges & Counters:** Tabular numerals (`fontFeatures: [FontFeature.tabularFigures()]`) for chapter counts (`Ch. 142 / 200`) so numbers never jitter when tapping `+1`.

## Navigation Architecture
4-tab bottom navigation bar (`NavigationBar` styled flat with top hairline border):
1. **Library** — Your tracked list filtered by status (`All`, `Reading`, `Plan`, `Done`, `Hold`) and format.
2. **Updates** — Quick-check view for ongoing/releasing series and recent reading activity.
3. **Discover** — Search & browse AniList across Manga, Manhwa, Webtoons, plus a `+ Manual Entry` flow for Western Comics & Indie Webtoons.
4. **News** — Clean MAL RSS feed reader with category pills and readable article sheet.
