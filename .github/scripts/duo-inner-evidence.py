"""Drive native editor actions on the unfolded Duo and retain display-3 pixels."""
import hashlib
import csv
import io
import shutil
import os
import struct
import time
from pathlib import Path


def line_boxes(tsv, width, height):
    header = tsv.find("level\tpage_num")
    if header == -1:
        return []
    lines = {}
    for word in csv.DictReader(io.StringIO(tsv[header:]), delimiter="\t", quoting=csv.QUOTE_NONE):
        if word.get("level") == "5" and word.get("text", "").strip():
            key = tuple(word[k] for k in ("page_num", "block_num", "par_num", "line_num"))
            lines.setdefault(key, []).append(word)
    result = []
    for words in lines.values():
        left = min(int(w["left"]) for w in words)
        right = max(int(w["left"]) + int(w["width"]) for w in words)
        top = min(int(w["top"]) for w in words)
        bottom = max(int(w["top"]) + int(w["height"]) for w in words)
        result.append({"text": " ".join(w["text"] for w in words), "x": (left+right)/(2*width), "y": (top+bottom)/(2*height)})
    return result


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

    tess = shutil.which("tesseract")
    if tess is None:
        run("install-ocr", ["brew", "install", "--formula", "tesseract"], dict(os.environ, HOMEBREW_NO_AUTO_UPDATE="1", HOMEBREW_NO_INSTALL_CLEANUP="1"), check=False)
        tess = shutil.which("tesseract") or next((str(p) for p in (Path("/opt/homebrew/bin/tesseract"), Path("/usr/local/bin/tesseract")) if p.is_file()), None)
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
        stdout = run(f"inner-text-{tag}", [tess, str(path), "stdout", "--psm", "11", "tsv"], check=False)[1] if tess else ""
        return path, line_boxes(stdout, 2853, 2007)

    def find(words, text):
        return next((r for r in words if text.casefold() in r["text"].casefold()), None)

    def require(words, text):
        if text.casefold() not in " ".join(w["text"].casefold() for w in words):
            raise RuntimeError(f"Expected {text!r} on the inner screen: {[w['text'] for w in words]}")

    pose = run("duo-state", [str(hub), udid, "state"])[1]
    if "inner display: live, landscape" not in pose:
        raise RuntimeError("Inner display did not activate: "+pose)
    manifest.update(selectedTests=[], captureMethod="Open simulated Duo; native inner touch and drag; simctl io --display=3", pose=pose.strip())
    failures = {}
    for screen in selected:
        env = dict(os.environ, SIMCTL_CHILD_OFJ_UI_TEST_MODE="1", SIMCTL_CHILD_OFJ_SCREENSHOT_MODE="1",
                   SIMCTL_CHILD_OFJ_FIXTURE_LOG_FOOD_PASS2="1", SIMCTL_CHILD_OFJ_DUO_PREVIEW_SCREEN=screen,
                   SIMCTL_CHILD_OFJ_FIXTURE_ART_RESOLUTION="high", SIMCTL_CHILD_OFJ_SCREENSHOT_ROUTE="foodBank", SIMCTL_CHILD_TZ="UTC")
        try:
            run("launch-"+screen, [*sim, "launch", "--terminate-running-process", udid, "k3vnc.OpenFoodJournal.dev",
                                    "-AppleLanguages", "(en)", "-AppleLocale", "en_US"], env)
            time.sleep(6)
            path, words = frame(screen+"-log")
            if screen != "log-food-art-high":
                # Toolbar geometry measured in the actual unfolded native sheet.
                finger("touch", .800, .072)
                path, words = frame(screen+"-editor")
            if screen == "log-food-discard-menu":
                finger("touch", .198, .072)
                path, words = frame(screen+"-presented")
                require(words, "Discard Changes")
            elif screen == "log-food-delete-menu":
                for i in range(7):
                    target = find(words, "Delete Food")
                    save = find(words, "Save Changes")
                    if target and .10 < target["y"] < (save["y"]-.025 if save else .855):
                        finger("touch", target["x"], target["y"])
                        break
                    finger("drag", .52, .76, .52, .23, .36)
                    path, words = frame(screen+f"-scroll-{i}")
                else:
                    run("inner-ax-delete", [str(hub), udid, "tap", "Delete Food", "--display", "inner"], check=False)
                    time.sleep(1)
                path, words = frame(screen+"-presented")
                require(words, "removed")
                require(words, "delete")
            elif screen == "log-food-expanded-editor":
                require(words, "Save Changes")
                require(words, "Berry yogurt bowl")
            elif screen == "log-food-art-high":
                require(words, "Add to")
                require(words, "Berry yogurt bowl")
            else:
                raise ValueError(screen)
            out = output / f"{screen}-{theme}.png"
            out.write_bytes(path.read_bytes())
            manifest["images"].append({"screen":screen,"appearance":theme,"file":out.name,
                "width":2853,"height":2007,"sha256":hashlib.sha256(out.read_bytes()).hexdigest()})
        except RuntimeError as error:
            failures[screen] = str(error)
            print(f"Inner capture {screen}: {error}", flush=True)
    manifest["innerTouches"] = events
    if failures:
        raise RuntimeError(str(failures))
