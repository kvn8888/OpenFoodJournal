#!/usr/bin/env python3
"""Experimental (exp-turbo): capture light and dark galleries concurrently.

Reuses the export, validation and gallery code from
.github/scripts/generate-screenshots.py, but runs each appearance on its own
pre-booted simulator at the same time. Expects RUNNER_TEMP to hold
ScreenshotDerivedData/Build/Products and the ready file written by
sim-boot.sh.
"""
import concurrent.futures
import datetime
import importlib.util
import json
import os
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location("screenshots", REPO / ".github/scripts/generate-screenshots.py")
core = importlib.util.module_from_spec(spec)
spec.loader.exec_module(core)


def main():
    temporary = Path(os.environ["RUNNER_TEMP"])
    ready_file = Path(sys.argv[1])
    selected = core.screen_selections(os.environ.get("SCREENSHOT_SCREENS", "all"))
    tests = core.selected_tests(selected)
    output = temporary / "screenshot-gallery"
    diagnostics = temporary / "screenshot-diagnostics"
    output.mkdir(parents=True, exist_ok=False)
    diagnostics.mkdir(parents=True, exist_ok=True)

    wait_start = time.monotonic()
    while not ready_file.exists():
        if time.monotonic() - wait_start > 900:
            raise RuntimeError("Simulators were not ready within 15 minutes")
        time.sleep(2)
    waited = time.monotonic() - wait_start
    udids = dict(line.split("=", 1) for line in ready_file.read_text().split())

    plan, = (temporary / "ScreenshotDerivedData" / "Build" / "Products").glob("OpenFoodJournalScreenshots*.xctestrun")
    manifest = {"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
                "device": os.environ.get("SCREENSHOT_DEVICE", "iPhone 17 Pro"), "screens": selected,
                "appearances": ["light", "dark"], "fixtureDate": "2026-08-12T12:00:00Z", "locale": "en_US",
                "dynamicType": "Large", "generatedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "complete": False, "images": [], "videos": [], "recordVideo": False, "tests": {},
                "selectedTests": list(tests), "experiment": "exp-turbo concurrent appearances",
                "secondsWaitingForSimulators": round(waited, 1)}

    def capture(theme):
        start = time.monotonic()
        environment = os.environ.copy()
        environment.update({"TEST_RUNNER_OFJ_CAPTURE_SCREENSHOTS": "1",
                            "TEST_RUNNER_OFJ_SCREENSHOT_SCREENS": ",".join(selected),
                            "TEST_RUNNER_OFJ_SCREENSHOT_APPEARANCE": theme})
        bundle = diagnostics / f"screenshots-{theme}.xcresult"
        log = diagnostics / f"test-{theme}.log"
        with log.open("w") as stream:
            code = subprocess.run(
                ["xcodebuild", "-xctestrun", str(plan),
                 "-destination", f"platform=iOS Simulator,id={udids[theme]},arch=arm64",
                 "-parallel-testing-enabled", "NO", "-resultBundlePath", str(bundle)]
                + [f"-only-testing:{case}" for case in tests] + ["test-without-building"],
                stdout=stream, stderr=subprocess.STDOUT, env=environment, timeout=1_200).returncode
        return theme, code, bundle, time.monotonic() - start

    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(capture, ["light", "dark"]))

    failures = []
    timings = {"waitForSimulators": round(waited, 1)}
    for theme, code, bundle, seconds in results:
        timings[f"test-{theme}"] = round(seconds, 1)
        if not bundle.exists():
            failures.append(f"{theme}: no result bundle (exit {code})")
            continue
        exported = temporary / f"screenshot-export-{theme}"
        subprocess.run(["xcrun", "xcresulttool", "export", "attachments", "--path", str(bundle),
                        "--output-path", str(exported)], check=True, stdout=subprocess.DEVNULL)
        summary = json.loads(subprocess.check_output(
            ["xcrun", "xcresulttool", "get", "test-results", "summary", "--path", str(bundle)]))
        manifest["tests"][theme] = {k: summary.get(k) for k in ["passedTests", "failedTests", "skippedTests"]}
        manifest["images"].extend(core.export_images(exported, output, selected, theme))
        if code or summary.get("passedTests") != len(tests) or summary.get("failedTests") or summary.get("skippedTests"):
            failures.append(f"{theme}: exit {code}, {manifest['tests'][theme]}")
    manifest["timings"] = timings
    manifest["complete"] = not failures and len(manifest["images"]) == 2 * len(selected)
    core.write_gallery(output, manifest)
    print(json.dumps(manifest, indent=2))
    summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary_path:
        with open(summary_path, "a") as fh:
            fh.write(f"### exp-turbo screenshots\n\n- Screens: {', '.join(selected)}\n- Timings (s): {timings}\n"
                     f"- Images: {len(manifest['images'])}, complete: {manifest['complete']}\n")
    if failures:
        raise SystemExit("; ".join(failures))


if __name__ == "__main__":
    main()
