import math, subprocess, sys
ACCENT = "#0A7C86"

def squircle(cx, cy, half, n=5.0, steps=360):
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        x = cx + half * (abs(c) ** (2 / n)) * (1 if c >= 0 else -1)
        y = cy + half * (abs(s) ** (2 / n)) * (1 if s >= 0 else -1)
        pts.append(f"{x:.2f} {y:.2f}")
    return "M" + " L".join(pts) + " Z"

def glyph(p, box0, box, small=False):
    """p: dict of glyph params in a 100-unit box; box0: offset; box: size in px."""
    k = box / 100.0
    X = lambda v: box0 + v * k
    S = lambda v: v * k
    a = p
    out = []
    out.append(f'<path d="M{X(50 - a["r"]):.2f} {X(a["cy"]):.2f} A{S(a["r"]):.2f} {S(a["r"]):.2f} 0 0 1 {X(50 + a["r"]):.2f} {X(a["cy"]):.2f}" fill="none" stroke="{ACCENT}" stroke-width="{S(a["sw"]):.2f}" stroke-linecap="round"/>')
    out.append(f'<circle cx="{X(50):.2f}" cy="{X(a["dy"]):.2f}" r="{S(a["dr"]):.2f}" fill="{ACCENT}"/>')
    rows = []
    for (x, y, w, h, op) in a["rows"]:
        rows.append(f'<rect x="{X(x):.2f}" y="{X(y):.2f}" width="{S(w):.2f}" height="{S(h):.2f}" rx="{S(h/2):.2f}" fill="{ACCENT}" opacity="{op}"/>')
    return out, rows

FULL = dict(r=22, cy=50, sw=7.5, dy=46.5, dr=5.8, rows=[(24, 61, 52, 5.5, 1), (24, 71.5, 34, 5.5, 0.4)])
SMALL = dict(r=23, cy=53, sw=10, dy=49, dr=7.2, rows=[(22, 68, 56, 9, 1)])

def master(p, path):
    half = 412
    sq = squircle(512, 512, half)
    f, rows = glyph(p, 100, 824)
    svg = f'''<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs>
<linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#E4ECEC"/></linearGradient>
<filter id="s" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur in="SourceAlpha" stdDeviation="14"/><feOffset dy="12"/><feComponentTransfer><feFuncA type="linear" slope="0.28"/></feComponentTransfer><feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>
</defs>
<path d="{sq}" fill="url(#g)" filter="url(#s)"/>
<path d="{sq}" fill="none" stroke="#000000" stroke-opacity="0.10" stroke-width="2"/>
{chr(10).join(rows)}
{chr(10).join(f)}
</svg>'''
    open(path, "w").write(svg)

def layer(parts, path):
    open(path, "w").write('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n' + "\n".join(parts) + "\n</svg>\n")

master(FULL, "fermata-icon.svg")
master(SMALL, "fermata-icon-small.svg")
for s in (1024, 512, 256, 128, 64):
    subprocess.run(["rsvg-convert", "-w", str(s), "-h", str(s), "fermata-icon.svg", "-o", f"icon_{s}.png"], check=True)
for s in (32, 16):
    subprocess.run(["rsvg-convert", "-w", str(s), "-h", str(s), "fermata-icon-small.svg", "-o", f"icon_{s}.png"], check=True)

# ---- Icon Composer document (App/Fermata/AppIcon.icon) ----------------------
import json, os, shutil

# In the dark appearance #0A7C86 renders dull on the dark ground; every layer is filled with this instead.
DARK_ACCENT = "#30B4C0"
# The tinted renderings tint by brightness, so teal comes out dim; white gives the brightest glyph.
TINTED_FILL = "extended-gray:1.00000,1.00000"

def outlined_layers(p):
    """Full-canvas 1024 layers with every shape as a filled path (no strokes).
    Each row comes with its opacity, which goes on the row's own layer: a layer's fill (the dark
    teal, the tinted white) replaces any opacity drawn in its SVG."""
    k = 10.24
    cx, cy = 50 * k, p["cy"] * k
    R, ri, c = (p["r"] + p["sw"] / 2) * k, (p["r"] - p["sw"] / 2) * k, p["sw"] / 2 * k
    arc = (f'<path fill="{ACCENT}" d="M{cx - R:.2f} {cy:.2f} A{R:.2f} {R:.2f} 0 0 1 {cx + R:.2f} {cy:.2f} '
           f'A{c:.2f} {c:.2f} 0 0 1 {cx + ri:.2f} {cy:.2f} A{ri:.2f} {ri:.2f} 0 0 0 {cx - ri:.2f} {cy:.2f} '
           f'A{c:.2f} {c:.2f} 0 0 1 {cx - R:.2f} {cy:.2f} Z"/>')
    dot = f'<circle fill="{ACCENT}" cx="{cx:.2f}" cy="{p["dy"] * k:.2f}" r="{p["dr"] * k:.2f}"/>'
    rows = [(f'<rect fill="{ACCENT}" x="{x * k:.2f}" y="{y * k:.2f}" width="{w * k:.2f}" height="{h * k:.2f}" rx="{h * k / 2:.2f}"/>', op)
            for (x, y, w, h, op) in p["rows"]]
    return [arc, dot], rows

def layer_fills():
    r, g, b = (int(DARK_ACCENT[i:i + 2], 16) / 255 for i in (1, 3, 5))
    return [{"appearance": "dark", "value": {"solid": f"extended-srgb:{r:.5f},{g:.5f},{b:.5f},1.00000"}},
            {"appearance": "tinted", "value": {"solid": TINTED_FILL}}]

fermata, rows = outlined_layers(FULL)
shutil.rmtree("AppIcon.icon", ignore_errors=True)
os.makedirs("AppIcon.icon/Assets")
layer(fermata, "AppIcon.icon/Assets/fermata.svg")
row_layers = []
for (rect, opacity), (file, name) in zip(rows, [("row.svg", "Row"), ("faint-row.svg", "Faint row")]):
    layer([rect], f"AppIcon.icon/Assets/{file}")
    entry = {"image-name": file, "name": name, "glass": False}
    if opacity != 1:
        entry["opacity"] = opacity
    row_layers.append(entry | {"fill-specializations": layer_fills()})
icon = {
    "fill-specializations": [
        {"value": "system-light"},
        {"appearance": "dark", "value": "system-dark"},
    ],
    "groups": [
        {
            "name": "Fermata",
            "layers": [{"image-name": "fermata.svg", "name": "Fermata", "glass": True,
                        "fill-specializations": layer_fills()}],
            "shadow": {"kind": "neutral", "opacity": 0.5},
            "specular": True,
            "translucency": {"enabled": False, "value": 0.5},
        },
        {
            "name": "Rows",
            "layers": row_layers,
            "shadow": {"kind": "none", "opacity": 0.5},
            "specular": False,
            "translucency": {"enabled": False, "value": 0.5},
        },
    ],
    "supported-platforms": {"squares": ["macOS"]},
}
with open("AppIcon.icon/icon.json", "w") as f:
    json.dump(icon, f, indent=2)
    f.write("\n")
