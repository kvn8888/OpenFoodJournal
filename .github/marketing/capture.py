#!/usr/bin/env python3
"""Capture App Store marketing source screenshots on a hosted simulator.

Usage: capture.py SOURCE_DIR OUTPUT_DIR DEVICE_KIND(phone|pad)

SOURCE_DIR is an untouched checkout of the candidate revision. The only file
added to it is OpenFoodJournalUITests/MarketingCaptureTests.swift. The app is
built in the Debug configuration (the screenshot fixture is Debug-only) with a
single build-setting override, APP_DISPLAY_NAME=OpenFoodJournal, so system
chrome that shows the app name matches the store listing instead of "OFJ Dev".
"""

import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

DEVICES = {"phone": "iPhone 17 Pro Max", "pad": "iPad Pro 13-inch (M5)"}
# Fixture presentation date. The status bar override shows it on iPad.
STATUS_TIMES = ["2026-08-12T09:41:00.000Z", "2026-08-12T09:41:00.000+00:00", "2026-08-12T16:41:00.000Z",
                "2026-08-12T09:41:00+00:00", "2026-08-12 09:41:00 +0000"]
EXPECTED_DATE = "Wed Aug 12"  # 12 August 2026 is a Wednesday
TESTS = {"phone": ["testMainSurfaces", "testFirstLog"],
         "pad": ["testMainSurfaces", "testFirstLog", "testPadLandscapeTopTabs"]}


def main():
    source, output, kind = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve(), sys.argv[3]
    device_name = DEVICES[kind]
    temp = Path(os.environ.get("RUNNER_TEMP", "/tmp"))
    logs = output / "logs"
    raw = output / "raw"
    for path in (logs, raw):
        path.mkdir(parents=True, exist_ok=True)

    def run(name, args, env=None, check=True, timeout=2400):
        print(f"MARKETING: {name}", flush=True)
        with (logs / f"{name}.log").open("w") as stream:
            result = subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT, env=env,
                                    cwd=source, timeout=timeout)
        text = (logs / f"{name}.log").read_text(errors="replace")
        if check and result.returncode:
            print(text[-12_000:], flush=True)
            raise RuntimeError(f"{name} failed ({result.returncode})")
        return result.returncode, text

    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=source, text=True).strip()
    app_tree = subprocess.check_output(["git", "rev-parse", "HEAD:OpenFoodJournal"], cwd=source, text=True).strip()
    manifest = {
        "sourceCommit": commit, "appTree": app_tree,
        "overlay": "OpenFoodJournalUITests/MarketingCaptureTests.swift",
        "configuration": "Debug", "buildSettingOverrides": {"APP_DISPLAY_NAME": "OpenFoodJournal"},
        "fixture": "Debug in-memory screenshot fixture, presentation date 2026-08-12 (UTC), OFJ_FIXTURE_SHELF=1",
        "locale": "en_US", "dynamicType": "Large (UICTContentSizeCategoryL)", "appearance": "light",
        "statusBar": {"time": None, "operatorName": "", "battery": "100% discharging", "wifiBars": 3},
        "device": device_name, "kind": kind,
        "generatedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "run": {k: os.environ.get(k) for k in ("GITHUB_RUN_ID", "GITHUB_RUN_ATTEMPT", "GITHUB_SHA", "GITHUB_REF_NAME")},
        "complete": False, "images": [], "tests": {},
    }

    try:
        _, xcode = run("xcode-version", ["xcodebuild", "-version"])
        manifest["xcode"] = " ".join(xcode.split())
        _, sdk = run("sdk", ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"])
        runtime = f"com.apple.CoreSimulator.SimRuntime.iOS-{sdk.strip().replace('.', '-')}"
        manifest["runtime"] = runtime
        _, created = run("create", ["xcrun", "simctl", "create", f"ofj-marketing-{kind}", device_name, runtime])
        udid = created.strip().splitlines()[-1]
        manifest["udid"] = udid
        run("boot", ["xcrun", "simctl", "boot", udid])
        run("bootstatus", ["xcrun", "simctl", "bootstatus", udid, "-b"], timeout=900)
        run("appearance", ["xcrun", "simctl", "ui", udid, "appearance", "light"])
        # simctl rejects some ISO spellings, and the iPad status bar has been
        # seen to render an accepted 2026 date with the wrong weekday. Probe each
        # accepted value on the home screen, OCR the status bar, and keep the
        # first that reads "Wed Aug 12". Otherwise fall back to a time-only
        # override (the iPad then shows the runner's real, self-consistent date).
        def override(value):
            return run(f"status-bar-{value.replace(':', '').replace(' ', '_')}", [
                "xcrun", "simctl", "status_bar", udid, "override", "--time", value,
                "--operatorName", "", "--dataNetwork", "wifi", "--wifiMode", "active",
                "--wifiBars", "3", "--cellularMode", "notSupported",
                "--batteryState", "discharging", "--batteryLevel", "100"], check=False)[0] == 0
        probes = manifest["statusBar"]["probes"] = []
        chosen = None
        for value in STATUS_TIMES:
            if not override(value):
                probes.append({"value": value, "accepted": False})
                continue
            if kind == "phone":  # iPhone shows the time only
                chosen = value
                break
            run("settle", ["sleep", "3"])
            shot = logs / f"probe-{len(probes)}.png"
            run(f"probe-shot-{len(probes)}", ["xcrun", "simctl", "io", udid, "screenshot", str(shot)])
            _, text = run(f"probe-ocr-{len(probes)}", ["swift", str(Path(__file__).with_name("ocr.swift")), str(shot)], check=False)
            probes.append({"value": value, "accepted": True, "ocr": " ".join(text.split())})
            if EXPECTED_DATE in " ".join(text.split()):
                chosen = value
                break
        if chosen is None:
            chosen = "9:41"
            if not override(chosen):
                raise RuntimeError("status bar override failed")
        manifest["statusBar"]["time"] = chosen
        common = ["xcodebuild", "-project", "OpenFoodJournal.xcodeproj", "-scheme", "OpenFoodJournalScreenshots",
                  "-configuration", "Debug",
                  "-destination", f"platform=iOS Simulator,id={udid},arch=arm64",
                  "-derivedDataPath", str(temp / "MarketingDD"), "-parallel-testing-enabled", "NO",
                  "CODE_SIGNING_ALLOWED=NO", "COMPILER_INDEX_STORE_ENABLE=NO", "APP_DISPLAY_NAME=OpenFoodJournal"]
        run("build", common + ["build-for-testing"])
        env = os.environ.copy()
        env["TEST_RUNNER_OFJ_MARKETING_CAPTURE"] = "1"
        for test in TESTS[kind]:
            bundle = logs / f"{test}.xcresult"
            code = 1
            for attempt in (1, 2):
                if bundle.exists():
                    shutil.rmtree(bundle)
                code, text = run(f"{test}-{attempt}", common + [
                    "-resultBundlePath", str(bundle),
                    f"-only-testing:OpenFoodJournalUITests/MarketingCaptureTests/{test}",
                    "test-without-building"], env, check=False)
                # Hosted simulators occasionally time out on the first app launch.
                if code == 0 or "Timed out while launching" not in text and "Failed to launch" not in text:
                    break
            exported = temp / f"export-{kind}-{test}"
            if exported.exists():
                shutil.rmtree(exported)
            if bundle.exists():
                run(f"export-{test}", ["xcrun", "xcresulttool", "export", "attachments",
                                       "--path", str(bundle), "--output-path", str(exported)])
                _, summary = run(f"summary-{test}", ["xcrun", "xcresulttool", "get", "test-results", "summary",
                                                     "--path", str(bundle)])
                results = json.loads(summary)
                manifest["tests"][test] = {"exitCode": code, **{k: results.get(k) for k in
                                           ("result", "passedTests", "failedTests", "skippedTests")}}
                index = json.loads((exported / "manifest.json").read_text())
                for entry in index:
                    for attachment in entry["attachments"]:
                        match = re.search(r"ofjmkt--(phone|pad)--([a-z0-9-]+)", attachment["suggestedHumanReadableName"])
                        if not match:
                            continue
                        data = (exported / attachment["exportedFileName"]).read_bytes()
                        if data[:8] != b"\x89PNG\r\n\x1a\n":
                            raise ValueError("Attachment is not a PNG")
                        name = f"{match.group(2)}.png"
                        (raw / name).write_bytes(data)
                        manifest["images"].append({
                            "file": f"raw/{name}", "test": test,
                            "width": int.from_bytes(data[16:20], "big"),
                            "height": int.from_bytes(data[20:24], "big"),
                            "sha256": hashlib.sha256(data).hexdigest()})
        manifest["complete"] = all(t.get("failedTests") == 0 and t.get("passedTests") == 1
                                   for t in manifest["tests"].values()) and len(manifest["tests"]) == len(TESTS[kind])
    finally:
        (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        print(json.dumps({k: manifest[k] for k in ("device", "complete", "tests")}, indent=2), flush=True)
        for bundle in logs.glob("*.xcresult"):
            shutil.rmtree(bundle, ignore_errors=True)


if __name__ == "__main__":
    main()
