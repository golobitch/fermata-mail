# Fermata app icon

Chosen concept: "At rest" — a fermata over two message rows, teal (#0A7C86) on a light ground. In the dark appearance the teal is lighter (#30B4C0), because #0A7C86 renders dull on the dark ground.

## What the app uses

`App/Fermata/AppIcon.icon` is an Icon Composer document, Apple's app icon format since macOS 26. It holds three full-canvas layers (1024 × 1024, shapes only, no mask, no shadow) and `icon.json`. The system adds the rounded shape, highlights, shadow and the dark and tinted renderings.

| Part | Setting |
| --- | --- |
| Background | The system's light background; the system's dark background in the dark appearance |
| `Assets/fermata.svg` | Front group: the arc and the dot, glass on |
| `Assets/row.svg`, `Assets/faint-row.svg` | Back group: the two rows, glass off. The faint row is its own layer at 40% opacity |
| Dark appearance | Every layer is filled with #30B4C0 |
| Tinted appearance | Every layer is filled with white. The system tints by brightness, so the teal came out dim, worst in tinted dark |

A fill replaces any opacity drawn in a layer's SVG, which is why the faint row's 40% is set on its layer instead.

Open the document in Icon Composer (in Xcode: select `AppIcon.icon`, then "Open with Icon Composer") to adjust glass, shadow or the dark colours by eye.

## What this folder holds

| File | What it is |
| --- | --- |
| `build.py` | Draws everything below, and writes `AppIcon.icon/` next to itself (needs `rsvg-convert`). After a change, copy that folder over `App/Fermata/AppIcon.icon` |
| `fermata-icon.svg` | Flat picture of the icon, 1024 × 1024, with the rounded shape, margin and shadow drawn in. For the website, the README and anywhere outside the app |
| `fermata-icon-small.svg` | Simplified drawing for 16 and 32 px: heavier arc, one row |
| `icon_64.png` … `icon_1024.png` | Rendered from the flat picture |
| `icon_16.png`, `icon_32.png` | Rendered from the small drawing |

The PNGs are not used by the app. The app's icon at every size comes from `AppIcon.icon`.
