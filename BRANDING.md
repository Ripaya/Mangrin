# BRANDING.md — Mangrin Brand Identity Specification

## Brand Essence: "Mangrin" (Manga + Grin)
Mangrin's visual identity pairs stark, high-contrast manga print drama with sharp acid-editorial accents. The **Manga Panels** mark is a minimal vertical manga page divided into three rounded geometric panels by a subtle slanted comic gutter (`~8.6°`) and perpendicular spacing—two crimson panels (`#E00001`) paired with one chartreuse accent panel (`#BED050`). Zero faces, zero shadows, zero clutter, and 100% identical geometry across launcher, monochrome, splash, banner, and `24dp` notification icons.

---

## Official Brand Color Tokens

| Role | Name | Hex | Usage |
| :--- | :--- | :--- | :--- |
| **Primary** | **Crimson Lipstick** | `#E00001` | Top & bottom-right manga panels, `"mang"` wordmark fill, active nav capsule, primary CTAs |
| **Secondary** | **Acid Chartreuse** | `#BED050` | Bottom-left accent panel, squiggle wave, active highlights (always paired with dark `#141508` ink!) |
| **Silhouette / Touch** | **Warm Stone** | `#98938B` | Header accents, subtle dividers, tertiary surfaces |
| **Light Surface** | **Pure Paper** | `#FFFFFF` | Light canvas & daytime launcher background (cards `#F5F4F2`, controls `#EAE7E1`, muted text `#524E47`) |
| **Dark Surface** | **OLED Ink** | `#000000` | Dark canvas & night launcher background (cards `#141413`, controls `#262521`, muted text `#C4BFB7`) |

---

## Logo & Adaptive Icon Rules
- **Minimal Panel Geometry:** Three rounded solid polygon panels centered at `(54, 54)` inside a `42×52dp` portrait page (`r=7.5` outer, `r=2.8` inner, `4.0dp` perpendicular gutters, max corner radius `30.4dp` inside the `66dp` Android adaptive safe zone).
- **Identical Geometry:** The exact same three-panel vector paths power:
  - `res/drawable/ic_launcher_foreground.xml` (crimson top & bottom-right panels + chartreuse `#BED050` bottom-left panel)
  - `res/drawable/ic_launcher_monochrome.xml` (all three panels in solid `#000000` for Material You tinting)
  - `res/drawable/ic_notification.xml` (`24dp` status-bar icon — exact same three-panel mark scaled to `1.65×`)
  - `res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` & `ic_launcher_round.png`
  - `res/drawable/launch_background.xml` & `drawable-v21/launch_background.xml`

---

## Brand Assets Directory (`assets/branding/`)
- `mangrin_icon_foreground.svg` / `.png` (`512×512`) — Transparent adaptive foreground mark
- `mangrin_icon_monochrome.svg` / `.png` (`512×512`) — Monochrome Material You themed icon
- `mangrin_icon_light.svg` / `.png` (`256×256`) — Compact in-app icon on `#FFFFFF`
- `mangrin_icon_dark.svg` / `.png` (`256×256`) — Compact in-app icon on `#000000`
- `mangrin_banner_light.svg` / `.png` (`1200×480`) — Editorial banner with Manga Panels mark + `mangrin` wordmark
- `mangrin_banner_dark.svg` / `.png` (`1200×480`) — Dark editorial banner with Manga Panels mark + `mangrin` wordmark
