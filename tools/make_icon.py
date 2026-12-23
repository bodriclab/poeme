#!/usr/bin/env python3
"""Génère l'icône de l'appli (lettre « P » sur papier, bordeaux) dans les mipmaps Android."""
import sys
from PIL import Image, ImageDraw, ImageFont
FONT = sys.argv[1]
RES = sys.argv[2]
def render(size):
    S = 1024
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((0, 0, S - 1, S - 1), radius=230, fill=(122, 46, 38, 255))
    d.rounded_rectangle((64, 64, S - 65, S - 65), radius=180, outline=(246, 240, 225, 255), width=10)
    f = ImageFont.truetype(FONT, 760)
    bbox = d.textbbox((0, 0), 'P', font=f)
    w, h = bbox[2] - bbox[0], bbox[3] - bbox[1]
    d.text(((S - w) / 2 - bbox[0], (S - h) / 2 - bbox[1] - 20), 'P', font=f, fill=(246, 240, 225, 255))
    d.line((300, 820, 724, 820), fill=(246, 240, 225, 255), width=12)
    return img.resize((size, size), Image.LANCZOS)
for name, px in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
    render(px).save(f'{RES}/mipmap-{name}/ic_launcher.png')
render(512).save('/tmp/poeme_icon_512.png')
