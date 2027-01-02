# BRANDING.md — Mangrin Brand Identity Specification

## Brand Essence: "Mangrin" (Manga + Grin)
Mangrin's visual identity pairs stark, high-contrast manga print drama with sharp acid-editorial accents. The current **Manga Crest** mark is a subtly tilted (`-6°`) Crimson Lipstick (`#E00001`) speech-bubble crest with a subtle warm-stone (`#98938B`) stacked-page echo, an even-odd grin cutout with a cheeky fang, an expressive wink arch, and an Acid Chartreuse (`#BED050`) 4-point manga sparkle.

---

## Official Brand Color Tokens

| Role | Name | Hex | Usage |
| :--- | :--- | :--- | :--- |
| **Primary** | **Crimson Lipstick** | `#E00001` | Crest body & fang, `"mang"` wordmark fill, active nav capsule, primary CTAs |
| **Secondary** | **Acid Chartreuse** | `#BED050` | 4-point manga sparkle, squiggle wave, active highlights (always paired with dark `#141508` ink!) |
| **Silhouette / Touch** | **Warm Stone** | `#98938B` | Stacked-page echo behind crest, header accents, subtle dividers, tertiary surfaces |
| **Light Surface** | **Pure Paper** | `#FFFFFF` | Light canvas & daytime launcher background (cards `#F5F4F2`, controls `#EAE7E1`, muted text `#524E47`) |
| **Dark Surface** | **OLED Ink** | `#000000` | Dark canvas & night launcher background (cards `#141413`, controls `#262521`, muted text `#C4BFB7`) |

---

## Logo & Adaptive Icon Rules
- **Crest Geometry:** Centered at `(54, 54)` inside the `108×108dp` adaptive viewport with `-6°` rotation, keeping the mark comfortably inside the `66dp` Android adaptive safe zone.
- **Asset Mapping:**
  - `res/drawable/ic_launcher_foreground.xml` (crimson crest + warm-stone stacked echo + white wink arch + chartreuse 4-point sparkle)
  - `res/drawable/ic_launcher_monochrome.xml` (solid `#000000` single-layer crest for Material You tinting)
  - `res/drawable/ic_notification.xml` (`24dp` status-bar icon — solid `#FFFFFF` crest scaled to `1.65×`)
  - `res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` & `ic_launcher_round.png`
  - `res/drawable/launch_background.xml` & `drawable-v21/launch_background.xml`

---

## Brand Assets Directory (`assets/branding/`)
- `mangrin_icon_foreground.svg` / `.png` (`512×512`) — Transparent adaptive foreground mark
- `mangrin_icon_monochrome.svg` / `.png` (`512×512`) — Monochrome Material You themed icon
- `mangrin_icon_light.svg` / `.png` (`256×256`) — Compact in-app icon on `#FFFFFF`
- `mangrin_icon_dark.svg` / `.png` (`256×256`) — Compact in-app icon on `#000000`
- `mangrin_banner_light.svg` / `.png` (`1200×480`) — Editorial banner with brand mark + `mangrin` wordmark
- `mangrin_banner_dark.svg` / `.png` (`1200×480`) — Dark editorial banner with brand mark + `mangrin` wordmark
