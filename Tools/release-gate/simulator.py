#!/usr/bin/env python3
"""Names the iOS simulator the release gate runs the suite on, as xcodebuild's -destination.

Run by run.sh, with python3 -I, when IOS_DESTINATION doesn't name one. It takes the first iPhone simulator on the
newest iOS the Mac has, by simctl's list; a simulator named otherwise, such as one a person named for their own work,
is left alone.
"""

import json
import subprocess
import sys

RUNTIME = "com.apple.CoreSimulator.SimRuntime.iOS-"


def version(runtime: str) -> tuple[int, ...] | None:
    """The iOS version of a runtime's identifier, such as (27, 2), or None for another platform or a form it can't
    read."""
    if not runtime.startswith(RUNTIME):
        return None
    parts = runtime[len(RUNTIME):].split("-")
    return tuple(int(part) for part in parts) if all(part.isdigit() for part in parts) else None


def destination(listing: dict) -> str | None:
    """The destination of the first available iPhone on the newest iOS in `listing`, simctl's
    `list devices available --json`, or None when it has none."""
    found = []
    for runtime, devices in listing.get("devices", {}).items():
        phones = [
            phone for phone in devices
            if phone.get("isAvailable", False) and phone.get("name", "").startswith("iPhone")
        ]
        if (ios := version(runtime)) is not None and phones:
            found.append((ios, phones[0]["udid"]))
    return f"platform=iOS Simulator,id={max(found)[1]}" if found else None


def main() -> int:
    listing = subprocess.run(
        ["xcrun", "simctl", "list", "devices", "available", "--json"], capture_output=True, text=True, check=True
    )
    found = destination(json.loads(listing.stdout))
    if found is None:
        print("simulator.py: no iPhone simulator; add one in Xcode, or name one in IOS_DESTINATION", file=sys.stderr)
        return 1
    print(found)
    return 0


if __name__ == "__main__":
    sys.exit(main())
