#!/usr/bin/env python3
"""Hosted native Assistant UI recordings, using isolated synthetic fixtures."""

import hashlib
import json
import os
from pathlib import Path
import signal
import subprocess
import time

FULL_TESTS = (
    "testCurrentCustomMorph",
    "testNativeMenu",
    "testSourceBeforeGlass",
    "testSourceAfterGlass",
    "testSavedFoodsNativeToolbarMenus",
    "testTemporaryChatEndsWithoutCreatingHistory",
)
REASONING_TESTS = (
    "testReasoningCurrentCustomMorph",
    "testReasoningNativeMenu",
    "testReasoningSourceBeforeGlass",
    "testReasoningSourceAfterGlass",
)
DEVICE = "iPhone 18 Pro"


def selected_tests(test_set):
    if test_set == "all":
        return FULL_TESTS
    if test_set == "reasoning":
        return REASONING_TESTS
    if test_set == "temporary":
        return ("testTemporaryChatEndsWithoutCreatingHistory",)
    raise ValueError(f"Unknown Assistant recording test set: {test_set}")


def command(*args):
    return subprocess.check_output(args, text=True).strip()


def installed_phones(runtime, devices):
    """Prefer already booted phones, then the requested current Pro model."""
    available = devices.get("devices", {}).get(runtime, [])
    phones = [d for d in available if d["name"].startswith("iPhone")]

    def rank(device):
        name = device["name"]
        preferred = name == DEVICE or name.startswith(DEVICE + " (")
        return (device.get("state") != "Booted", not preferred,
                "Pro" not in name, "Max" in name)

    return sorted(phones, key=rank)


def select_simulator(runtime, devices, types, create, boot):
    """Boot an installed compatible phone before creating a new simulator.

    Hosted 27.2 runners already have iPhone 18 Pro/Pro Max. Freshly creating
    an older 17 Pro timed out in bootstatus. If booting the first installed
    device fails, retry up to two other installed phones, retaining the
    actual model and attempt logs in the capture artifact.
    """
    phones = installed_phones(runtime, devices)
    failures = []
    if phones:
        for device in phones[:3]:
            identifier, name = device["udid"], device["name"]
            try:
                boot(identifier, name)
                return identifier, name
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
                failures.append(f"{name}: {error}")
                print(f"Boot failed on {name}; trying another installed phone.", flush=True)
        raise RuntimeError(f"No installed iPhone booted for {runtime}: {'; '.join(failures)}")

    # Only create a simulator when this SDK runtime has no installed iPhone.
    candidates = [d for d in types.get("devicetypes", []) if d["name"] == DEVICE]
    candidates += [d for d in types.get("devicetypes", []) if d["name"].startswith(DEVICE + " (")]
    if not candidates:
        raise RuntimeError(f"No iPhone simulator available for {runtime}; see device inventory.")
    device = candidates[0]
    identifier = create(device["identifier"])
    boot(identifier, device["name"])
    return identifier, device["name"]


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
    test_set = os.environ.get("ASSISTANT_RECORDING_TEST_SET", "all")
    manifest = {"commit": command("git", "rev-parse", "HEAD"), "complete": False, "testSet": test_set, "tests": []}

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
        manifest["bootAttempts"] = []

        def boot(identifier, name):
            attempt = {"simulatorID": identifier, "device": name, "status": "booting"}
            manifest["bootAttempts"].append(attempt)
            save()
            print(f"Booting {name} ({identifier})", flush=True)
            with (output / f"boot-{identifier}.log").open("w") as log:
                try:
                    subprocess.run(
                        ["xcrun", "simctl", "bootstatus", identifier, "-b"],
                        check=True, timeout=240, stdout=log, stderr=subprocess.STDOUT,
                    )
                    attempt["status"] = "ready"
                except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
                    attempt.update(status="failed", error=str(error))
                    raise
                finally:
                    save()

        identifier, name = select_simulator(runtime, devices, types, lambda device_type: command(
            "xcrun", "simctl", "create", "OFJ Assistant Recording", device_type, runtime
        ), boot)
        manifest.update(device=name, simulatorID=identifier)
        print(f"Native capture uses {name} ({identifier}), runtime {runtime}", flush=True)
        (output / "provenance.txt").write_text(
            f"{manifest['commit']}\n{manifest['xcode']}\n{sdk}\n{runtime}\n{name} ({identifier})\n"
        )
        save()
        products = temporary / "AssistantMenuDerivedData" / "Build" / "Products"
        plans = list(products.glob("OpenFoodJournalScreenshots*.xctestrun"))
        if len(plans) != 1:
            raise RuntimeError(f"Expected one screenshot UI-test plan; found {len(plans)}")
        for test in selected_tests(test_set):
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
