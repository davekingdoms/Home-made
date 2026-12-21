"""Writes the logo of the app and its Android launcher icons.

Usage, from the root of the repository:

    python3 tools/logo/logo.py

One geometry, in the 108 x 108 units of an Android adaptive icon
(docs/spec/stile.md, section 13): a house with rounded corners, a door cut
into its base and one lit window. The script writes

- tools/logo/out/*.svg: the masters (logo, launcher icons of prod and dev,
  monochrome icons), also for the iOS icons and for Pages;
- the vector drawables of the adaptive icons: foreground, background colour
  and monochrome layer, in app/android/app/src/main/res (prod) and
  app/android/app/src/dev/res (dev, with the construction tape).

The legacy PNG icons (API 24 and 25) are rendered from the SVG masters with
tools/logo/render_png.cjs. The same geometry is drawn in the app by
`AppLogo` (app/lib/design/app_logo.dart): change both together.
"""
import math
import pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "tools" / "logo" / "out"
RES_PROD = ROOT / "app" / "android" / "app" / "src" / "main" / "res"
RES_DEV = ROOT / "app" / "android" / "app" / "src" / "dev" / "res"

# Colours of the launcher icon, fixed on the Teal palette
# (docs/spec/stile.md, section 13): they cannot follow the palette that each
# member picks.
BACKGROUND = "#00666F"  # primaryContainer
HOUSE = "#A6EEF6"  # tertiary
WINDOW = "#FFC94D"  # yellow light of the hub (casaLight)
TAPE_YELLOW = "#FFC83D"  # nastroGiallo
TAPE_BLACK = "#1F1F1F"  # nastroNero

# House: vertices clockwise with the radius of each corner. The door is a
# notch in the base, with a round top (two corners of half its width).
HOUSE_VERTICES = [
    (54.0, 30.0, 5.0),  # ridge
    (77.0, 49.0, 4.0),  # right eave
    (77.0, 76.0, 4.5),  # bottom right
    (49.0, 76.0, 0.0),  # door, right foot
    (49.0, 62.0, 5.0),  # door, right top
    (39.0, 62.0, 5.0),  # door, left top
    (39.0, 76.0, 0.0),  # door, left foot
    (31.0, 76.0, 4.5),  # bottom left
    (31.0, 49.0, 4.0),  # left eave
]
# Window: left, top, side, corner radius.
WINDOW_RECT = (57.0, 53.0, 11.0, 2.5)

# Construction tape of dev: a band across the bottom right corner, between
# these distances from the centre along the diagonal, with stripes.
TAPE_FROM = 19.0
TAPE_TO = 31.0
STRIPE_STEP = 7.0
STRIPE_WIDTH = 3.5


def fmt(value):
    text = f"{value:.2f}".rstrip("0").rstrip(".")
    return "0" if text == "-0" else text


def rounded_polygon(vertices):
    """Path data of a closed polygon with rounded corners."""
    count = len(vertices)
    parts = []
    for index in range(count):
        px, py, radius = vertices[index]
        ax, ay, _ = vertices[index - 1]
        bx, by, _ = vertices[(index + 1) % count]
        if radius == 0:
            parts.append(("L", (px, py)))
            continue
        ux, uy = ax - px, ay - py
        vx, vy = bx - px, by - py
        lu, lv = math.hypot(ux, uy), math.hypot(vx, vy)
        ux, uy, vx, vy = ux / lu, uy / lu, vx / lv, vy / lv
        angle = math.acos(max(-1.0, min(1.0, ux * vx + uy * vy)))
        tangent = radius / math.tan(angle / 2)
        start = (px + ux * tangent, py + uy * tangent)
        end = (px + vx * tangent, py + vy * tangent)
        # Clockwise on screen: convex corners turn right (sweep 1), the
        # concave ones of the door would turn left, but they have radius 0.
        cross = (px - ax) * (by - py) - (py - ay) * (bx - px)
        sweep = 1 if cross > 0 else 0
        parts.append(("L", start))
        parts.append(("A", (radius, sweep, end)))
    data = []
    for i, (kind, value) in enumerate(parts):
        if kind == "L":
            data.append(("M" if i == 0 else "L") + f"{fmt(value[0])},{fmt(value[1])}")
        else:
            radius, sweep, (ex, ey) = value
            data.append(
                f"A{fmt(radius)},{fmt(radius)} 0 0,{sweep} {fmt(ex)},{fmt(ey)}"
            )
    return "".join(data) + "Z"


def rounded_rect(left, top, side, radius):
    right, bottom = left + side, top + side
    return rounded_polygon(
        [
            (left, top, radius),
            (right, top, radius),
            (right, bottom, radius),
            (left, bottom, radius),
        ]
    )


def polygon(points):
    head, *tail = points
    return (
        f"M{fmt(head[0])},{fmt(head[1])}"
        + "".join(f"L{fmt(x)},{fmt(y)}" for x, y in tail)
        + "Z"
    )


def diagonal(across, along):
    """Point at distance `across` from the centre along the diagonal towards
    the bottom right corner, moved by `along` perpendicular to it."""
    s = math.sqrt(0.5)
    return (54 + (across - along) * s, 54 + (across + along) * s)


TAPE_LENGTH = 60.0


def tape_band():
    return polygon(
        [
            diagonal(TAPE_FROM, -TAPE_LENGTH),
            diagonal(TAPE_FROM, TAPE_LENGTH),
            diagonal(TAPE_TO, TAPE_LENGTH),
            diagonal(TAPE_TO, -TAPE_LENGTH),
        ]
    )


def tape_stripes():
    slant = TAPE_TO - TAPE_FROM
    paths = []
    offset = -TAPE_LENGTH
    while offset < TAPE_LENGTH - slant:
        paths.append(
            polygon(
                [
                    diagonal(TAPE_FROM, offset + slant),
                    diagonal(TAPE_FROM, offset + slant + STRIPE_WIDTH),
                    diagonal(TAPE_TO, offset + STRIPE_WIDTH),
                    diagonal(TAPE_TO, offset),
                ]
            )
        )
        offset += STRIPE_STEP
    return "".join(paths)


HOUSE_PATH = rounded_polygon(HOUSE_VERTICES)
WINDOW_PATH = rounded_rect(*WINDOW_RECT)


def vector(paths, comment):
    body = "".join(
        f'\n    <path\n        android:fillColor="{color}"'
        + ('\n        android:fillType="evenOdd"' if even_odd else "")
        + f'\n        android:pathData="{data}"/>'
        for color, data, even_odd in paths
    )
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        f"<!-- {comment} Written by tools/logo/logo.py: do not edit. -->\n"
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:width="108dp"\n'
        '    android:height="108dp"\n'
        '    android:viewportWidth="108"\n'
        '    android:viewportHeight="108">'
        f"{body}\n</vector>\n"
    )


def svg(paths, background=None, circle=False):
    """SVG master; with `circle` the visible 72 units of a round launcher."""
    box = "18 18 72 72" if circle else "0 0 108 108"
    clip = (
        '<clipPath id="c"><circle cx="54" cy="54" r="36"/></clipPath>'
        if circle
        else ""
    )
    body = "".join(
        f'<path fill="{color}"'
        + (' fill-rule="evenodd"' if even_odd else "")
        + f' d="{data}"/>'
        for color, data, even_odd in paths
    )
    if background:
        body = f'<rect width="108" height="108" fill="{background}"/>' + body
    if circle:
        body = f'<g clip-path="url(#c)">{body}</g>'
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{box}">'
        f"<defs>{clip}</defs>{body}</svg>\n"
    )


def adaptive(foreground):
    return (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<!-- Launcher icon (docs/spec/stile.md, section 13). Written by\n"
        "     tools/logo/logo.py: do not edit. -->\n"
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        f'    <foreground android:drawable="@drawable/{foreground}"/>\n'
        f'    <monochrome android:drawable="@drawable/{foreground}_monochrome"/>\n'
        "</adaptive-icon>\n"
    )


COLORS = (
    '<?xml version="1.0" encoding="utf-8"?>\n'
    "<!-- Background of the launcher icon: primaryContainer of the Teal\n"
    "     palette (docs/spec/stile.md, section 13). Written by\n"
    "     tools/logo/logo.py: do not edit. -->\n"
    "<resources>\n"
    f'    <color name="ic_launcher_background">{BACKGROUND}</color>\n'
    "</resources>\n"
)


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def main():
    prod = [(HOUSE, HOUSE_PATH, False), (WINDOW, WINDOW_PATH, False)]
    dev = prod + [
        (TAPE_YELLOW, tape_band(), False),
        (TAPE_BLACK, tape_stripes(), False),
    ]
    mono_prod = [("#FFFFFFFF", HOUSE_PATH + WINDOW_PATH, True)]
    # In one colour the tape toggles the house: band and stripes cut it where
    # they cross it and fill the background elsewhere.
    mono_dev = [
        ("#FFFFFFFF", HOUSE_PATH + WINDOW_PATH + tape_band() + tape_stripes(), True)
    ]

    write(OUT / "logo-mark.svg", svg([("#00363C", HOUSE_PATH, False), (WINDOW, WINDOW_PATH, False)]))
    write(OUT / "launcher-prod.svg", svg(prod, BACKGROUND, circle=True))
    write(OUT / "launcher-dev.svg", svg(dev, BACKGROUND, circle=True))
    write(OUT / "launcher-prod-full.svg", svg(prod, BACKGROUND))
    write(OUT / "launcher-dev-full.svg", svg(dev, BACKGROUND))
    write(OUT / "monochrome-prod.svg", svg([("#000", HOUSE_PATH + WINDOW_PATH, True)]))
    write(
        OUT / "monochrome-dev.svg",
        svg([("#000", HOUSE_PATH + WINDOW_PATH + tape_band() + tape_stripes(), True)]),
    )

    for res, layers, mono, name in (
        (RES_PROD, prod, mono_prod, "prod"),
        (RES_DEV, dev, mono_dev, "dev"),
    ):
        write(
            res / "drawable" / "ic_launcher_foreground.xml",
            vector(
                [(c.replace("#", "#FF"), d, e) for c, d, e in layers],
                f"Foreground of the launcher icon of {name}.",
            ),
        )
        write(
            res / "drawable" / "ic_launcher_foreground_monochrome.xml",
            vector(mono, f"Monochrome launcher icon of {name}, tinted by the system."),
        )
        write(res / "mipmap-anydpi-v26" / "ic_launcher.xml", adaptive("ic_launcher_foreground"))
    write(RES_PROD / "values" / "ic_launcher_colors.xml", COLORS)


if __name__ == "__main__":
    main()
