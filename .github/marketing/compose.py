#!/usr/bin/env python3
"""Compose App Store marketing PNGs from unedited simulator captures.

Usage: compose.py CAPTURES_DIR FONTS_DIR OUTPUT_DIR

CAPTURES_DIR holds captures-phone/ and captures-pad/ (each with manifest.json
and raw/*.png from capture.py). Every app pixel comes from those PNGs. The
only operations applied to a capture are: a lossless 90-degree rotation when
the simulator stored a landscape frame in its portrait framebuffer, uniform
downscaling (Lanczos), and a rounded-corner mask matching the display corner.
No pixel inside the app UI is painted, cloned, recoloured or removed.
"""

import hashlib
import html
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

# ---------------------------------------------------------------- storyboard
# One narrative for both device families. `eyebrow` names the real tab or
# flow shown, so a caption never claims a screen the capture does not show.
STORY = [
    {"id": "01-journal", "eyebrow": "JOURNAL",
     "headline": "Your whole day,\nat a glance.",
     "phone": {"shot": "journal", "sub": "Meals, calories and every macro you track, in one Journal."},
     "pad": {"shot": "journal", "sub": "Meals on the left. What is left for today on the right."}},
    # Shelf copy describes what the engine does (today's goals plus weekly
    # pace), not "fits": its 1.5-serving pick can exceed today's goal alone.
    {"id": "02-shelf", "eyebrow": "SHELF",
     "headline": "Good fits from\nfoods on your Shelf.",
     "phone": {"shot": "saved-foods", "sub": "Shelf ranks foods you keep against today's goals and your weekly pace."},
     "pad": {"shot": "saved-foods", "sub": "Ranked against today's goals and your weekly pace."}},
    {"id": "03-saved-foods", "eyebrow": "SAVED FOODS",
     "headline": "Know what a food adds\nbefore you log it.",
     "phone": {"shot": "log-food", "sub": "Pick a serving and see the day's total update."},
     "pad": {"shot": "log-food", "sub": "Pick a serving and see the day's total update."}},
    {"id": "04-history", "eyebrow": "HISTORY",
     "headline": "Spot the trend,\nnot just today.",
     "phone": {"shot": "history", "sub": "Calendar rings show how each day compared with your goals."},
     "pad": {"shot": "history", "sub": "Calendar and weekly trend, side by side."}},
    {"id": "05-assistant", "eyebrow": "ASSISTANT",
     "headline": "Ask about\nwhat you ate.",
     "phone": {"shot": "assistant", "sub": "Chat about your journal using your own AI provider key."},
     # iPad: no Assistant chat frame. At full-screen 13-inch widths the app
     # always shows its thread column, which marketing must not show.
     "pad": {"shot": "journal-protein-by-meal", "eyebrow": "JOURNAL", "slug": "protein-by-meal",
             "headline": "See where your\nprotein came from.",
             "sub": "Tap a meal to jump to it. Switch nutrients in the overview."}},
    {"id": "06-first-log", "eyebrow": "FIRST LOG",
     "headline": "Practice your\nfirst log.",
     "phone": {"shot": "firstlog-logged", "sub": "Try the + button with sample foods. Practice entries are not saved."},
     "pad": {"shot": "firstlog-logged", "sub": "Try the + button with sample foods. Practice entries are not saved."}},
    {"id": "07-assistant-setup", "eyebrow": "ASSISTANT SETUP",
     "headline": "One AI setup for\nchat and scanning.",
     "phone": {"shot": "firstlog-assistant-setup", "sub": "Add your provider key once, during setup or later in Settings."},
     "pad": {"shot": "firstlog-assistant-setup", "sub": "Add your provider key once, during setup or later in Settings."}},
]

# App Store Connect accepted sizes (asc screenshots sizes --all, checked 2026-11-29):
# APP_IPHONE_69 1320x2868 portrait; APP_IPAD_PRO_3GEN_129 2064x2752 portrait.
# iPad is portrait: 13-inch portrait shows the four top tabs with the sidebar
# closed (Kevin, 2026-11-29) and still uses the wide Design A layout.
CANVAS = {"phone": (1320, 2868), "pad": (2064, 2752)}
# Display corner radius in screenshot pixels at native capture width, approximate.
SCREEN_RADIUS = {"phone": 55 * 3, "pad": 18 * 2}
NATIVE_WIDTH = {"phone": 1320, "pad": 2064}

INK = (20, 18, 16)
SUB = (88, 80, 72)
PAPER_TOP = (253, 248, 241)
PAPER_BOTTOM = (246, 236, 224)
BEZEL = (24, 24, 26)
ACCENTS = {  # OFJ macro colours, used only as small brand marks outside the app
    "01-journal": (255, 149, 0), "02-shelf": (52, 199, 89), "03-saved-foods": (0, 122, 255),
    "04-history": (52, 199, 89), "05-assistant": (0, 122, 255), "06-first-log": (255, 149, 0),
    "07-assistant-setup": (128, 112, 230),
}


def font(fonts, name, size):
    return ImageFont.truetype(str(fonts / name), size)


def vertical_gradient(size, top, bottom):
    w, h = size
    strip = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(1, h - 1)
        strip.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return strip.resize((w, h))


def load_capture(path, kind):
    image = Image.open(path)
    image.load()
    if image.size != (NATIVE_WIDTH[kind], CANVAS[kind][1] if kind == "pad" else 2868):
        raise ValueError(f"{path}: unexpected capture size {image.size}")
    return image.convert("RGB"), False


def rounded_mask(size, radius):
    scale = 4
    big = Image.new("L", (size[0] * scale, size[1] * scale), 0)
    ImageDraw.Draw(big).rounded_rectangle((0, 0, big.width - 1, big.height - 1), radius * scale, fill=255)
    return big.resize(size, Image.Resampling.LANCZOS)


def device(shot, kind):
    """Return an RGBA device: the unedited capture inside a neutral bezel."""
    sw, sh = shot.size
    bezel = round(sw * (0.022 if kind == "phone" else 0.016))
    radius_screen = SCREEN_RADIUS[kind] * sw / NATIVE_WIDTH[kind]
    radius_outer = radius_screen + bezel
    frame = Image.new("RGBA", (sw + 2 * bezel, sh + 2 * bezel), (0, 0, 0, 0))
    body = rounded_mask(frame.size, radius_outer)
    frame.paste(Image.new("RGBA", frame.size, BEZEL + (255,)), (0, 0), body)
    frame.paste(shot, (bezel, bezel), rounded_mask(shot.size, radius_screen))
    return frame


def shadow(size, radius, blur, alpha):
    pad = blur * 3
    layer = Image.new("L", (size[0] + 2 * pad, size[1] + 2 * pad), 0)
    ImageDraw.Draw(layer).rounded_rectangle((pad, pad, pad + size[0], pad + size[1]), radius, fill=alpha)
    return layer.filter(ImageFilter.GaussianBlur(blur)), pad


def wrap(draw, text, face, width):
    words, lines, line = text.split(), [], ""
    for word in words:
        trial = f"{line} {word}".strip()
        if draw.textlength(trial, font=face) <= width or not line:
            line = trial
        else:
            lines.append(line)
            line = word
    lines.append(line)
    return lines


def compose_one(item, kind, shot, fonts):
    W, H = CANVAS[kind]
    canvas = vertical_gradient((W, H), PAPER_TOP, PAPER_BOTTOM).convert("RGBA")
    draw = ImageDraw.Draw(canvas)
    accent = ACCENTS[item["id"]]
    spec = item[kind]

    if kind == "phone":
        margin, top, head_size, sub_size, sub_lines_max, after_head = 96, 150, 116, 46, 2, 22
        device_width = 1060
    else:
        margin, top, head_size, sub_size, sub_lines_max, after_head = 150, 150, 132, 54, 2, 24
        device_width = 1640
    eyebrow_f = font(fonts, "Inter-Bold.ttf", 40 if kind == "phone" else 46)
    text_width = W - 2 * margin
    lines_of = lambda s: s[kind].get("headline", s["headline"]).split("\n")
    head_lines = lines_of(item)
    # One headline size for the whole family: shrink only if the longest line
    # in the set would not fit.
    while True:
        head_f = font(fonts, "InterDisplay-Black.ttf", head_size)
        if max(draw.textlength(l, font=head_f) for s in STORY for l in lines_of(s)) <= text_width:
            break
        head_size -= 2
    sub_f = font(fonts, "Inter-Medium.ttf", sub_size)

    # Eyebrow: accent bar + label.
    y = top
    bar_h = 14
    draw.rounded_rectangle((margin, y + 12, margin + 64, y + 12 + bar_h), bar_h // 2, fill=accent)
    draw.text((margin + 88, y), spec.get("eyebrow", item["eyebrow"]), font=eyebrow_f, fill=SUB)
    y += 92
    line_gap = round(head_size * 1.06)
    for line in head_lines:
        draw.text((margin, y), line, font=head_f, fill=INK)
        y += line_gap
    y += after_head
    sub_gap = round(sub_size * 1.34)
    sub_lines = wrap(draw, spec["sub"], sub_f, text_width)
    if len(sub_lines) > sub_lines_max:
        raise ValueError(f"{kind} {item['id']}: subline needs {len(sub_lines)} lines")
    for line in sub_lines:
        draw.text((margin, y), line, font=sub_f, fill=SUB)
        y += sub_gap
    # Fixed text-block height, so every device in a family sits at the same place.
    text_bottom = top + 92 + line_gap * 2 + after_head + sub_gap * sub_lines_max

    # Device: scale the capture uniformly to fit, then frame it.
    gap = 64 if kind == "phone" else 72
    min_bottom = 72 if kind == "phone" else 96
    dy = text_bottom + gap
    bezel_ratio = 0.022 if kind == "phone" else 0.016
    fit_width = (H - dy - min_bottom) / (shot.height / shot.width + 2 * bezel_ratio)
    device_width = int(min(device_width, fit_width))
    scale = device_width / shot.width
    scaled = shot.resize((device_width, round(shot.height * scale)), Image.Resampling.LANCZOS)
    dev = device(scaled, kind)
    bottom_margin = H - (dy + dev.height)
    if bottom_margin < 40:
        raise ValueError(f"{kind} {item['id']}: device overflows canvas by {40 - bottom_margin}px")
    dx = (W - dev.width) // 2
    blur = 48 if kind == "phone" else 56
    sh, pad = shadow(dev.size, round(dev.width * 0.06), blur, 70)
    canvas.paste((40, 28, 16, 255), (dx - pad, dy - pad + 24), sh)
    canvas.alpha_composite(dev, (dx, dy))
    return canvas.convert("RGB"), {"scale": round(scale, 4), "deviceTop": dy, "bottomMargin": bottom_margin}


def main():
    captures, fonts, out = (Path(p) for p in sys.argv[1:4])
    out.mkdir(parents=True, exist_ok=True)
    report = {"canvas": CANVAS, "items": []}
    for kind, folder in (("phone", "iphone-6.9"), ("pad", "ipad-13")):
        src = captures / f"captures-{kind}"
        manifest = json.loads((src / "manifest.json").read_text())
        hashes = {Path(i["file"]).stem: i["sha256"] for i in manifest["images"]}
        target = out / folder
        target.mkdir(exist_ok=True)
        for index, item in enumerate(STORY, start=1):
            name = item[kind]["shot"]
            raw = src / "raw" / f"{name}.png"
            data = raw.read_bytes()
            digest = hashlib.sha256(data).hexdigest()
            if hashes.get(name) != digest:
                raise ValueError(f"{raw} does not match its capture manifest")
            shot, rotated = load_capture(raw, kind)
            image, geometry = compose_one(item, kind, shot, fonts)
            filename = f"{index:02d}-{item[kind].get('slug', item['id'][3:])}.png"
            path = target / filename
            image.save(path, optimize=True)
            check = Image.open(path)
            report["items"].append({
                "kind": kind, "file": f"{folder}/{filename}", "size": list(check.size),
                "mode": check.mode, "bytes": path.stat().st_size,
                "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
                "headline": item[kind].get("headline", item["headline"]).replace("\n", " "), "sub": item[kind]["sub"],
                "source": {"capture": f"captures-{kind}/raw/{name}.png", "sha256": digest,
                           "pixels": [shot.width, shot.height], "rotated90": rotated,
                           "sourceCommit": manifest["sourceCommit"], "appTree": manifest["appTree"],
                           "device": manifest["device"], "runtime": manifest.get("runtime"),
                           "run": manifest.get("run", {}).get("GITHUB_RUN_ID")},
                **geometry})
    (out / "compose-report.json").write_text(json.dumps(report, indent=2) + "\n")
    contact_sheets(out, report)


def contact_sheets(out, report):
    for kind, folder, cols, thumb_w in (("phone", "iphone-6.9", 4, 300), ("pad", "ipad-13", 4, 300)):
        items = [i for i in report["items"] if i["kind"] == kind]
        thumbs = []
        for i in items:
            im = Image.open(out / i["file"]).convert("RGB")
            thumbs.append(im.resize((thumb_w, round(im.height * thumb_w / im.width)), Image.Resampling.LANCZOS))
        gap = 16
        th = thumbs[0].height
        rows = (len(thumbs) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * thumb_w + (cols + 1) * gap, rows * th + (rows + 1) * gap), (236, 232, 226))
        for n, t in enumerate(thumbs):
            sheet.paste(t, (gap + (n % cols) * (thumb_w + gap), gap + (n // cols) * (th + gap)))
        sheet.save(out / f"contact-{folder}.jpg", quality=82, optimize=True, progressive=True)
    cards = []
    for i in report["items"]:
        cards.append(f'<figure class="{i["kind"]}"><a href="{html.escape(i["file"])}"><img loading="lazy" '
                     f'src="{html.escape(i["file"])}" alt="{html.escape(i["headline"])}"></a>'
                     f'<figcaption>{html.escape(i["file"])} · {i["size"][0]}×{i["size"][1]} · '
                     f'{i["bytes"] // 1024} KB</figcaption></figure>')
    page = ('<!doctype html><html lang="en"><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width,initial-scale=1">'
            '<title>OFJ store artwork</title><style>'
            'body{font:15px -apple-system,system-ui,sans-serif;margin:0;padding:16px;background:#f3efe9;color:#1a1714}'
            'h2{margin:24px 0 8px}.grid{display:grid;gap:12px;grid-template-columns:repeat(auto-fill,minmax(150px,1fr))}'
            '.grid.pad{grid-template-columns:repeat(auto-fill,minmax(180px,1fr))}'
            'img{width:100%;height:auto;display:block;border-radius:8px}figure{margin:0}'
            'figcaption{font-size:12px;color:#6b6259;padding:4px 0;overflow-wrap:anywhere}</style>'
            '<h1>OFJ App Store artwork (draft, not uploaded)</h1>'
            '<p><img src="contact-iphone-6.9.jpg" alt="iPhone contact sheet" style="max-width:640px"></p>'
            '<h2>iPhone 6.9″ · 1320×2868</h2><div class="grid">'
            + "".join(c for c in cards if 'class="phone"' in c) +
            '</div><h2>iPad 13″ · 2064×2752</h2><div class="grid pad">'
            + "".join(c for c in cards if 'class="pad"' in c) + '</div></html>')
    (out / "index.html").write_text(page)


if __name__ == "__main__":
    main()
