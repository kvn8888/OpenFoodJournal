#!/usr/bin/env python3
"""Build once for the simulator, then record each iPad review segment.

Environment:
  REVIEW_SOURCE   checkout to build (default: .)
  REVIEW_LABEL    output folder label, e.g. design or baseline
  REVIEW_TESTS    comma-separated Class/testMethod entries; each is one recording
  REVIEW_DEVICES  comma-separated device-type name prefixes in preference order
  REVIEW_ORIENTATIONS_NOTE  free text copied into the manifest
  REVIEW_BUILD_SETTINGS     extra xcodebuild settings, space separated
  REVIEW_IPHONE_TESTS       optional iPhone tests run on the same build (stills only)
Only synthetic Debug fixture data is used. No secrets are read.
"""

import datetime
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import time

ROOT = Path(os.environ.get("RUNNER_TEMP", "/tmp"))
LABEL = os.environ.get("REVIEW_LABEL", "design")
OUT = ROOT / "ipad-review" / LABEL
LOGS = OUT / "logs"
SOURCE = Path(os.environ.get("REVIEW_SOURCE", ".")).resolve()
DERIVED = ROOT / f"IPadReviewDerivedData-{LABEL}"


def run(name, args, env=None, check=True, cwd=None, timeout=2400):
    print(f"IPAD-REVIEW: {name}", flush=True)
    log = LOGS / f"{name}.log"
    started = time.time()
    with log.open("w") as stream:
        result = subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT, env=env,
                                cwd=cwd or SOURCE, timeout=timeout)
    text = log.read_text(errors="replace")
    if check and result.returncode:
        print(text[-20000:], flush=True)
        raise RuntimeError(f"{name} failed ({result.returncode})")
    return result.returncode, text, round(time.time() - started, 1)


def pick_device(runtime, preferences, family):
    _, types_json, _ = run(f"device-types-{family}", ["xcrun", "simctl", "list", "devicetypes", "--json"])
    names = [t["name"] for t in json.loads(types_json)["devicetypes"]]
    chosen = None
    for prefix in preferences:
        matches = [prefix] if prefix in names else sorted([n for n in names if n.startswith(prefix)], reverse=True)
        if matches:
            chosen = matches[0]
            break
    if chosen is None:
        fallback = sorted([n for n in names if n.startswith(family)], reverse=True)
        if not fallback:
            raise RuntimeError(f"No {family} simulator device types available")
        chosen = fallback[0]
    _, devices_json, _ = run(f"devices-{family}", ["xcrun", "simctl", "list", "devices", "available", "--json"])
    existing = [d for d in json.loads(devices_json)["devices"].get(runtime, []) if d["name"] == chosen]
    if existing:
        return chosen, existing[0]["udid"]
    _, created, _ = run(f"create-{family}", ["xcrun", "simctl", "create", f"review-{chosen}", chosen, runtime])
    return chosen, created.strip().splitlines()[-1]


def boot(udid, name):
    run(f"boot-{name}", ["xcrun", "simctl", "boot", udid], check=False)
    run(f"bootstatus-{name}", ["xcrun", "simctl", "bootstatus", udid, "-b"], timeout=600)
    run(f"status-bar-{name}", ["xcrun", "simctl", "status_bar", udid, "override", "--time", "9:41",
                               "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
                               "--batteryState", "charged", "--batteryLevel", "100"], check=False)
    run(f"appearance-{name}", ["xcrun", "simctl", "ui", udid, "appearance", "light"], check=False)


def export_attachments(bundle, dest, tag):
    exported = ROOT / f"export-{LABEL}-{tag}"
    if exported.exists():
        shutil.rmtree(exported)
    code, _, _ = run(f"export-{tag}", ["xcrun", "xcresulttool", "export", "attachments",
                                       "--path", str(bundle), "--output-path", str(exported)], check=False)
    images = []
    if code or not (exported / "manifest.json").exists():
        return images
    for test in json.loads((exported / "manifest.json").read_text()):
        for attachment in test.get("attachments", []):
            match = re.search(r"ofj(?:ipad)?--([a-z0-9-]+)", attachment.get("suggestedHumanReadableName", ""))
            if not match:
                continue
            source = exported / attachment["exportedFileName"]
            target = dest / f"{match.group(1)}.png"
            shutil.copyfile(source, target)
            images.append(target.name)
    return images


def summary(bundle, tag):
    code, text, _ = run(f"summary-{tag}", ["xcrun", "xcresulttool", "get", "test-results", "summary",
                                          "--path", str(bundle)], check=False)
    if code:
        return {"error": "no summary"}
    data = json.loads(text)
    return {key: data.get(key) for key in ["result", "passedTests", "failedTests", "skippedTests"]} | {
        "failures": [f.get("failureText") for f in data.get("testFailures", [])][:20]}


def main():
    for folder in (OUT, LOGS, OUT / "videos", OUT / "screens"):
        folder.mkdir(parents=True, exist_ok=True)
    tests = [t.strip() for t in os.environ["REVIEW_TESTS"].split(",") if t.strip()]
    preferences = [p.strip() for p in os.environ.get(
        "REVIEW_DEVICES", "iPad Pro 11-inch,iPad Air 11-inch").split(",") if p.strip()]
    extra = os.environ.get("REVIEW_BUILD_SETTINGS", "").split()
    commit = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=SOURCE, text=True).strip()
    manifest = {"label": LABEL, "commit": commit, "generatedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
                "fixture": "Debug in-memory screenshot fixture, 2026-08-12 UTC, en_US, Large text",
                "note": os.environ.get("REVIEW_ORIENTATIONS_NOTE", ""), "segments": [], "timings": {}}
    try:
        _, xcode, _ = run("xcode-version", ["xcodebuild", "-version"])
        manifest["xcode"] = " ".join(xcode.split())
        _, sdk, _ = run("sdk", ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"])
        runtime = f"com.apple.CoreSimulator.SimRuntime.iOS-{sdk.strip().replace('.', '-')}"
        manifest["runtime"] = runtime
        device_name, udid = pick_device(runtime, preferences, "iPad")
        manifest["device"] = device_name
        boot(udid, "ipad")

        build = ["xcodebuild", "-project", "OpenFoodJournal.xcodeproj", "-scheme", "OpenFoodJournal",
                 "-destination", f"platform=iOS Simulator,id={udid}", "-derivedDataPath", str(DERIVED),
                 "CODE_SIGNING_ALLOWED=NO", "COMPILER_INDEX_STORE_ENABLE=NO", "ENABLE_PREVIEWS=NO",
                 "COMPILATION_CACHE_ENABLE_CACHING=YES", "SWIFT_ENABLE_COMPILE_CACHE=YES",
                 "CLANG_ENABLE_COMPILE_CACHE=YES", "SWIFT_ENABLE_EXPLICIT_MODULES=YES",
                 f"COMPILATION_CACHE_CAS_PATH={ROOT / 'IPadReviewCAS'}", "COMPILATION_CACHE_LIMIT_SIZE=2G",
                 "-parallel-testing-enabled", "NO"] + extra
        _, _, seconds = run("build-for-testing", build + ["build-for-testing"])
        manifest["timings"]["build"] = seconds

        test_base = list(build)
        env = os.environ.copy()
        env["TEST_RUNNER_OFJ_IPAD_REVIEW"] = "1"
        def launch_timed_out(bundle):
            if not bundle.exists():
                return False
            failures = summary(bundle, "launch-check").get("failures") or []
            return any("launching application" in (f or "") or "Failed to launch" in (f or "") for f in failures)

        for test in tests:
            tag = test.split("/")[-1]
            for attempt in (1, 2):
                video = OUT / "videos" / f"{tag}.mp4"
                recorder = subprocess.Popen(["xcrun", "simctl", "io", udid, "recordVideo", "--codec=h264",
                                             "--force", str(video)],
                                            stdout=(LOGS / f"record-{tag}-{attempt}.log").open("w"),
                                            stderr=subprocess.STDOUT)
                record_started = time.time()
                time.sleep(2)
                bundle = ROOT / f"review-{LABEL}-{tag}.xcresult"
                if bundle.exists():
                    shutil.rmtree(bundle)
                code, test_log, seconds = run(f"test-{tag}-{attempt}", test_base + ["-resultBundlePath", str(bundle),
                                              f"-only-testing:OpenFoodJournalUITests/{test}", "test-without-building"],
                                              env=env, check=False)
                # Orientation markers logged by the test, as seconds from the
                # start of this recording (approximate: recorder start latency).
                markers = [{"t": round(float(stamp) - record_started, 2), "orientation": name}
                           for stamp, name in re.findall(r"OFJ-ORIENTATION ([0-9.]+) (portrait|landscape)", test_log)]
                time.sleep(1.5)
                recorder.send_signal(signal.SIGINT)
                try:
                    recorder.wait(timeout=60)
                except subprocess.TimeoutExpired:
                    recorder.kill()
                run(f"terminate-{tag}-{attempt}", ["xcrun", "simctl", "terminate", udid,
                                                   "k3vnc.OpenFoodJournal.dev"], check=False)
                if attempt == 1 and launch_timed_out(bundle):
                    # Hosted simulators sometimes time out on the first launch
                    # after boot; record the segment again rather than ship a stub.
                    manifest["segments"].append({"test": test, "attempt": 1, "exitCode": code,
                                                 "discarded": "app launch timed out"})
                    continue
                images = export_attachments(bundle, OUT / "screens", tag) if bundle.exists() else []
                manifest["segments"].append({"test": test, "attempt": attempt, "exitCode": code, "seconds": seconds,
                                             "orientationMarkers": markers,
                                             "video": video.name if video.exists() else None,
                                             "videoBytes": video.stat().st_size if video.exists() else 0,
                                             "screens": images,
                                             "result": summary(bundle, tag) if bundle.exists() else None})
                break

        iphone_tests = [t.strip() for t in os.environ.get("REVIEW_IPHONE_TESTS", "").split(",") if t.strip()]
        if iphone_tests:
            phone_name, phone = pick_device(runtime, ["iPhone 17 Pro"], "iPhone")
            manifest["iphoneDevice"] = phone_name
            boot(phone, "iphone")
            phone_base = [a if a != f"platform=iOS Simulator,id={udid}" else f"platform=iOS Simulator,id={phone}"
                          for a in test_base]
            phone_env = env | {"TEST_RUNNER_OFJ_CAPTURE_SCREENSHOTS": "1",
                               "TEST_RUNNER_OFJ_SCREENSHOT_SCREENS": "journal,food-bank,history,assistant,settings",
                               "TEST_RUNNER_OFJ_SCREENSHOT_APPEARANCE": "light"}
            for test in iphone_tests:
                tag = "iphone-" + test.split("/")[-1]
                bundle = ROOT / f"review-{LABEL}-{tag}.xcresult"
                code, _, seconds = run(f"test-{tag}", phone_base + ["-resultBundlePath", str(bundle),
                                       f"-only-testing:OpenFoodJournalUITests/{test}", "test-without-building"],
                                       env=phone_env, check=False)
                phone_dir = OUT / "screens" / "iphone"
                phone_dir.mkdir(exist_ok=True)
                images = export_attachments(bundle, phone_dir, tag) if bundle.exists() else []
                manifest["segments"].append({"test": test, "device": phone_name, "exitCode": code,
                                             "seconds": seconds, "screens": images,
                                             "result": summary(bundle, tag) if bundle.exists() else None})
    finally:
        (OUT / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        print(json.dumps(manifest, indent=2), flush=True)


if __name__ == "__main__":
    main()
