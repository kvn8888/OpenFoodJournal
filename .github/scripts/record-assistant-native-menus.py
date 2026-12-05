#!/usr/bin/env python3
"""Hosted native Assistant UI recordings, using isolated synthetic fixtures."""

import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import time

TESTS = (
    "testCurrentCustomMorph",
    "testNativeMenu",
    "testSourceBeforeGlass",
    "testSourceAfterGlass",
    "testSavedFoodsNativeToolbarMenus",
    "testTemporaryChatEndsWithoutCreatingHistory",
)
DEVICE = "iPhone 17 Pro"


def command(*args):
    return subprocess.check_output(args, text=True).strip()


def select_simulator(runtime, devices, types, create):
    """Prefer the requested phone, including a newer chip-name suffix.

    A hosted runner doesn't necessarily come with an exact simulator name.
    Reuse the screenshot gallery's create-on-demand approach. If its preferred
    type can't be created, a runtime-compatible installed iPhone is sufficient
    for this comparison, and its actual name is recorded in the provenance.
    """
    available = devices.get("devices", {}).get(runtime, [])
    exact = next((d for d in available if d["name"] == DEVICE), None)
    family = next((d for d in available if d["name"].startswith(DEVICE + " (")), None)
    if exact or family:
        device = exact or family
        return device["udid"], device["name"]
    candidates = [d for d in types.get("devicetypes", []) if d["name"] == DEVICE]
    candidates += [d for d in types.get("devicetypes", []) if d["name"].startswith(DEVICE + " (")]
    if candidates:
        try:
            return create(candidates[0]["identifier"]), candidates[0]["name"]
        except subprocess.CalledProcessError:
            print("Could not create preferred iPhone; checking installed alternatives.", flush=True)
    alternative = next((d for d in available if d["name"].startswith("iPhone")), None)
    if alternative:
        return alternative["udid"], alternative["name"]
    raise RuntimeError(f"No iPhone simulator available for {runtime}; see device inventory.")


def record(test, identifier, plan, output):
    video = output / f"{test}.mp4"
    bundle = output / f"{test}.xcresult"
    log = output / f"{test}.recording.log"
    record = {"test": test, "status": None, "video": None, "resultBundle": bundle.name}
    with log.open("w") as stream:
        recorder = subprocess.Popen(
            ["xcrun", "simctl", "io", identifier, "recordVideo", "--codec=h264", str(video)],
            stdout=stream, stderr=subprocess.STDOUT,
        )
        try:
            time.sleep(1)
            if recorder.poll() is not None:
                raise RuntimeError(f"Unable to start native recording for {test}")
            with (output / f"{test}.test.log").open("w") as test_log:
                results = subprocess.run([
                    "xcodebuild", "-xctestrun", str(plan),
                    "-destination", f"platform=iOS Simulator,id={identifier},arch=arm64",
                    "-parallel-testing-enabled", "NO",
                    f"-only-testing:OpenFoodJournalUITests/AssistantNativeMenuReviewUITests/{test}",
                    "-resultBundlePath", str(bundle),
                    "test-without-building",
                ], stdout=test_log, stderr=subprocess.STDOUT, timeout=300)
                record["status"] = results.returncode
        except (RuntimeError, subprocess.TimeoutExpired) as error:
            record["error"] = str(error)
        finally:
            if recorder.poll() is None:
                recorder.send_signal(signal.SIGINT)
                try:
                    recorder.wait(timeout=30)
                except subprocess.TimeoutExpired:
                    recorder.kill()
                    recorder.wait(timeout=10)
                    record["error"] = "Unable to finalize native video"
    if video.is_file() and video.stat().st_size >= 12:
        with video.open("rb") as media:
            valid = b"ftyp" in media.read(32)
            if valid:
                media.seek(0)
                digest = hashlib.sha256()
                for chunk in iter(lambda: media.read(1024 * 1024), b""):
                    digest.update(chunk)
                record["video"] = {"file": video.name, "bytes": video.stat().st_size, "sha256": digest.hexdigest()}
    if record["video"] is None:
        record["error"] = record.get("error", "Missing or invalid native MP4")
    if record["status"] != 0:
        test_log = output / f"{test}.test.log"
        if test_log.is_file():
            print(test_log.read_text()[-12_000:], flush=True)
    print(f"{test}: status={record['status']}, video={record['video'] is not None}", flush=True)
    return record


def main():
    temporary = Path(os.environ["RUNNER_TEMP"])
    output = temporary / "assistant-native-menu"
    output.mkdir(parents=True, exist_ok=True)
    manifest = {"commit": command("git", "rev-parse", "HEAD"), "complete": False, "tests": []}

    def save():
        (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        (output / "test-status.txt").write_text("".join(
            f"{item['test']}: {item['status']}\n" for item in manifest["tests"]
        ))

    save()
    try:
        sdk = command("xcrun", "--sdk", "iphonesimulator", "--show-sdk-version")
        runtime = f"com.apple.CoreSimulator.SimRuntime.iOS-{sdk.replace('.', '-')}"
        manifest.update(sdk=sdk, runtime=runtime, xcode=command("xcodebuild", "-version"))
        devices = json.loads(command("xcrun", "simctl", "list", "devices", "available", "--json"))
        types = json.loads(command("xcrun", "simctl", "list", "devicetypes", "--json"))
        (output / "available-devices.json").write_text(json.dumps(devices, indent=2) + "\n")
        (output / "available-device-types.json").write_text(json.dumps(types, indent=2) + "\n")
        identifier, name = select_simulator(runtime, devices, types, lambda device_type: command(
            "xcrun", "simctl", "create", "OFJ Assistant Recording", device_type, runtime
        ))
        manifest.update(device=name, simulatorID=identifier)
        print(f"Native capture uses {name} ({identifier}), runtime {runtime}", flush=True)
        (output / "provenance.txt").write_text(
            f"{manifest['commit']}\n{manifest['xcode']}\n{sdk}\n{runtime}\n{name} ({identifier})\n"
        )
        save()
        subprocess.run(["xcrun", "simctl", "boot", identifier], check=False)
        subprocess.run(["xcrun", "simctl", "bootstatus", identifier, "-b"], check=True, timeout=180)
        products = temporary / "AssistantMenuDerivedData" / "Build" / "Products"
        plans = list(products.glob("OpenFoodJournalScreenshots*.xctestrun"))
        if len(plans) != 1:
            raise RuntimeError(f"Expected one screenshot UI-test plan; found {len(plans)}")
        for test in TESTS:
            manifest["tests"].append(record(test, identifier, plans[0], output))
            save()
        manifest["complete"] = all(item["status"] == 0 and item["video"] is not None and "error" not in item
                                   for item in manifest["tests"])
    except Exception as error:
        manifest["error"] = str(error)
        print(f"Native capture incomplete: {error}", flush=True)
    finally:
        save()
    return 0 if manifest["complete"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
