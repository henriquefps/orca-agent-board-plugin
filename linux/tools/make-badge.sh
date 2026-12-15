#!/bin/sh
# The notification badge (linux/web/icons/badge-96.png): Android draws it in the notification's small-icon circle and
# the status bar from its alpha only. The Orca Agents glyph (mac/resources/glyph.svg) as a white silhouette (every
# shape at full opacity, as the hfps-kit's Android monochrome) on transparent, its widest side 80 of 96 px (Material's
# 20 dp live area on a 24 dp status-bar icon). Needs rsvg-convert (librsvg). Run from the repo root.
set -eu
out=linux/web/icons/badge-96.png
# The glyph's ink is x 25.675–102.325, y 26.976–101.024 (128 units): scaled by 80/76.65 and centred on 48,48.
body=$(sed -n '/<path\|<rect/p' mac/resources/glyph.svg | sed 's/ opacity="[0-9.]*"//; s/currentColor/#fff/')
printf '%s\n' '<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 96 96">' \
  '<g transform="translate(48 48) scale(1.04371) translate(-64 -64)">' "$body" '</g></svg>' |
  rsvg-convert -w 96 -h 96 -o "$out"
echo "wrote $out"
