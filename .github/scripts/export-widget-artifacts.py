#!/usr/bin/env python3
"""Export only named, exact-size synthetic widget render attachments."""
import hashlib
import html
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys

SIZES = {
    "journalDesk": (1014, 1062), "weekPlanner": (1014, 1062),
    "nutritionExplorer": (1014, 1062),
    "dateCard": (1014, 474), "journalShortcuts": (1014, 474),
    "weekStrip": (1014, 474), "nutrientReview": (1014, 474),
    "reflection": (1014, 474), "miniJournal": (474, 474),
    "miniSavedFoods": (474, 474),
    "dataActivityLarge": (1014, 1062), "dataOverviewLarge": (1014, 1062),
    "dataNutrientLarge": (1014, 1062), "dataActivityMedium": (1014, 474),
    "dataOverviewMedium": (1014, 474), "dataNutrientMedium": (1014, 474),
    "dataMealsMedium": (1014, 474), "dataHistoryMedium": (1014, 474),
    "dataActivitySmall": (474, 474), "dataNutrientSmall": (474, 474),
}


def export(source, output):
    expected = {(design, theme) for design in SIZES for theme in ("light", "dark")}
    seen = set()
    hashes = set()
    records = []
    output.mkdir(parents=True, exist_ok=False)
    for test in json.loads((source / "manifest.json").read_text()):
        for attachment in test["attachments"]:
            match = re.search(r"widget--([A-Za-z]+)--(light|dark)(?![a-z])",
                              attachment["suggestedHumanReadableName"])
            if not match:
                continue
            design, theme = match.groups()
            key = design, theme
            if key not in expected or key in seen:
                raise ValueError(f"Unexpected or duplicate widget {key}")
            png = (source / attachment["exportedFileName"]).resolve()
            if not png.is_relative_to(source.resolve()):
                raise ValueError("Attachment path escaped export")
            data = png.read_bytes()
            if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 24:
                raise ValueError(f"Invalid PNG {key}")
            width, height = int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
            if (width, height) != SIZES[design]:
                raise ValueError(f"Wrong PNG size {key}: {width} x {height}")
            digest = hashlib.sha256(data).hexdigest()
            if digest in hashes:
                raise ValueError(f"Duplicate artwork {key}")
            hashes.add(digest)
            seen.add(key)
            filename = f"{design}-{theme}.png"
            shutil.copyfile(png, output / filename)
            records.append(dict(design=design, appearance=theme, file=filename,
                                width=width, height=height, sha256=digest))
    if seen != expected:
        raise ValueError(f"Missing widget images: {expected - seen}")
    records.sort(key=lambda record: (list(SIZES).index(record["design"]), record["appearance"]))
    metadata = dict(commit=subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
                    fixture="2026-12-02T12:00:00Z", kind="shared SwiftUI content render; not SpringBoard",
                    images=records)
    (output / "manifest.json").write_text(json.dumps(metadata, indent=2) + "\n")
    cards = "\n".join(
        f'<figure><a href="{html.escape(record["file"])}"><img src="{html.escape(record["file"])}" '
        f'alt="{html.escape(record["design"])} {record["appearance"]}"></a>'
        f'<figcaption>{html.escape(record["design"])} · {record["appearance"]} · '
        f'{record["width"]} × {record["height"]}</figcaption></figure>'
        for record in records
    )
    (output / "index.html").write_text(
        '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" '
        'content="width=device-width,initial-scale=1"><title>OFJ widget designs</title>'
        '<style>body{font:16px system-ui;background:#f2f2f4;color:#171719;padding:24px;}'
        'main{max-width:1200px;margin:auto}.grid{display:grid;grid-template-columns:repeat(auto-fit,'
        'minmax(240px,1fr));gap:20px}figure{margin:0}img{max-width:100%;height:auto}'
        'figcaption{margin:8px 0 16px;color:#555}</style><main><h1>OpenFoodJournal widget designs</h1>'
        '<p>Ten quick-launch layouts and ten journal-data examples · Light and Dark · labeled synthetic fixture · no private data. '
        'Actual system widget margins and rendering require device UAT.</p>'
        f'<div class="grid">{cards}</div></main></html>'
    )


if __name__ == "__main__":
    export(Path(sys.argv[1]), Path(sys.argv[2]))
