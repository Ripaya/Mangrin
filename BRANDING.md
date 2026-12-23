# BRANDING.md — Mangrin Brand Identity Specification

## Brand Essence: "Mangrin" (Manga + Grin)
Mangrin's visual identity pairs stark, high-contrast manga print drama with sharp acid-editorial accents. The redesigned **Manga-M Grin Crest** blends a stylized tilted speech-panel **M** silhouette with a cheeky negative-space anime smirk, pointed fang, expressive wink, and a vivid chartreuse 4-point manga sparkle—unmistakable at launcher, monochrome, splash, and `24dp` notification scales.

---

## Official Brand Color Tokens

| Role | Name | Hex | Usage |
| :--- | :--- | :--- | :--- |
| **Primary** | **Crimson Lipstick** | `#E00001` | Crest silhouette, `"mang"` wordmark fill, active nav capsule, primary CTAs |
| **Secondary** | **Acid Chartreuse** | `#BED050` | 4-point manga sparkle, squiggle accent, active highlights (always paired with dark `#141508` ink!) |
| **Silhouette / Touch** | **Warm Stone** | `#98938B` | Layered manga-page echo silhouette, hairline borders, muted metadata |
| **Light Surface** | **Pure Paper** | `#FFFFFF` | Light canvas & daytime launcher background (masthead `#ECEAE4`, cards `#F5F4F2`) |
| **Dark Surface** | **OLED Ink** | `#000000` | Dark canvas & night launcher background (masthead `#161614`, cards `#141413`) |

---

## Logo & Adaptive Icon Rules
- **Tilt:** `-6°` counter-clockwise for playful manga-cover energy.
- **Even-Odd Cutouts:** Both the Crimson crest and Warm Stone page-echo use transparent even-odd grin cutouts so the real launcher background shines cleanly through in both light and dark modes.
- **Safe Zone (`108dp × 108dp`):** Core crest sits inside the central `66dp` safe zone so circle, squircle, and rounded-square masks never clip the mark.
- **Android 13+ Monochrome & Notifications:**
  - `res/drawable/ic_launcher_monochrome.xml` powers Material You themed icons.
  - `res/drawable/ic_notification.xml` provides a crisp monochrome `24dp` status-bar icon.
  - `res/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher.png` & `ic_launcher_round.png` provide legacy API < 26 fallbacks.
  - `res/drawable/launch_background.xml` & `drawable-v21/launch_background.xml` center the crest dynamically on `#FFFFFF` / `#000000`.

---

## Brand Assets Directory (`assets/branding/`)
- `mangrin_icon_foreground.svg` / `.png` (`1024×1024`) — Transparent adaptive foreground mark
- `mangrin_icon_monochrome.svg` / `.png` (`1024×1024`) — Monochrome Material You themed icon
- `mangrin_icon_light.svg` / `.png` (`1024×1024`) — Full icon on `#FFFFFF`
- `mangrin_icon_dark.svg` / `.png` (`1024×1024`) — Full icon on `#000000`
- `mangrin_banner_light.svg` / `.png` (`1200×480`) — Editorial banner with unified lowercase `mangrin` wordmark on `#FFFFFF`
- `mangrin_banner_dark.svg` / `.png` (`1200×480`) — Editorial banner with unified lowercase `mangrin` wordmark on `#000000`
