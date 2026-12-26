# BRANDING.md — Mangrin Brand Identity Specification

## Brand Essence: "Mangrin" (Manga + Grin)
Mangrin's visual identity pairs stark, high-contrast manga print drama with sharp acid-editorial accents. The redesigned **Symmetrical Manga-M Grin Crest** is mathematically mirrored around the vertical centerline (`x = 54`): a clean crimson `"M"` emblem with two happy chartreuse crescent eye arches and a wide negative-space anime grin—no tilt, no drop-shadow echo, no floating dot, and no mismatched cutouts across launcher, monochrome, splash, and `24dp` notification icons.

---

## Official Brand Color Tokens

| Role | Name | Hex | Usage |
| :--- | :--- | :--- | :--- |
| **Primary** | **Crimson Lipstick** | `#E00001` | Crest silhouette, `"mang"` wordmark fill, active nav capsule, primary CTAs |
| **Secondary** | **Acid Chartreuse** | `#BED050` | Symmetric eye arches, squiggle accent, active highlights (always paired with dark `#141508` ink!) |
| **Silhouette / Touch** | **Warm Stone** | `#98938B` | Header accents, subtle dividers, tertiary surfaces |
| **Light Surface** | **Pure Paper** | `#FFFFFF` | Light canvas & daytime launcher background (cards `#F5F4F2`, controls `#EAE7E1`, muted text `#524E47`) |
| **Dark Surface** | **OLED Ink** | `#000000` | Dark canvas & night launcher background (cards `#141413`, controls `#262521`, muted text `#C4BFB7`) |

---

## Logo & Adaptive Icon Rules
- **Strict Symmetry:** Zero rotation, zero echo shadow layer, zero stray circles/tails. Centered cleanly at `(54, 54)` inside the `66dp` Android adaptive safe zone (`x ∈ [24.5, 83.5]`, `y ∈ [27.5, 79.5]`).
- **Even-Odd Consistency:** The exact same crest, grin, and eye-arch vector paths power:
  - `res/drawable/ic_launcher_foreground.xml` (crimson crest with transparent grin + chartreuse `#BED050` eyes)
  - `res/drawable/ic_launcher_monochrome.xml` (even-odd cutouts for grin + both eyes)
  - `res/drawable/ic_notification.xml` (`24dp` status-bar icon — exact same grin + both eyes silhouette!)
  - `res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` & `ic_launcher_round.png`
  - `res/drawable/launch_background.xml` & `drawable-v21/launch_background.xml`

---

## Brand Assets Directory (`assets/branding/`)
- `mangrin_icon_foreground.svg` / `.png` (`512×512`) — Transparent adaptive foreground mark
- `mangrin_icon_monochrome.svg` / `.png` (`512×512`) — Monochrome Material You themed icon
- `mangrin_icon_light.svg` / `.png` (`256×256`) — Compact in-app icon on `#FFFFFF`
- `mangrin_icon_dark.svg` / `.png` (`256×256`) — Compact in-app icon on `#000000`
- `mangrin_banner_light.svg` / `.png` (`1200×480`) — Editorial banner with symmetrical crest + `mangrin` wordmark
- `mangrin_banner_dark.svg` / `.png` (`1200×480`) — Dark editorial banner with symmetrical crest + `mangrin` wordmark
