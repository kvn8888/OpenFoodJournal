#!/usr/bin/env python3
"""Merge per-appearance screenshot galleries into the single gallery layout.

Generate Screenshots captures light and dark on separate runners at the same
time. Each part is a complete gallery for one appearance (PNG files, optional
MP4, manifest.json, index.html). This writes one gallery with the combined
manifest and index, exactly as a single-runner capture would have produced.
Usage: merge-screenshot-galleries.py OUTPUT PART_DIR [PART_DIR ...]
"""
import importlib.util
import json
import shutil
import sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("screenshots", Path(__file__).with_name("generate-screenshots.py"))
core = importlib.util.module_from_spec(spec)
spec.loader.exec_module(core)


def merge(output, parts):
    output.mkdir(parents=True, exist_ok=False)
    manifests = []
    for part in parts:
        manifest_path = part / "manifest.json"
        if not manifest_path.exists():
            raise SystemExit(f"Missing manifest in {part}")
        manifest = json.loads(manifest_path.read_text())
        manifests.append(manifest)
        for item in manifest["images"] + manifest.get("videos", []):
            source = (part / item["file"]).resolve()
            if not source.is_relative_to(part.resolve()) or (output / item["file"]).exists():
                raise SystemExit(f"Unsafe or duplicate gallery file {item['file']}")
            shutil.copy2(source, output / item["file"])
    if len({m["commit"] for m in manifests}) != 1 or len({m["device"] for m in manifests}) != 1:
        raise SystemExit("Gallery parts come from different commits or devices")
    order = {"light": 0, "dark": 1}
    merged = dict(manifests[0])
    merged["appearances"] = sorted({a for m in manifests for a in m["appearances"]}, key=order.get)
    screen_order = {screen: index for index, screen in enumerate(merged["screens"])}
    merged["images"] = sorted((i for m in manifests for i in m["images"]),
                              key=lambda i: (order.get(i["appearance"], 9), screen_order.get(i["screen"], 99)))
    merged["videos"] = [v for m in manifests for v in m.get("videos", [])]
    merged["tests"] = {k: v for m in manifests for k, v in m.get("tests", {}).items()}
    merged["complete"] = all(m["complete"] for m in manifests) and \
        len(merged["images"]) == len(merged["screens"]) * len(merged["appearances"])
    merged["parallelAppearances"] = True
    core.write_gallery(output, merged)
    return merged


if __name__ == "__main__":
    result = merge(Path(sys.argv[1]), [Path(p) for p in sys.argv[2:]])
    print(json.dumps({k: result[k] for k in ("complete", "appearances", "screens")}))
    if not result["complete"]:
        sys.exit(1)
