#!/usr/bin/env python3
"""Build specific, human-authored TestFlight UAT instructions (not public What's New)."""
import argparse
import re
import subprocess
from pathlib import Path

MAX_CHARS = 4_000
REQUIRED = ("Where:", "Test:", "Expected:")


def render(source, version, build):
    body = source.strip()
    if not body:
        raise ValueError("Missing curated Preview UAT notes.")
    sections = re.split(r"\n\s*\n", body)
    for section in sections:
        lines = [line.strip() for line in section.splitlines() if line.strip()]
        if (len(lines) < 4 or lines[0].startswith(REQUIRED)
                or any(not any(line.startswith(prefix) and line[len(prefix):].strip()
                               for line in lines[1:]) for prefix in REQUIRED)):
            raise ValueError("Each Preview test section needs a heading, Where:, Test:, and Expected: instructions.")
    if any(ord(ch) < 32 and ch not in "\n" for ch in body):
        raise ValueError("Preview UAT notes contain control characters.")
    notes = f"OFJ Preview {version} (build {build}) — What to test\n\n{body}\n"
    if len(notes) > MAX_CHARS:
        raise ValueError(f"Preview UAT notes have {len(notes)} characters; App Store Connect allows {MAX_CHARS}.")
    return notes


def git_quiet_diff(previous, *paths):
    return subprocess.run(["git", "diff", "--quiet", previous, "HEAD", "--", *paths],
                          check=False).returncode


def require_fresh_source(previous, source):
    if not previous:
        return
    tree_diff = git_quiet_diff(previous)
    if tree_diff not in (0, 1):
        raise ValueError("Cannot determine previous Preview source tree.")
    if tree_diff == 1:
        notes_diff = git_quiet_diff(previous, str(source))
        if notes_diff != 1:
            raise ValueError("Update metadata/preview/what-to-test.txt for this Preview build instead of reusing stale notes.")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--previous-ref", default="")
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    try:
        require_fresh_source(args.previous_ref, args.source)
        notes = render(args.source.read_text(encoding="utf-8"), args.version, args.build)
        args.output.write_text(notes, encoding="utf-8")
    except (OSError, ValueError) as error:
        raise SystemExit(f"Preview UAT notes validation failed: {error}")
    print(f"Validated {len(notes)} characters of curated, screen-by-screen Preview UAT notes.")


if __name__ == "__main__":
    main()
