#!/usr/bin/env python3
"""Temporary UAT capture: run the saved-prompt UI flow on hosted iPhone and
iPad simulators with screen recording, plus regression UI tests and the
screenshot gallery screens. Synthetic in-memory data only; no secrets."""

import json
import os
import shutil
import signal
import subprocess
import time
from pathlib import Path

TEMP = Path(os.environ["RUNNER_TEMP"])
OUT = TEMP / "uat-capture"
DIAG = OUT / "logs"
DERIVED = TEMP / "UATDerivedData"
SUMMARY = {"commit": subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(), "devices": {}}


def run(name, args, env=None, check=True, timeout=2400):
    print(f"UAT: {name}", flush=True)
    log = DIAG / f"{name}.log"
    with log.open("w") as stream:
        result = subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT, env=env, timeout=timeout)
    if check and result.returncode:
        print(log.read_text()[-12000:], flush=True)
        raise RuntimeError(f"{name} failed ({result.returncode})")
    return result.returncode, log.read_text()


def runtime_id():
    _, version = run("sdk", ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"])
    return f"com.apple.CoreSimulator.SimRuntime.iOS-{version.strip().replace('.', '-')}"


def device(runtime, preferred, family):
    _, listing = run(f"devices-{family}", ["xcrun", "simctl", "list", "devices", "available", "--json"])
    devices = json.loads(listing)["devices"].get(runtime, [])
    for name in preferred:
        match = next((d for d in devices if d["name"] == name), None)
        if match:
            return match["udid"], name
    match = next((d for d in devices if d["name"].startswith(family)), None)
    if match:
        return match["udid"], match["name"]
    _, types = run(f"types-{family}", ["xcrun", "simctl", "list", "devicetypes", "--json"])
    kind = next(t for t in json.loads(types)["devicetypes"] if t["name"] in preferred or t["name"].startswith(family))
    _, created = run(f"create-{family}", ["xcrun", "simctl", "create", kind["name"], kind["identifier"], runtime])
    return created.strip(), kind["name"]


def export(bundle, label):
    exported = TEMP / f"export-{label}-{bundle.stem}"
    if not bundle.exists():
        return []
    run(f"export-{label}-{bundle.stem}", ["xcrun", "xcresulttool", "export", "attachments",
        "--path", str(bundle), "--output-path", str(exported)], check=False)
    manifest = exported / "manifest.json"
    images = []
    if manifest.exists():
        for test in json.loads(manifest.read_text()):
            for attachment in test.get("attachments", []):
                name = attachment.get("suggestedHumanReadableName", "")
                source = exported / attachment["exportedFileName"]
                if "ofjuat--" in name or "ofj--" in name:
                    step = name.split("--")[1] if "--" in name else name
                    destination = OUT / label / f"{step}.png"
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(source, destination)
                    images.append(destination.name)
                elif "ofjuat-note" in name:
                    notes = OUT / label / "notes.txt"
                    notes.parent.mkdir(parents=True, exist_ok=True)
                    with notes.open("a") as stream:
                        stream.write(source.read_text(errors="replace") + "\n")
    _, summary = run(f"summary-{label}-{bundle.stem}", ["xcrun", "xcresulttool", "get", "test-results", "summary",
                     "--path", str(bundle)], check=False)
    try:
        results = json.loads(summary)
        SUMMARY["devices"].setdefault(label, {})[bundle.stem] = {
            key: results.get(key) for key in ["result", "passedTests", "failedTests", "skippedTests"]
        }
    except json.JSONDecodeError:
        pass
    return images


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    DIAG.mkdir(parents=True, exist_ok=True)
    runtime = runtime_id()
    targets = [
        ("iphone", device(runtime, ["iPhone 17 Pro"], "iPhone")),
        ("ipad", device(runtime, ["iPad Pro 13-inch (M5)", "iPad Pro 13-inch (M4)", "iPad Air 13-inch (M3)"], "iPad")),
    ]
    for label, (udid, name) in targets:
        SUMMARY["devices"][label] = {"name": name, "udid": udid}
        run(f"boot-{label}", ["xcrun", "simctl", "boot", udid], check=False)
    build = ["xcodebuild", "-project", "OpenFoodJournal.xcodeproj", "-scheme", "OpenFoodJournalScreenshots",
             "-derivedDataPath", str(DERIVED), "-parallel-testing-enabled", "NO", "CODE_SIGNING_ALLOWED=NO"]
    run("build", build + ["-destination", f"platform=iOS Simulator,id={targets[0][1][0]}", "build-for-testing"])

    failures = []
    for label, (udid, name) in targets:
        run(f"bootstatus-{label}", ["xcrun", "simctl", "bootstatus", udid, "-b"], timeout=600)
        run(f"statusbar-{label}", ["xcrun", "simctl", "status_bar", udid, "override", "--time", "9:41",
            "--dataNetwork", "wifi", "--wifiMode", "active", "--wifiBars", "3",
            "--batteryState", "charged", "--batteryLevel", "100"], check=False)
        run(f"appearance-{label}", ["xcrun", "simctl", "ui", udid, "appearance", "light"], check=False)
        destination = ["-destination", f"platform=iOS Simulator,id={udid}"]

        video = OUT / label / "saved-prompts-review.mp4"
        video.parent.mkdir(parents=True, exist_ok=True)
        recorder = subprocess.Popen(["xcrun", "simctl", "io", udid, "recordVideo", "--codec", "h264", "--force", str(video)],
                                    stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT)
        time.sleep(2)
        bundle = TEMP / f"{label}-saved-prompts.xcresult"
        code, _ = run(f"test-{label}-saved-prompts", build + destination + [
            "-resultBundlePath", str(bundle),
            "-only-testing:OpenFoodJournalUITests/AssistantSavedPromptsUITests",
            "test-without-building"], check=False)
        recorder.send_signal(signal.SIGINT)
        try:
            recorder.wait(timeout=60)
        except subprocess.TimeoutExpired:
            recorder.kill()
        export(bundle, label)
        if code:
            failures.append(f"{label} saved prompts")

    SUMMARY["failures"] = failures
    (OUT / "summary.json").write_text(json.dumps(SUMMARY, indent=2) + "\n")
    print(json.dumps(SUMMARY, indent=2), flush=True)
    if failures:
        raise SystemExit("Failed: " + ", ".join(failures))


if __name__ == "__main__":
    main()
