"""Generate the Binary app icons as SVG.

The mark is a binary star: two stars sharing one circular orbit, on opposite sides. The orbit
is drawn faintly; the stars are solid. Each star copies the satellite on the orange Warhound
icon: centred on the orbit line, with a radius of 0.64 x the orbit's stroke, at 45 degrees
(the second star mirrors it at 225 degrees). The rest follows the Warhound house style: heavy
round strokes, a light-to-deep gradient, and a dark background with a soft glow of the accent.

    python3 Design/icon/generate.py /tmp/icons      # writes SVGs
    node Design/icon/render.js /tmp/icons           # renders each SVG to a 1024px PNG

Copy the PNGs into the asset catalogs as listed in README.md.
"""
import math
import os
import sys

S = 1024

STROKE = 0.101 * S        # orbit stroke, matching the other Warhound icons (about 10% of the icon)
STAR_RADIUS = 0.639       # star radius as a share of STROKE (measured from the orange icon's satellite)
STAR_ANGLES = (45, 225)   # degrees, counter-clockwise from the right; the second mirrors the first
ORBIT_OPACITY = 0.38      # the orbit is faint so the two stars carry the mark
FILL = 0.74               # share of the canvas the mark spans
WATCH_MARGIN = 0.43       # Watch icons are cropped to a circle; keep the mark within this radius (share of S)

EDGE = '#14151B'
MID = '#1C1C26'
VIOLET = dict(light='#C4A6FF', deep='#7448EE', star='#9E6BFA', glow='#3A2A66')

ACCENTS = {'Orange': 0xFA7A2E, 'Ember': 0xEB4742, 'Gold': 0xF5BD38, 'Lime': 0x8FD93D, 'Mint': 0x3DD69E,
           'Teal': 0x2EB8D1, 'Blue': 0x3D85FA, 'Pink': 0xF25794, 'Silver': 0xC7CCD6}


def _rgb(value):
    return ((value >> 16) & 255, (value >> 8) & 255, value & 255)


def _hex(rgb):
    return '#%02X%02X%02X' % tuple(max(0, min(255, round(c))) for c in rgb)


def _mix(a, b, t):
    return tuple(x + (y - x) * t for x, y in zip(a, b))


def accent_palette(value):
    """Same recipe as violet: a lighter top fading to a deeper accent, solid stars in the accent itself."""
    base = _rgb(value)
    return dict(light=_hex(_mix(base, (255, 255, 255), 0.4)),
                deep=_hex(_mix(base, (0, 0, 0), 0.12)),
                star=_hex(base),
                glow=_hex(_mix(_rgb(0x1C1C26), base, 0.22)))


def geometry(fill=FILL, circle=None):
    """Orbit centreline radius and star radius in pixels, sized so the mark spans `fill` of the canvas
    or, for the Watch, so its furthest point sits `circle` of the canvas from the centre."""
    star = STAR_RADIUS * STROKE
    if circle is not None:
        # Measured radially, a star reaches further from the centre than the ring does.
        orbit = circle * S - max(STROKE / 2, star)
    else:
        # The stars sit at 45 degrees, so the ring alone sets the width and height of the mark.
        orbit = fill * S / 2 - STROKE / 2
    return orbit, star


def svg(palette, background=True, tinted=False, fill=FILL, circle=None):
    orbit, star = geometry(fill, circle)
    c = S / 2
    light, deep, star_colour = palette['light'], palette['deep'], palette['star']
    if tinted:  # iOS tints greyscale artwork
        light, deep, star_colour = '#FFFFFF', '#B8B8B8', '#FFFFFF'
    stars = ''.join(
        f'<circle cx="{c + orbit * math.cos(math.radians(a)):.1f}" cy="{c - orbit * math.sin(math.radians(a)):.1f}" '
        f'r="{star:.1f}" fill="{star_colour}"/>' for a in STAR_ANGLES)
    defs = (f'<linearGradient id="orbit" gradientUnits="userSpaceOnUse" x1="0" y1="{c - orbit}" x2="0" y2="{c + orbit}">'
            f'<stop offset="0" stop-color="{light}"/><stop offset="1" stop-color="{deep}"/></linearGradient>')
    back = ''
    if background:
        defs += (f'<radialGradient id="bg" cx="50%" cy="48%" r="70%"><stop offset="0" stop-color="{palette["glow"]}"/>'
                 f'<stop offset=".55" stop-color="{MID}"/><stop offset="1" stop-color="{EDGE}"/></radialGradient>')
        back = f'<rect width="{S}" height="{S}" fill="url(#bg)"/>'
    ring = (f'<circle cx="{c}" cy="{c}" r="{orbit:.1f}" fill="none" stroke="url(#orbit)" '
            f'stroke-width="{STROKE:.1f}" stroke-opacity="{ORBIT_OPACITY}"/>')
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {S} {S}" width="{S}" height="{S}">'
            f'<defs>{defs}</defs>{back}{ring}{stars}</svg>')


def main(out):
    os.makedirs(out, exist_ok=True)
    files = {
        'binary-default.svg': svg(VIOLET),
        'binary-dark.svg': svg(VIOLET, background=False),
        'binary-tinted.svg': svg(VIOLET, background=False, tinted=True),
        'watch.svg': svg(VIOLET, circle=WATCH_MARGIN),
    }
    for name, value in ACCENTS.items():
        files[f'alt-{name}.svg'] = svg(accent_palette(value))
    for name, text in files.items():
        with open(os.path.join(out, name), 'w') as f:
            f.write(text)
    orbit, star = geometry()
    print(f'wrote {len(files)} SVGs to {out}')
    print(f'phone: mark spans {FILL:.0%}, orbit stroke {STROKE / S:.1%}, star diameter {2 * star / S:.1%}')
    w_orbit, _ = geometry(circle=WATCH_MARGIN)
    print(f'watch: mark spans {2 * (w_orbit + STROKE / 2) / S:.0%}, furthest point {WATCH_MARGIN:.0%} of the icon from centre')


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'icons')
