# AGENTS.md — Mangrin AI & Contributor Guide

This file stores persistent project understandings, rules, architecture invariants, and Termux build instructions for any AI agent or developer working on **Mangrin**.

## Project Identity
- **Name:** Mangrin
- **Current Version:** `0.4.2-beta+26` (in `pubspec.yaml`, App ID `manga.grin`)
- **Platform Target:** Android (Flutter), compiled locally on Termux (`aarch64`).
- **Scope for `0.0.1-alpha`:**
  - Minimal, functional UI (style-first foundation before heavy brand polish and extra features).
  - Track reading status (`Reading`, `Plan to Read`, `Completed`, `On Hold`, `Dropped`), chapter progress, ratings, and personal lists/tags across **Manga**, **Manhwa**, **Webtoons**, and **Comics**.
  - Discover titles & fetch metadata from **AniList GraphQL API** (`https://graphql.anilist.co`).
  - Fetch news & recent updates from **MyAnimeList (MAL) RSS feeds** (`https://myanimelist.net/rss/news.xml`, plus fallback/release feeds).
  - **No authentication or account management** in alpha — everything is stored locally on-device with clean repository interfaces ready for our future custom Mangrin personalization service.

## Multi-File Management Structure
Keep these root markdown files updated whenever architecture, design, or milestones change:
- `AGENTS.md` — Agent rules, build setup, invariants, and conventions.
- `IDEA.md` — Product vision, target formats, and long-term roadmap.
- `PROGRESS.md` — Current version status, completed tasks, blockers, and next milestones.
- `ARCHITECTURE.md` — Data flow, provider interfaces, local persistence, and migration path to custom backend.
- `DESIGN_SYSTEM.md` — Minimal editorial design tokens, typography, color palette, and component rules.
- `BRANDING.md` — Brand mark anatomy, official hex tokens, adaptive icon safe-zone rules, and banner specs.

## Coding & Architecture Rules
1. **Provider Abstraction:** UI widgets must never call AniList or MAL endpoints directly. All metadata and news must flow through `MetadataRepository` / `NewsRepository` interfaces so we can swap or blend in the future custom Mangrin service cleanly.
2. **Minimal Curved UI & Semantic Colors:** UI components must use `MangrinColors.of(context)` (`primary`, `secondary`, `tertiary`, `background`, `onBackground`) rather than hardcoded hex values in widgets, use bundled **Nunito** typography, and keep screens free of unrequested text or clutter. The app shell uses strictly three tabs: `Home`, `Stack`, and `You`.
3. **Offline-First Local State:** Reading lists, progress increments, and cached metadata/news must persist locally via `SharedPreferences` (JSON serialized) so the user's library works offline.
4. **Git Discipline:** Commit logically with clear conventional messages (`feat:`, `fix:`, `docs:`, `chore:`, `build:`). Never commit `android/local.properties`, `.dart_tool/`, or `build/`.
5. **Version Discipline:** Keep `pubspec.yaml` version aligned with `PROGRESS.md` (`0.4.2-beta` for current milestone). Stay on the `-beta` channel unless explicitly specified otherwise.
6. **Brand Identity Palette:** Use `#E00001` (Primary Crimson), `#BED050` (Secondary Chartreuse), `#98938B` (Warm Stone silhouette/touches), `#FFFFFF` (Light bg), and `#000000` (Dark bg) for all brand assets and upcoming Brand UI updates (see `BRANDING.md`).

## Termux Local Build Environment (`aarch64`)
- Flutter SDK: `$PREFIX/opt/flutter` (via TermuxVoid `flutter` package).
- Android SDK: `$PREFIX/opt/android-sdk` (configured via `flutter config --android-sdk "$PREFIX/opt/android-sdk"`).
- Android NDK: `$PREFIX/opt/android-ndk`.
- Android CMake: `$PREFIX/opt/android-cmake/4.1.2`.
- **Testing & Graphics Dependencies:**
  - `pkg install swiftshader` provides `libvk_swiftshader.so` so `flutter test` (`flutter_tester`) executes natively on Termux.
  - `pkg install librsvg` provides `rsvg-convert` for rendering SVG brand icons/banners to PNGs.
- **Important Termux Gradle Rules:**
  - `android/gradle.properties` must include `android.aapt2FromMavenOverride=/data/data/com.termux/files/usr/opt/android-sdk/build-tools/37.0.0/aapt2` (matching installed build-tools).
  - `android/app/build.gradle.kts` must specify matching `buildToolsVersion` and `ndkVersion`.
  - Do NOT export `ANDROID_HOME` or `ANDROID_SDK_ROOT` globally; rely on `flutter config` + `android/local.properties`.
  - After building an APK, deliver an install prompt to the user via `termux-open` (and optionally `termux-notification`).
