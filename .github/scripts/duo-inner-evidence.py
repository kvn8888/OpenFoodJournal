"""Drive native editor actions on the unfolded Duo and retain display-3 pixels."""
import hashlib
import json
import os
import struct
import time
from pathlib import Path


def capture(run, temporary, products, udid, output, diagnostics, selected, theme, manifest):
    hub = temporary / "devicehubctl"
    source = temporary / "devicehubctl.swift"
    url = ("https://raw.githubusercontent.com/ChrisThoma/devicehubctl/"
           "148ef17458afa7370e9109b94f395cc3f162081f/Sources/devicehubctl/main.swift")
    if not hub.exists():
        run("open-devicehub", ["open", "-a", "DeviceHub"])
        run("fetch-devicehubctl", ["curl", "-fsSL", url, "-o", str(source)])
        if hashlib.sha256(source.read_bytes()).hexdigest() != "42dcca886bcff8825ab947d125a205b44422a91e1d019f376bbaabf2785b0004":
            raise ValueError("Unexpected Device Hub helper")
        run("build-devicehubctl", ["xcrun", "swiftc", str(source), "-o", str(hub)])
        run("build-ocr", ["xcrun", "swiftc", str(Path(__file__).with_name("duo-inner-ocr.swift")), "-o", str(temporary/"inner-ocr")])
        for attempt in range(3):
            code, _ = run(f"unfold-device-{attempt}", ["xcrun", "swift", str(source), udid, "pose", "open"], check=False)
            if code == 0:
                break
            time.sleep(4)
        else:
            # A cold Device Hub window sometimes stops answering AX. The same
            # pinned helper can drive the simulated hinge directly.
            run("open-simulated-hinge", [str(hub), udid, "hinge", "180", "2"])
            time.sleep(3)

        run("install-fixture", ["xcrun", "simctl", "install", udid, str(products/"Debug-iphonesimulator/OpenFoodJournal.app")])

    sim = ["xcrun", "simctl"]
    events = []
    def finger(action, *coords):
        run(f"inner-finger-{len(events)}", [str(hub), udid, action, *map(str, coords), "--display", "inner"])
        events.append([action, *coords])
        time.sleep(1.0)

    def frame(tag):
        path = diagnostics / f"inner-{tag}.png"
        run(f"inner-shot-{tag}", [*sim, "io", udid, "screenshot", "--display=3", str(path)])
        data = path.read_bytes()
        if struct.unpack(">II", data[16:24]) != (2853, 2007):
            raise ValueError("Expected the unfolded 2853×2007 display-3 canvas")
        _, stdout = run(f"inner-text-{tag}", [str(temporary/"inner-ocr"), str(path)])
        return path, json.loads(stdout)

    def find(words, text):
        return next((r for r in words if text.casefold() in r["text"].casefold()), None)

    def require(words, text):
        if find(words, text) is None:
            raise RuntimeError(f"Expected {text!r} on the inner screen: {[w['text'] for w in words]}")

    pose = run("duo-state", [str(hub), udid, "state"])[1]
    if "inner display: live, landscape" not in pose:
        raise RuntimeError("Inner display did not activate: "+pose)
    manifest.update(selectedTests=[], captureMethod="Open simulated Duo; native inner touch and drag; simctl io --display=3", pose=pose.strip())
    for screen in selected:
        env = dict(os.environ, SIMCTL_CHILD_OFJ_UI_TEST_MODE="1", SIMCTL_CHILD_OFJ_SCREENSHOT_MODE="1",
                   SIMCTL_CHILD_OFJ_FIXTURE_LOG_FOOD_PASS2="1", SIMCTL_CHILD_OFJ_DUO_PREVIEW_SCREEN=screen,
                   SIMCTL_CHILD_OFJ_SCREENSHOT_ROUTE="foodBank", SIMCTL_CHILD_TZ="UTC")
        run("launch-"+screen, [*sim, "launch", "--terminate-running-process", udid, "k3vnc.OpenFoodJournal.dev",
                                "-AppleLanguages", "(en)", "-AppleLocale", "en_US"], env)
        time.sleep(6)
        path, words = frame(screen+"-editor")
        require(words, "Save Changes")
        if screen == "log-food-discard-menu":
            require(words, "draft")
            # The toolbar X is on the leading edge of the system's centered
            # sheet. Its point was measured in the preceding native Duo image.
            finger("touch", 0.198, 0.072)
            path, words = frame(screen+"-presented")
            require(words, "Discard Changes")
        elif screen == "log-food-delete-menu":
            for i in range(7):
                target = find(words, "Delete Food")
                if target and .10 < target["y"] < .82:
                    break
                finger("drag", .52, .76, .52, .23, .36)
                path, words = frame(screen+f"-scroll-{i}")
            else:
                raise RuntimeError("Delete Food was not visible above the pinned Save button")
            finger("touch", target["x"], target["y"])
            path, words = frame(screen+"-presented")
            require(words, "Delete Berry yogurt bowl")
            require(words, "removed")
        elif screen == "log-food-expanded-editor":
            require(words, "Berry yogurt bowl")
        else:
            raise ValueError(screen)
        out = output / f"{screen}-{theme}.png"
        out.write_bytes(path.read_bytes())
        manifest["images"].append({"screen":screen,"appearance":theme,"file":out.name,
            "width":2853,"height":2007,"sha256":hashlib.sha256(out.read_bytes()).hexdigest()})
    manifest["innerTouches"] = events
