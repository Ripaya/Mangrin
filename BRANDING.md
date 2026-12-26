# BRANDING.md — Mangrin Brand Identity Specification

## Brand Essence: "Mangrin" (Manga + Grin)
Mangrin's visual identity pairs stark, high-contrast manga print drama with sharp acid-editorial accents. The **M-Heart Mask Grin Crest** (Concept 4) is a strictly symmetrical crimson manga mask (`#E00001`) whose upper brow/hairline forms a hidden `"M"`, framing happy crescent eyes and a wide chartreuse anime grin (`#BED050`)—zero tilt, zero drop-shadow echo, zero stray dots, and 100% identical geometry across launcher, monochrome, splash, banner, and `24dp` notification icons.

---

## Official Brand Color Tokens

| Role | Name | Hex | Usage |
| :--- | :--- | :--- | :--- |
| **Primary** | **Crimson Lipstick** | `#E00001` | M-heart mask silhouette, `"mang"` wordmark fill, active nav capsule, primary CTAs |
| **Secondary** | **Acid Chartreuse** | `#BED050` | Joyful grin, squiggle accent, active highlights (always paired with dark `#141508` ink!) |
| **Silhouette / Touch** | **Warm Stone** | `#98938B` | Header accents, subtle dividers, tertiary surfaces |
| **Light Surface** | **Pure Paper** | `#FFFFFF` | Light canvas & daytime launcher background (cards `#F5F4F2`, controls `#EAE7E1`, muted text `#524E47`) |
| **Dark Surface** | **OLED Ink** | `#000000` | Dark canvas & night launcher background (cards `#141413`, controls `#262521`, muted text `#C4BFB7`) |

---

## Logo & Adaptive Icon Rules
- **Strict Symmetry:** Zero rotation, zero echo shadow layer, zero stray circles/tails. Centered cleanly at `(54, 54)` inside the `66dp` Android adaptive safe zone.
- **Identical Geometry:** The exact same M-heart mask, twin crescent eye arches, and grin vector paths power:
  - `res/drawable/ic_launcher_foreground.xml` (crimson mask with transparent even-odd eyes + chartreuse `#BED050` grin)
  - `res/drawable/ic_launcher_monochrome.xml` (even-odd cutouts for both eyes + grin)
  - `res/drawable/ic_notification.xml` (`24dp` status-bar icon — exact same face silhouette!)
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
