"""Draws the Hometivi icon set: a house whose front is a TV screen.

Run from the repo root:  python3 assets/icon/gen_hometivi.py
Writes the in-app logos (assets/icon, assets/remote) and every Android
launcher icon, adaptive-icon layer and TV banner, so no other tool is needed.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[2]
RES = ROOT / "android/app/src/main/res"
SS = 4  # draw 4x larger, then shrink: smooth edges

BG_TOP = (18, 74, 84)
BG_BOTTOM = (8, 30, 36)
HOUSE = (255, 128, 92)
SCREEN = (10, 34, 40)
PLAY = (255, 255, 255)
ALPHA_BG_TOP = (84, 46, 120)
ALPHA_BG_BOTTOM = (36, 18, 56)


def gradient(size, top, bottom):
    w, h = size
    img = Image.new("RGB", (w, h))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(round(a + (b - a) * t) for a, b in zip(top, bottom))
        d.line([(0, y), (w, y)], fill=c)
    return img


def glyph(size):
    """The house + TV on a transparent square of `size` pixels."""
    s = size * SS
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    u = s / 1024

    def p(x, y):
        return (x * u, y * u)

    # Roof: a thick chevron with round ends.
    w = round(86 * u)
    roof = [p(150, 500), p(512, 178), p(874, 500)]
    d.line(roof, fill=HOUSE, width=w, joint="curve")
    r = w / 2
    for x, y in (roof[0], roof[2]):
        d.ellipse([x - r, y - r, x + r, y + r], fill=HOUSE)
    # Body.
    d.rounded_rectangle([*p(250, 440), *p(774, 846)], radius=70 * u, fill=HOUSE)
    # The TV screen in the front.
    d.rounded_rectangle([*p(318, 520), *p(706, 778)], radius=42 * u, fill=SCREEN)
    # Play button.
    cx, cy = 520, 649
    d.polygon([p(cx - 52, cy - 72), p(cx - 52, cy + 72), p(cx + 72, cy)], fill=PLAY)
    return img.resize((size, size), Image.LANCZOS)


def shadowed(g):
    sh = Image.new("RGBA", g.size, (0, 0, 0, 0))
    sh.paste((0, 0, 0, 110), mask=g.split()[3])
    sh = sh.filter(ImageFilter.GaussianBlur(g.size[0] / 60))
    out = Image.new("RGBA", g.size, (0, 0, 0, 0))
    out.alpha_composite(sh, (0, round(g.size[0] / 70)))
    out.alpha_composite(g)
    return out


def flat_icon(size, top=BG_TOP, bottom=BG_BOTTOM, rounded=True):
    bg = gradient((size, size), top, bottom).convert("RGBA")
    g = shadowed(glyph(round(size * 0.84)))
    off = (size - g.size[0]) // 2
    bg.alpha_composite(g, (off, off - round(size * 0.02)))
    if not rounded:
        return bg.convert("RGB")
    mask = Image.new("L", (size * SS, size * SS), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, size * SS - 1, size * SS - 1], radius=size * SS * 0.22, fill=255)
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(bg, (0, 0), mask.resize((size, size), Image.LANCZOS))
    return out


def font(px):
    path = "/usr/share/fonts/truetype/google-fonts/ofl/roboto/Roboto[wdth,wght].ttf"
    try:
        f = ImageFont.truetype(path, px)
        try:
            f.set_variation_by_axes([700, 100])
        except Exception:
            pass
        return f
    except OSError:
        return ImageFont.truetype(
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", px)


def banner(w, h, label="Hometivi", top=BG_TOP, bottom=BG_BOTTOM):
    img = gradient((w, h), top, bottom).convert("RGBA")
    g = shadowed(glyph(round(h * 0.62)))
    img.alpha_composite(g, (round(w * 0.07), (h - g.size[1]) // 2))
    d = ImageDraw.Draw(img)
    f = font(round(h * 0.2))
    x = round(w * 0.07) + g.size[0] + round(w * 0.04)
    box = d.textbbox((0, 0), label, font=f)
    while x + box[2] > w * 0.95 and f.size > 10:
        f = font(f.size - 2)
        box = d.textbbox((0, 0), label, font=f)
    d.text((x, (h - (box[3] + box[1])) / 2), label, font=f, fill=(255, 255, 255))
    return img.convert("RGB")


def main():
    icon_dir = ROOT / "assets/icon"
    flat_icon(1024, rounded=False).save(icon_dir / "icon_flat.png")
    gradient((1024, 1024), BG_TOP, BG_BOTTOM).save(icon_dir / "icon_background.png")
    glyph(1024).save(icon_dir / "icon_foreground.png")
    banner(1672, 941).save(icon_dir / "logo_source.png")
    banner(1280, 720).save(icon_dir / "tv_banner.png")
    flat_icon(192, rounded=False).save(ROOT / "assets/remote/icon.png")

    densities = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}
    for name, k in densities.items():
        launcher = round(48 * k)
        layer = round(108 * k)
        flat_icon(launcher).save(RES / f"mipmap-{name}/vespertv_launcher.png")
        flat_icon(launcher, ALPHA_BG_TOP, ALPHA_BG_BOTTOM).save(
            RES / f"mipmap-{name}/vespertv_alpha_launcher.png")
        d = RES / f"drawable-{name}"
        glyph(layer).save(d / "ic_launcher_foreground.png")
        gradient((layer, layer), BG_TOP, BG_BOTTOM).save(d / "ic_launcher_background.png")
        gradient((layer, layer), ALPHA_BG_TOP, ALPHA_BG_BOTTOM).save(
            d / "ic_launcher_alpha_background.png")
        bw, bh = round(320 * k), round(180 * k)
        banner(bw, bh).save(d / "vespertv_banner.png")
        banner(bw, bh, "Hometivi Alpha", ALPHA_BG_TOP, ALPHA_BG_BOTTOM).save(
            d / "vespertv_alpha_banner.png")


if __name__ == "__main__":
    main()
