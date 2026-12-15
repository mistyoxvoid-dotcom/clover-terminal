#!/usr/bin/env python3
"""Fail the build when the shipped app still shows the old name.

It reads every page, script and style sheet in the bundle's web folder, the
Info.plist, and the text inside the universal binaries: the app and its helper
programs. It fails when "tradoor" appears anywhere but in an internal name
listed below, or in the About credit. It also fails on any hostname
that contains "tradoor", even inside an allowed credit.

    macos/brand-check.py "dist/macos/Clover Terminal.app"
"""
import os
import re
import subprocess
import sys

# MODIFIED by Clover Terminal (Item 4): the user agent sent to the exchanges now reads clover-terminal/<version>, so there is no tradoor/<version> entry left.
# Internal names we keep on purpose. Each one is below a name a user could see,
# or a name another program knows us by, so changing it buys nothing and breaks
# something: the server's headers, the browser's stored data, the exchange's
# protocol. The reason is printed, so the list can be read in the build log.
IDENTIFIERS = [
    ("x-tradoor-owner", "request header: one browser's own id"),
    ("x-tradoor-session", "request header: a signed-in session's token"),
    ("tradoor_session", "cookie name"),
    ("tradoor_wasm", "the WebAssembly package's file names"),
    ("tradoor-trade", "IndexedDB name and worker name for trading keys"),
    (r"(fx-)?tradoor\.[a-z0-9]+", "script ids, such as fx-tradoor.obv"),
    ("TRADOOR_KEY_INDEX", "default key index on Lighter"),
    (r"TRADOOR_[A-Z0-9_]+", "settings read from the environment, as TRADOOR_PG_BIN"),
    ("__tradoorClients", "name on globalThis, read by a debug line"),
    ("__tradoorSend", "name on globalThis, used in development"),
    ("tradoorKept", "name on self, the kept-candles cache"),
    ("tradoorSeconds", "name on self, the open-trade clock"),
    ("tradoorVenues", "name on self, the venue pack"),
    ("tradoor-heatmap", "IndexedDB name: heatmap cells"),
    ("tradoor-alerts", "stored data name: alerts"),
    ("tradoor-footprint", "stored data name: footprint"),
    ("tradoor-heat-steps", "localStorage name"),
    ("tradoor-optimizer", "localStorage name"),
    ("tradoor-local-sign-in", "event name for the local sign-in"),
    ("tradoor.history", "stored data name: history settings"),
    ("tradoor.footprint", "stored data name: footprint settings"),
    ("tradoor_server", "crate name in symbols and panic paths"),
    ("tradoor_recorder", "crate name in symbols and panic paths"),
    ("tradoor_store", "crate name in symbols and panic paths"),
    ("tradoor_codec", "crate name in symbols and panic paths"),
    ("tradoor_ingest", "crate name in symbols and panic paths"),
    ("tradoor_limits", "crate name in symbols and panic paths"),
    ("tradoor_frost_script", "crate name in symbols and panic paths"),
    ("tradoor-server", "helper program name"),
    ("tradoor-recorder", "helper program name"),
    ("tradoor-backfill", "helper program name"),
    ("tradoor-messenger", "salt for the messenger's message signatures"),
    ("/stream/tradoor", "Orderly's websocket path"),
]

# Text inside a database migration. These files cannot change: refinery keeps a
# checksum of each applied migration, so an edit stops a database made by an
# earlier build from opening. The words are comments, never shown.
EMBEDDED = [
    ("-- tradoor schema v1.", "comment in migration V1"),
    ("-- the showcase to draw it on, live, with tradoor's own engine: no picture kept.", "comment in migration V40"),
    ("-- Who opened tradoor today, so the day's count survives a restart: a one-way", "comment in migration V59"),
    ("-- tradoor messenger: one room every reader sees and anyone may write in.", "comment in migration V41"),
    ("-- tradoor messenger's settings, set by the moderator on the status page:", "comment in migration V42"),
]

# The About panel and the bundle's own credit line may name the work this build
# comes from. Nothing else may.
CREDITS = [
    "A native macOS build of Tradoor Terminal.",
    "Original work: Tradoor Terminal",
    "Copyright its authors: rsalianto and the Tradoor contributors.",
    "github.com/tradoor-terminal/tradoor",
    "Clover Terminal. Built on Tradoor Terminal by rsalianto; AGPL-3.0. See Credits.",
    "Clover Terminal. Built on Tradoor Terminal by rsalianto; GNU AGPL-3.0. See Credits.",
]

# One bare word, allowed only in the app program itself: the local database's
# name and role, kept so a data folder made by an earlier build still opens.
APP_ONLY = [
    ("tradoor", "database name and role, and the data folder's name"),
]

# A path in the source tree, in a panic message: /…/tradoor/bins/server/src/….rs
SOURCE_PATH = re.compile(r"/tradoor/(bins|crates|libs|web|scripts|target)/")

TEXT = (".js", ".mjs", ".html", ".css", ".json", ".svg", ".txt", ".webmanifest", ".wasm")

# MODIFIED by Clover Terminal: any hostname that contains the old name fails, in text and in binaries,
# even in a credit line or an identifier list.
HOST = re.compile(r"(?i)\b(?:https?://)?((?:[a-z0-9-]+\.)+(?:com|net|org|io|xyz|dev|app|ai|co|me|tv|so|gg|to|sh|info|site|online))\b")


WORD = re.compile(r"(?<![A-Za-z0-9_])tradoor(?![A-Za-z0-9_])", re.IGNORECASE)


def scan_text(text: str, where: str, problems: list[str], extra=(), words_only=False) -> None:
    for number, line in enumerate(text.splitlines(), 1):
        if "tradoor" not in line.lower():
            continue
        raw = line.strip()
        bad_host = False
        for m in HOST.finditer(raw):
            if "tradoor" in m.group(1).lower():
                problems.append(f"{where}:{number}: hostname {m.group(1)}: {raw[:120]}")
                bad_host = True
        if bad_host:
            continue
        for credit in CREDITS:
            line = line.replace(credit, " ")
        for embedded, _ in EMBEDDED:
            line = line.replace(embedded, " ")
        line = SOURCE_PATH.sub(" ", line)
        for pattern, _ in IDENTIFIERS:
            line = re.sub(pattern, " ", line, flags=re.IGNORECASE if pattern.isupper() else 0)
        for pattern, _ in extra:
            line = line.replace(pattern, " ")
        if words_only:
            # A program holds machine code that reads as text, and fragments of
            # names. Only a word on its own, in a line long enough to be a
            # message, is worth a look; the page itself is read strictly above.
            if len(raw) < 12 or not WORD.search(line):
                continue
        elif "tradoor" not in line.lower():
            continue
        problems.append(f"{where}:{number}: {raw[:160]}")


def strings(path: str) -> str:
    out = subprocess.run(["strings", "-a", path], capture_output=True, text=True, errors="replace")
    return out.stdout


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: macos/brand-check.py <path to the .app>")
        return 2
    app = os.path.abspath(sys.argv[1])
    print("Internal names this build keeps, and why:")
    for pattern, why in IDENTIFIERS:
        print(f"  {pattern:<30} {why}")
    for pattern, why in APP_ONLY:
        print(f"  {pattern:<30} {why} (the app program only)")
    for text, why in EMBEDDED:
        print(f"  {text[:28]:<30} {why}")
    print(f"Allowed credit lines: {len(CREDITS)}")
    print()

    problems: list[str] = []
    web = os.path.join(app, "Contents", "Resources", "web")
    for folder, _, files in os.walk(web):
        for name in files:
            if not name.endswith(TEXT):
                continue
            path = os.path.join(folder, name)
            try:
                text = open(path, encoding="utf-8", errors="ignore").read()
            except OSError:
                continue
            scan_text(text, os.path.relpath(path, app), problems)

    plist = os.path.join(app, "Contents", "Info.plist")
    scan_text(open(plist, encoding="utf-8", errors="ignore").read(), "Contents/Info.plist", problems)

    main = os.path.join(app, "Contents", "MacOS", "Clover")
    scan_text(strings(main), os.path.relpath(main, app), problems, extra=APP_ONLY, words_only=True)
    helpers = sorted(
        os.path.join(app, "Contents", "Resources", "bin", n)
        for n in os.listdir(os.path.join(app, "Contents", "Resources", "bin"))
    )
    for path in helpers:
        scan_text(strings(path), os.path.relpath(path, app), problems, words_only=True)
    binaries = [main] + helpers

    if problems:
        print(f"FAILED: the old name is in the app in {len(problems)} place(s):")
        for line in problems[:80]:
            print("  " + line)
        if len(problems) > 80:
            print(f"  ... and {len(problems) - 80} more")
        print("\nChange the words to Clover Terminal, or add the name to IDENTIFIERS")
        print("in macos/brand-check.py with the reason it must stay.")
        return 1

    print(f"passed: {len(binaries)} binaries, the web pages and Info.plist hold no old name")
    return 0


if __name__ == "__main__":
    sys.exit(main())
