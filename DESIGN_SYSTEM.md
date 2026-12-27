# DESIGN_SYSTEM.md — Mangrin UI Goal, Scope & Design Tokens

## UI Goal & Scope ("Curved Sleek Minimalism")
Mangrin's UI is designed around **sleek, modern minimalism and optical symmetry**:
- **Curved Geometry:** Generous concave/convex curves create a trustworthy, tactile, and modern feel.
- **Vibrant Yet Pleasant:** High-contrast `#FFFFFF` / `#000000` canvases paired with `#E00001` primary, `#BED050` secondary, and `#98938B` tertiary surfaces so accents feel punchy without visual fatigue.
- **Bold UI & Frosted Glass:** Bold rounded icons, expressive Nunito typography, and `BackdropFilter` blur layers smooth transitions between floating controls and scrollable content.
- **Zero-Noise Discipline:** Only intentional elements appear on screen—no redundant labels or decorative clutter.

---

## Semantic Color Architecture (`MangrinColors`)
All UI components consume semantic tokens via `MangrinColors.of(context)` so future palette tweaks require editing one central token block (`lib/core/theme/mangrin_theme.dart`):

| Semantic Token | Light Mode | Dark Mode | Role |
| :--- | :--- | :--- | :--- |
| `primary` | `#E00001` | `#E00001` | `"mang"` wordmark fill, active nav capsule, primary highlights |
| `secondary` | `#BED050` | `#BED050` | Animated curly underline under `"grin"`, secondary highlights |
| `tertiary` | `#98938B` | `#98938B` | Inverted-curve header surface, subtle borders & muted accents |
| `background` | `#FFFFFF` | `#000000` | Root canvas, frosted glass tint base |
| `onBackground` | `#000000` | `#FFFFFF` | `"rin"` wordmark letters, search icon, high-contrast foreground |
| `surfaceElevated` | `#F5F4F2` | `#141413` | Curved cards & elevated tonal containers |
| `surfaceControl` | `#EAE7E1` | `#262521` | Unselected chips, dropdown pills & controls inside cards |
| `borderSubtle` | `#CEC9C0` | `#3E3B35` | Hairline borders around controls & sheets |
| `primaryTint` / `primaryInk` | `#FCE6E6` / `#B00001` | `#3D1313` / `#FF7E7E` | Accessible tonal primary badges, destructive fills & text |
| `secondaryTint` / `secondaryInk` | `#ECF2C6` / `#3F4904` | `#2E3512` / `#DCEB74` | Accessible chartreuse tonal badges & text |
| `mutedInk` | `#524E47` | `#C4BFB7` | AA+ readable muted labels & captions |

---

## Typography
- **Primary Font Family:** **Nunito** (bundled locally in `assets/fonts/`: SemiBold `600`, Bold `700`, ExtraBold `800`).
- **Header Wordmark (`mangrin`):**
  - `"mang"` in `primary` (`#E00001`), `"rin"` in `onBackground` (`#000000` on light, `#FFFFFF` on dark).
  - `"grin"` (sharing the `'g'`) underlined by a thin, continuously squiggling `secondary` (`#BED050`) wave.

---

## Structural Shell Components (Implemented)
1. **Inverted-Curve Collapsing Header (`MangrinSliverHeader`):**
   - `tertiary` (`#98938B`) background with bottom concave curves (`28dp` radius) that capsule the top of the screen below.
   - Auto-scales responsively with screen height while staying large and bold, and **collapses completely (`minExtent = 0`)** when scrolling down through content.
   - Contains strictly two elements: the animated `mangrin` wordmark (top-left) and the bold circular low-opacity Global Search button (top-right).
2. **Floating Frosted Capsule Nav Bar (`MangrinFloatingNavBar`):**
   - Three tabs: **`Home`**, **`Stack`**, **`You`**.
   - Frosted-glass pill (`BackdropFilter` blur + translucent `background` + hairline `tertiary` border).
   - Inactive tabs display bold icons only; the active tab smoothly morphs its icon into its label inside an animated `primary` capsule.
3. **Shared Controls (`lib/features/shell/widgets/mangrin_controls.dart`):**
   - `MangrinPillButton`, `MangrinSelectChip`, `MangrinSegmentGroup`, `MangrinSectionCard`, `MangrinSectionHeader`, `MangrinSheetHandle`, and `MangrinBadge` standardize button, chip, segment, card, and badge styling app-wide.
4. **Expanding Pill Action Menu (`ContentActionPill` + `ContentMenuLauncher`):**
   - Tapping the Menu button beside `Read` expands a staggered list of capsule buttons (`Source`, `Tracking`, `Downloads`, `Extras`) upward or downward from the pill; each capsule opens its dedicated frosted popup sheet.
   - Both `ContentDetailScreen` (bottom) and `ChaptersScreen` (top) use the same hybrid inline + floating behavior.
5. **Squiggle Progress Bar (`MangrinSquiggleProgressBar`):**
   - Animated dual-layer sinusoidal active track inspired by the header wordmark wave, ending in a crisp progress head dot, pausing automatically at `0%`/`100%` or under reduced motion.
6. **Borderless Matte Frosted Glass (`lib/features/shell/widgets/mangrin_glass.dart`):**
   - `MangrinGlassSurface` defaults to `rimWidth: 0.0` (zero thin white rims/borders and zero glossy highlights). Floating chrome, sheets, dialogs, and the nav bar use modest static `BackdropFilter` sigmas (`10–12`) with crisp balanced tints (`0.84–0.88`); resting cards inside scrolling lists use `blurSigma: 0` with tonal `surfaceElevated` fills and soft drop shadows so every screen shares one cohesive, borderless silhouette.
   - `HomeBannerCarousel` uses clean borderless cards with subtle drop shadow, pure `Transform.scale` transitions (no swipe fog veil, no `Opacity` `saveLayer` over `AndroidView` trailers, and no nested `BackdropFilter` inside scrolling pages), and stable slot keys.
   - `MangrinBackground` uses smooth multi-stop radial gradients (no full-screen `ImageFiltered` blur pass) so frosted surfaces catch natural ambient depth without frame stutter.
7. **Unified Multi-Select Toolbar (`lib/features/shell/widgets/mangrin_selection_toolbar.dart`):**
   - `MangrinSelectionToolbar` gives long-press selection modes across Stack, Chapters, and History one shared borderless frosted two-tier surface: a compact count + selection-utilities header row (`Invert`, `Select All`, `Close`) above evenly spaced labeled tonal action tiles.
