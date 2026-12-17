# BRANDING.md — Mangrin Brand Identity Specification

## Brand Essence: "Mangrin" (Manga + Grin)
Mangrin's visual identity pairs stark, high-contrast manga print drama with sharp acid-editorial accents. The mascot mark is a confident, **~30° tilted anime girl smile** in vivid crimson lipstick—unmistakable at app-icon scale and dynamic in editorial banners.

---

## Official Brand Color Tokens

| Role | Name | Hex | Usage |
| :--- | :--- | :--- | :--- |
| **Primary** | **Crimson Lipstick** | `#E00001` | Core brand mark (anime lips), primary CTAs, active indicators, key badges |
| **Secondary** | **Acid Chartreuse** | `#BED050` | Secondary highlights, manga star-sparkle accents, new/updated badges |
| **Silhouette / Touch** | **Warm Stone** | `#98938B` | Anime jawline/nose/hairline silhouette, hairline borders (`1px`), muted metadata, subtle strokes |
| **Background (Light)** | **Pure Paper** | `#FFFFFF` | Light theme canvas & adaptive icon daytime background |
| **Background (Dark)** | **OLED Ink** | `#000000` | Dark theme canvas & adaptive icon night background |

> **Contrast Note:** Both `#E00001` (Primary) and `#98938B` (Silhouette) are calibrated to remain legible against both `#FFFFFF` and `#000000`, allowing the icon foreground to render cleanly across dynamic light/dark backgrounds without changing artwork.

---

## Logo & Adaptive Icon Rules

### The Mark: Tilted Anime Smile (`~30°`)
- **Angle:** Tilted `-28°` to `-30°` (counter-clockwise upward smirk) for energetic manga-cover framing.
- **Anime Anatomy:**
  - Crisp Cupid's bow upper lip in `#E00001` tapering to sharp manga ink corners.
  - Slightly parted smirk revealing a subtle anime fang/tooth line bordered cleanly so it reads on both `#FFFFFF` and `#000000`.
  - Sculpted `#E00001` lower lip with a sharp glossy highlight slash.
  - Minimal `#98938B` anime silhouette touches: delicate angled nose shadow, pointed chin/jawline curve, and subtle cheek/hair contour.
  - Crisp `#BED050` 4-point manga sparkle accent near the raised corner of the grin.
- **Android Adaptive Icon Safe Zone (`108dp × 108dp`):**
  - The core smile + nose/chin framing sits strictly inside the central **`66dp` safe zone** (`r ≤ 30dp` from `(54, 54)`), while spanning ~**`48dp`** across so the smile stays bold and attention-grabbing without ever being clipped by circular, squircle, or rounded-square launcher masks.
- **Dynamic Background Switching:**
  - `res/values/colors.xml` sets `ic_launcher_background` to `#FFFFFF`.
  - `res/values-night/colors.xml` sets `ic_launcher_background` to `#000000`.
  - `mipmap-anydpi-v26/ic_launcher.xml` and `ic_launcher_round.xml` pair this dynamic background with `drawable/ic_launcher_foreground.xml`.

---

## Brand Assets Directory (`assets/branding/`)
- `mangrin_icon_foreground.svg` / `.png` (`1024×1024`) — Transparent adaptive foreground mark
- `mangrin_icon_light.svg` / `.png` (`1024×1024`) — Full icon on `#FFFFFF`
- `mangrin_icon_dark.svg` / `.png` (`1024×1024`) — Full icon on `#000000`
- `mangrin_banner_light.svg` / `.png` (`1200×480`) — Editorial brand banner on `#FFFFFF`
- `mangrin_banner_dark.svg` / `.png` (`1200×480`) — Editorial brand banner on `#000000`
