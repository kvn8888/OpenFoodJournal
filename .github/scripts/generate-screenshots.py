#!/usr/bin/env python3
"""Build once, capture selected screens, and export a checked PNG gallery."""

import datetime
import hashlib
import html
import json
import os
from pathlib import Path
import re
import shutil
import signal
import struct
import time
import subprocess
import sys

SCREENS = ("journal", "scan", "food-bank", "log-food", "history", "assistant", "settings",
           "settings-bottom", "settings-search", "settings-goals", "settings-appearance", "settings-ai",
           "settings-data-sync", "settings-gradient", "settings-pantry", "settings-onboarding-gradient",
           "whats-new", "whats-new-previous")
# These routes exercise native interactions; keep the default gallery unchanged.
INTERACTION_SCREENS = ("assistant-column", "settings-about", "container-list", "container-list-accent", "container-start", "container-picker", "assistant-serving-error", "assistant-temporary-inline",
                       "assistant-temporary-inline-reply", "scan-add-angle", "journal-edit-swipe", "journal-delete-swipe", "journal-entry-menu",
                       "journal-nutrition", "journal-nutrition-return",
                       "log-food-expanded", "log-food-scrolled", "log-food-edit", "log-food-toast")
DEVICES = ("iPhone 17 Pro", "iPhone 17 Pro Max", "iPhone 18 Pro", "iPhone Duo", "iPad Pro 13-inch (M5)")

GALLERY_TEST = "OpenFoodJournalUITests/ScreenshotTests/testCaptureSelectedScreens"
TEMPORARY_ROUTES = {"assistant-temporary-inline", "assistant-temporary-inline-reply"}
TEMPORARY_TESTS = (
    "OpenFoodJournalUITests/AssistantNativeMenuReviewUITests/testTemporaryChatEndsWithoutCreatingHistory",
    "OpenFoodJournalUITests/AssistantNativeMenuReviewUITests/testTemporaryDraftClearsOnBackground",
)


def selected_tests(screens):
    # Opt-in Temporary Chat proof combines the standard PNG route with its
    # two dedicated UI regressions; other galleries remain one test.
    return (GALLERY_TEST, *TEMPORARY_TESTS) if TEMPORARY_ROUTES.intersection(screens) else (GALLERY_TEST,)


def selections(value, allowed):
    result = list(allowed) if value == "all" else [part.strip() for part in value.split(",")]
    if not result or any(part not in allowed for part in result) or len(result) != len(set(result)):
        raise ValueError(f"Choose all or unique values from: {', '.join(allowed)}")
    return result


def screen_selections(value):
    # Interaction evidence is intentionally absent from the standard "all".
    return list(SCREENS) if value == "all" else selections(value, SCREENS + INTERACTION_SCREENS)


def pr_screens(paths):
    app_paths = [path for path in paths if not path.startswith(("docs/", ".agents/", "metadata/"))
                 and path != "README.md"]
    sheet = "OpenFoodJournal/Views/Onboarding/WhatsNewSheet.swift"
    art = "OpenFoodJournal/Assets.xcassets/WhatsNew/"
    if app_paths and all(path == sheet or path.startswith(art) for path in app_paths):
        return "whats-new,whats-new-previous"
    return "all"


def export_images(export_root, output, selected, appearance):
    manifest = json.loads((export_root / "manifest.json").read_text())
    records = []
    for test in manifest:
        for attachment in test["attachments"]:
            match = re.search(r"ofj--([a-z-]+)--(light|dark)(?![a-z])", attachment["suggestedHumanReadableName"])
            if not match:
                continue
            screen, theme = match.groups()
            if screen not in selected or theme != appearance:
                raise ValueError(f"Unexpected screenshot: {screen}/{theme}")
            source = (export_root / attachment["exportedFileName"]).resolve()
            if not source.is_relative_to(export_root.resolve()):
                raise ValueError("Attachment path escaped export directory")
            data = source.read_bytes()
            if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 24:
                raise ValueError("Screenshot is not a valid PNG")
            name = f"{screen}-{theme}.png"
            destination = output / name
            if destination.exists():
                raise ValueError(f"Duplicate screenshot: {name}")
            shutil.copyfile(source, destination)
            records.append({"screen": screen, "appearance": theme, "file": name,
                            "width": int.from_bytes(data[16:20], "big"),
                            "height": int.from_bytes(data[20:24], "big"),
                            "sha256": hashlib.sha256(data).hexdigest()})
    if {record["screen"] for record in records} != set(selected):
        raise ValueError("Some requested screenshots are missing from the test attachments")
    records.sort(key=lambda record: selected.index(record["screen"]))
    return records


def record_video(output, diagnostics, identifier, theme, capture):
    """Record the real booted fixture simulator; finalize the movie on SIGINT."""
    destination = output / f"native-motion-{theme}.mp4"
    log = diagnostics / f"recording-{theme}.log"
    with log.open("w") as stream:
        recorder = subprocess.Popen(
            ["xcrun", "simctl", "io", identifier, "recordVideo", "--codec=h264", str(destination)],
            stdout=stream, stderr=subprocess.STDOUT)
        try:
            # Let CoreSimulator start recording before the app interaction.
            time.sleep(1)
            if recorder.poll() is not None:
                raise RuntimeError(f"Unable to start the {theme} native recording")
            return capture()
        finally:
            if recorder.poll() is None:
                recorder.send_signal(signal.SIGINT)
                try:
                    recorder.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    recorder.kill()
                    recorder.wait(timeout=10)
                    raise RuntimeError(f"Unable to finalize the {theme} native recording")
            if not destination.is_file() or destination.stat().st_size < 12:
                raise RuntimeError(f"No {theme} native recording; inspect {log.name}")
            with destination.open("rb") as media:
                if b"ftyp" not in media.read(32):
                    raise RuntimeError(f"Invalid {theme} recording file")


def video_record(output, theme):
    destination = output / f"native-motion-{theme}.mp4"
    digest = hashlib.sha256()
    with destination.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return {"file": destination.name, "appearance": theme,
            "bytes": destination.stat().st_size, "sha256": digest.hexdigest()}


def write_gallery(output, manifest):
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    cards = "\n".join(
        f'<figure><a href="{html.escape(item["file"])}"><img loading="lazy" '
        f'src="{html.escape(item["file"])}" alt="{html.escape(item["screen"])} '
        f'{html.escape(item["appearance"])}"></a><figcaption>'
        f'{html.escape(item["screen"])} · {html.escape(item["appearance"])} '
        f'· {item["width"]} × {item["height"]}</figcaption></figure>'
        for item in manifest["images"]
    )
    videos = "\n".join(
        f'<figure><video controls preload="metadata" src="{html.escape(movie["file"])}"></video>'
        f'<figcaption>Native simulator recording · {html.escape(movie["appearance"])}</figcaption></figure>'
        for movie in manifest.get("videos", [])
    )
    status = "Complete" if manifest["complete"] else "Incomplete — inspect CI diagnostics"
    page = f'''<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>OpenFoodJournal screenshots</title><style>
body{{font:16px system-ui;margin:32px;background:#f5f5f7;color:#171719}}
main{{max-width:1440px;margin:auto}}h1{{margin-bottom:8px}}p{{color:#555}}
.grid{{display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:24px}}
figure{{margin:0}}img,video{{display:block;width:100%;height:auto;border-radius:20px}}
figcaption{{padding:12px 0;font-size:14px}}code{{overflow-wrap:anywhere}}</style>
<main><h1>OpenFoodJournal screenshots</h1><p>{status}. Synthetic test data; no personal records.</p>
<p>{html.escape(manifest.get("device", ""))} · Fixed date: August 12, 2026 · en_US · Large text</p>
<p>Source: <code>{html.escape(manifest["commit"])}</code></p><div class="grid">{cards}</div><section class="grid">{videos}</section></main></html>'''
    (output / "index.html").write_text(page)


def installed_destination(devices_by_runtime, sdk_runtime, name):
    # Some devices ship in a hardware-specific runtime for the same iOS SDK.
    variants = sorted(key for key in devices_by_runtime if key.startswith(sdk_runtime + "-"))
    for runtime in [sdk_runtime, *variants]:
        for device in devices_by_runtime.get(runtime, []):
            if device["name"] == name:
                return runtime, device
    return sdk_runtime, None


def main():
    selected = screen_selections(os.environ.get("SCREENSHOT_SCREENS", "all"))
    appearance = os.environ.get("SCREENSHOT_APPEARANCE", "both")
    if appearance not in ("both", "light", "dark"):
        raise ValueError("Appearance must be both, light, or dark")
    appearances = ["light", "dark"] if appearance == "both" else [appearance]
    record = os.environ.get("SCREENSHOT_RECORD_VIDEO", "false").lower() in ("1", "true")
    device_name = os.environ.get("SCREENSHOT_DEVICE", DEVICES[0])
    if device_name not in DEVICES:
        raise ValueError("Unsupported screenshot device")
    if device_name.startswith("iPad") and any(not (s.startswith("settings") or s.startswith("whats-new") or s.startswith("log-food-") or s in ("scan-add-angle", "log-food", "assistant", "assistant-column")) for s in selected):
        raise ValueError("Select Settings, What’s New, Assistant, Log Food or scan-add-angle routes for an iPad capture")
    temporary = Path(os.environ["RUNNER_TEMP"])
    output = temporary / "screenshot-gallery"
    diagnostics = temporary / "screenshot-diagnostics"
    output.mkdir(parents=True, exist_ok=False)
    diagnostics.mkdir(parents=True, exist_ok=True)
    tests = selected_tests(selected)
    manifest = {"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
                "device": device_name, "screens": selected, "appearances": appearances,
                "fixtureDate": "2026-08-12T12:00:00Z", "locale": "en_US", "dynamicType": "Large",
                "generatedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "complete": False, "images": [], "videos": [], "recordVideo": record, "tests": {},
                "selectedTests": list(tests)}
    if "scan" in selected:
        manifest["scanPreview"] = "White placeholder; simulated zoom/torch; no camera, Photos, or inference access"
    if "scan-add-angle" in selected:
        manifest["scanAddAnglePreview"] = "Real Lightbox; generated sample camera; no camera, Photos, or inference access"

    def run(name, arguments, environment=None, check=True):
        print(f"SCREENSHOTS: {name}", flush=True)
        log = diagnostics / f"{name}.log"
        with log.open("w") as stream:
            result = subprocess.run(arguments, stdout=stream, stderr=subprocess.STDOUT,
                                    env=environment, timeout=1_200)
        if check and result.returncode:
            print(log.read_text()[-16_000:], flush=True)
            raise RuntimeError(f"{name} failed ({result.returncode})")
        return result.returncode, log.read_text()

    boot = None
    boot_stream = None
    try:
        _, sdk_version = run("simulator-sdk", ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"])
        runtime = f"com.apple.CoreSimulator.SimRuntime.iOS-{sdk_version.strip().replace('.', '-')}"
        _, devices_json = run("list-devices", ["xcrun", "simctl", "list", "devices", "available", "--json"])
        runtime, device = installed_destination(json.loads(devices_json)["devices"], runtime, device_name)
        if device is None:
            # Device-type names gain a chip suffix over time; fall back to the
            # newest type sharing the requested family prefix.
            _, types_json = run("device-types", ["xcrun", "simctl", "list", "devicetypes", "--json"])
            type_names = [entry["name"] for entry in json.loads(types_json)["devicetypes"]]
            family = device_name.split(" (")[0]
            candidates = [device_name] if device_name in type_names else sorted(
                (name for name in type_names if name.startswith(family)), reverse=True)
            if not candidates:
                raise RuntimeError(f"No simulator device type matches {device_name}")
            _, created_id = run("create-device", ["xcrun", "simctl", "create", device_name, candidates[0], runtime])
            identifier = created_id.strip()
        else:
            identifier = device["udid"]
        manifest["runtime"] = runtime
        if device is None or device["state"] != "Booted":
            run("boot", ["xcrun", "simctl", "boot", identifier])
        boot_stream = (diagnostics / "boot-status.log").open("w")
        boot = subprocess.Popen(["xcrun", "simctl", "bootstatus", identifier, "-b"],
                                stdout=boot_stream, stderr=subprocess.STDOUT)
        products = temporary / "ScreenshotDerivedData" / "Build" / "Products"
        plan, = products.glob("OpenFoodJournalScreenshots*.xctestrun")
        test = ["xcodebuild", "-xctestrun", str(plan),
                "-destination", f"platform=iOS Simulator,id={identifier},arch=arm64",
                "-parallel-testing-enabled", "NO"]
        manifest["productSource"] = os.environ["SCREENSHOT_PRODUCT_SOURCE"]
        manifest["productKey"] = os.environ["SCREENSHOT_PRODUCT_KEY"]
        if boot.wait(timeout=300):
            raise RuntimeError("Simulator boot failed")
        if device_name == "iPhone Duo" and os.environ.get("SCREENSHOT_DUO_POSE") == "open":
            run("simctl-commands", ["xcrun", "simctl", "help"])
            run("simctl-ui-help", ["xcrun", "simctl", "help", "ui"], check=False)
            run("simctl-io-help", ["xcrun", "simctl", "help", "io"], check=False)
            run("open-device-hub", ["open", "-a", "DeviceHub"])
            helper = temporary / "main.swift"
            run("fetch-device-hub-controls", ["curl", "--fail", "--silent", "--show-error", "-L",
                "https://raw.githubusercontent.com/ChrisThoma/devicehubctl/148ef17458afa7370e9109b94f395cc3f162081f/Sources/devicehubctl/main.swift", "-o", str(helper)])
            if hashlib.sha256(helper.read_bytes()).hexdigest() != "42dcca886bcff8825ab947d125a205b44422a91e1d019f376bbaabf2785b0004":
                raise RuntimeError("Unexpected Device Hub helper source")
            run("open-duo-display", ["xcrun", "swift", str(helper), identifier, "pose", "open"])
        run("status-bar", ["xcrun", "simctl", "status_bar", identifier, "override", "--time", "9:41",
                           "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
                           "--batteryState", "charged", "--batteryLevel", "100"])
        for theme in appearances:
            run(f"appearance-{theme}", ["xcrun", "simctl", "ui", identifier, "appearance", theme])
            if device_name == "iPhone Duo" and os.environ.get("SCREENSHOT_DUO_POSE") == "open":
                # The device has two displays. XCUITest can time out querying
                # the system tab rail on the inner one. Launch the real views
                # using the in-memory fixture and capture display 3 explicitly.
                run("install-duo", ["xcrun", "simctl", "install", identifier,
                    str(products / "Debug-iphonesimulator" / "OpenFoodJournal.app")])
                manifest["selectedTests"] = []
                manifest["captureMethod"] = "Device Hub Open; fixture deep link; simctl inner display 3"
                for screen in selected:
                    env = dict(os.environ, SIMCTL_CHILD_OFJ_UI_TEST_MODE="1", SIMCTL_CHILD_OFJ_SCREENSHOT_MODE="1",
                               SIMCTL_CHILD_OFJ_FIXTURE_LOG_FOOD_PASS2="1", SIMCTL_CHILD_OFJ_DUO_PREVIEW_SCREEN=screen,
                               SIMCTL_CHILD_OFJ_SCREENSHOT_ROUTE="assistant" if screen == "assistant-column" else "foodBank",
                               SIMCTL_CHILD_TZ="UTC")
                    run("launch-" + screen, ["xcrun", "simctl", "launch", "--terminate-running-process",
                        identifier, "k3vnc.OpenFoodJournal.dev", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"], env)
                    time.sleep(10)
                    filename = f"{screen}-{theme}.png"
                    run("capture-" + screen, ["xcrun", "simctl", "io", identifier, "screenshot",
                        "--display=3", str(output / filename)])
                    data = (output / filename).read_bytes()
                    width, height = struct.unpack(">II", data[16:24])
                    manifest["images"].append({"screen": screen, "appearance": theme, "file": filename,
                        "width": width, "height": height, "sha256": hashlib.sha256(data).hexdigest()})
                continue
            environment = os.environ.copy()
            environment.update({"TEST_RUNNER_OFJ_CAPTURE_SCREENSHOTS": "1",
                                "TEST_RUNNER_OFJ_SCREENSHOT_SCREENS": ",".join(selected),
                                "TEST_RUNNER_OFJ_SCREENSHOT_APPEARANCE": theme})
            bundle = diagnostics / f"screenshots-{theme}.xcresult"
            def capture():
                return run(f"test-{theme}", test + ["-resultBundlePath", str(bundle)]
                           + [f"-only-testing:{case}" for case in tests]
                           + ["test-without-building"], environment, check=False)

            if record:
                environment["TEST_RUNNER_OFJ_SCREENSHOT_RECORD_VIDEO"] = "1"
                code, _ = record_video(output, diagnostics, identifier, theme, capture)
                manifest["videos"].append(video_record(output, theme))
            else:
                code, _ = capture()
            if bundle.exists():
                exported = temporary / f"screenshot-export-{theme}"
                run(f"export-{theme}", ["xcrun", "xcresulttool", "export", "attachments",
                    "--path", str(bundle), "--output-path", str(exported)])
                _, summary = run(f"summary-{theme}", ["xcrun", "xcresulttool", "get", "test-results", "summary",
                                                     "--path", str(bundle)])
                results = json.loads(summary)
                manifest["tests"][theme] = {key: results.get(key) for key in ["passedTests", "failedTests", "skippedTests"]}
                # Surface failure reasons in the job log; diagnostics artifacts
                # are not always reachable from the agent that reads the run.
                for failure in results.get("testFailures") or []:
                    print(f"SCREENSHOTS: {theme} failure: {failure.get('testName')}: "
                          f"{failure.get('failureText')}", flush=True)
                manifest["images"].extend(export_images(exported, output, selected, theme))
                if results.get("passedTests") != len(tests) or results.get("failedTests") != 0 or results.get("skippedTests") != 0:
                    raise RuntimeError(f"{theme} did not pass all {len(tests)} selected UI tests without skips")
            if code:
                raise RuntimeError(f"{theme} screenshot test failed; inspect test-{theme}.log")
        if len(manifest["images"]) != len(selected) * len(appearances):
            raise RuntimeError("Screenshot count does not match the requested gallery")
        if record and len(manifest["videos"]) != len(appearances):
            raise RuntimeError("Native recording count does not match selected appearances")
        manifest["complete"] = True
    finally:
        if boot is not None and boot.poll() is None:
            boot.terminate()
            boot.wait(timeout=10)
        if boot_stream is not None:
            boot_stream.close()
        write_gallery(output, manifest)
        print(json.dumps(manifest, indent=2), flush=True)


if __name__ == "__main__":
    if sys.argv[1:] == ["--pr-screens"]:
        print(pr_screens(os.fsdecode(name) for name in sys.stdin.buffer.read().split(b"\0") if name))
    else:
        main()
