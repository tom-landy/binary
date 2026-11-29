# App icon

The Binary mark is a binary star: two stars sharing one circular orbit, on opposite sides. The orbit
is faint; the two stars are solid. Each star copies the satellite on the orange Warhound icon
(centred on the orbit line, radius 0.64 x the stroke, at 45 degrees), and the second mirrors it.
It follows the Warhound house style: heavy round strokes about 10% of the icon wide, a
light-to-deep gradient, and a dark background with a soft glow of the accent colour.
`mark-source.png` is the original artwork, kept for reference.

`generate.py` holds the geometry and colours as settings at the top. `FILL` sets how much of the
icon the mark spans (currently 74%); the Watch icon is sized separately so its circular crop
never clips the mark. `measure_icon.py` checks a rendered 1024px PNG against the size spec
(`--watch` for the Watch icon).

Run from the repository root. `render.js` needs Node with Playwright and Chromium.

```bash
python3 Design/icon/generate.py /tmp/icons
```

```bash
node Design/icon/render.js /tmp/icons
```

Then copy the PNGs:

| File | Destination |
| --- | --- |
| `binary-default.png`, `binary-dark.png`, `binary-tinted.png` | `App/Assets.xcassets/AppIcon.appiconset/` |
| `alt-<Accent>.png` | `App/Assets.xcassets/AppIcon-<Accent>.appiconset/icon.png` |
| `watch.png` | `Watch/Assets.xcassets/AppIcon.appiconset/icon.png` |
