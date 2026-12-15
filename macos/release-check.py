#!/usr/bin/env python3
# MODIFIED by Clover Terminal: release gate for placeholder URLs.
"""Fail a release build while source/update placeholders remain.

Usage: python3 macos/release-check.py "dist/macos/Clover Terminal.app"

Checks the About panel binary string, the shipped SOURCE.txt and Info.plist.
Exit 0 when every placeholder is replaced; exit 1 with a list otherwise.
"""
import pathlib
import subprocess
import sys

PLACEHOLDERS = ("example.invalid", "<CLOVER-REPO-URL-PLACEHOLDER>")


def texts(app: pathlib.Path):
    out = []
    res = app / "Contents" / "Resources"
    for rel in ("SOURCE.txt",):
        p = res / rel
        if p.exists():
            out.append((rel, p.read_text(errors="replace")))
    info = app / "Contents" / "Info.plist"
    if info.exists():
        out.append(("Info.plist", info.read_text(errors="replace")))
    exe = app / "Contents" / "MacOS" / "Clover"
    if exe.exists():
        r = subprocess.run(["strings", str(exe)], capture_output=True, text=True)
        out.append(("Clover binary", r.stdout))
    return out


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    app = pathlib.Path(sys.argv[1])
    hits = []
    for label, text in texts(app):
        for token in PLACEHOLDERS:
            if token in text:
                hits.append((token, label))
    if hits:
        print("RELEASE BLOCKED: placeholders remain. Replace the real Clover Terminal repository URL in:")
        for token, label in hits:
            print(f"  -- {token} in {label}")
        print("See docs/RELEASING.md, section 'Placeholders to replace before shipping'.")
        return 1
    print("release check passed: no placeholder URLs remain")
    return 0


if __name__ == "__main__":
    sys.exit(main())
