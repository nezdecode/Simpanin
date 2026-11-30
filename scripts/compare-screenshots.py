#!/usr/bin/env python3
# Compares the screenshots of two UI test runs, the proof that a refactor changed nothing on screen.
#   scripts/compare-screenshots.py <old.xcresult> <new.xcresult>
# Pairs them by test and attachment name; when a test ran more than once, its last attempt counts. Lists
# the identical, the different (with the share of pixels changed) and the missing, and exits 1 on any
# difference, 2 when a bundle can't be read. Needs xcrun xcresulttool and sips, so a Mac; scripts/test-compare-screenshots.py fakes both.

import json
import os
import re
import struct
import subprocess
import sys
import tempfile

# What the export adds to an attachment's name: "34 a mark_0_<UUID>.png".
EXPORT_SUFFIX = re.compile(r"_\d+_[0-9A-Fa-f-]{36}(\.\w+)?$")
IMAGES = (".png", ".jpg", ".jpeg", ".heic")


def run(command):
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(f"{command[0]} {command[1]} failed: {result.stderr.strip()}")


def screenshots(bundle, folder):
    """The last attempt's image for each (test, name)."""
    os.makedirs(folder)
    run(["xcrun", "xcresulttool", "export", "attachments", "--path", bundle, "--output-path", folder])
    with open(os.path.join(folder, "manifest.json")) as file:
        manifest = json.load(file)
    found = {}
    for test in manifest:
        for attachment in test["attachments"]:
            if not attachment["exportedFileName"].lower().endswith(IMAGES):
                continue
            key = (test["testIdentifier"], EXPORT_SUFFIX.sub("", attachment["suggestedHumanReadableName"]))
            # repetitionNumber first; the timestamp decides when it's missing or the same.
            rank = (attachment.get("repetitionNumber", 0), attachment.get("timestamp", 0))
            if key not in found or rank > found[key][0]:
                found[key] = (rank, os.path.join(folder, attachment["exportedFileName"]))
    return {key: path for key, (_, path) in found.items()}


def pixels(image, folder):
    """Width, height and rows of pixel bytes, read from sips's BMP."""
    bmp = os.path.join(folder, "image.bmp")
    run(["sips", "-s", "format", "bmp", image, "--out", bmp])
    with open(bmp, "rb") as file:
        data = file.read()
    (offset,) = struct.unpack_from("<I", data, 10)
    width, height, _, bits = struct.unpack_from("<iiHH", data, 18)
    stride = (width * bits + 31) // 32 * 4
    size = bits // 8
    rows = [data[offset + r * stride : offset + r * stride + width * size] for r in range(abs(height))]
    return width, abs(height), size, rows


def difference(old, new, folder):
    """None when identical, otherwise what differs."""
    old_width, old_height, size, old_rows = pixels(old, folder)
    new_width, new_height, _, new_rows = pixels(new, folder)
    if (old_width, old_height) != (new_width, new_height):
        return f"size {old_width}x{old_height}, now {new_width}x{new_height}"
    changed = sum(
        old_row[i : i + size] != new_row[i : i + size]
        for old_row, new_row in zip(old_rows, new_rows)
        if old_row != new_row
        for i in range(0, len(old_row), size)
    )
    return f"{100 * changed / (old_width * old_height):.2f}% of pixels" if changed else None


def main(old_bundle, new_bundle):
    with tempfile.TemporaryDirectory() as folder:
        try:
            old = screenshots(old_bundle, os.path.join(folder, "old"))
            new = screenshots(new_bundle, os.path.join(folder, "new"))
            if not old and not new:
                # Comparing nothing would read as a clean proof.
                print("compare-screenshots.py: neither bundle has a screenshot", file=sys.stderr)
                return 2
            different = {key: difference(old[key], new[key], folder) for key in sorted(old.keys() & new.keys())}
        except (RuntimeError, OSError, ValueError, KeyError, struct.error) as error:
            print(f"compare-screenshots.py: couldn't read the screenshots: {error!r}", file=sys.stderr)
            return 2
    different = {key: what for key, what in different.items() if what}
    print(f"identical: {len(old.keys() & new.keys()) - len(different)}")
    for title, keys in [
        ("different", different),
        ("missing in the new run", old.keys() - new.keys()),
        ("missing in the old run", new.keys() - old.keys()),
    ]:
        print(f"{title}: {len(keys)}")
        for test, name in sorted(keys):
            print(f"  {test} \"{name}\"" + (f": {different[(test, name)]}" if title == "different" else ""))
    return 1 if different or old.keys() != new.keys() else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: scripts/compare-screenshots.py <old.xcresult> <new.xcresult>")
    sys.exit(main(sys.argv[1], sys.argv[2]))
