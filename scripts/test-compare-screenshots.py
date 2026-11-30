#!/usr/bin/env python3
# Tests scripts/compare-screenshots.py. A fake xcrun "exports" a folder standing in for a result bundle (its
# manifest.json and images), and a fake sips copies the image, which the fixtures write as a BMP already, so
# no Mac tool runs and it works on Linux. Run by scripts/ci-checks.sh; by hand with:
#   python3 scripts/test-compare-screenshots.py

import json
import os
import struct
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
SCRIPT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "compare-screenshots.py")

FAKE_XCRUN = r'''#!/bin/bash
# xcrun xcresulttool export attachments --path <bundle> --output-path <folder>
[ -f "$5/manifest.json" ] || { echo "Error: the bundle is not a valid result bundle" >&2; exit 1; }
cp -R "$5/." "$7"
'''
# sips -s format bmp <image> --out <bmp>
FAKE_SIPS = '#!/bin/bash\ncp "$4" "$6"\n'
WHITE, BLACK = b"\xff\xff\xff\xff", b"\x00\x00\x00\xff"


def bmp(width, height, black=()):
    """A 32-bit BMP, bottom-up as sips writes it, white but for the (x, y) pixels in black."""
    rows = b"".join(
        BLACK if (x, y) in black else WHITE for y in reversed(range(height)) for x in range(width))
    header = struct.pack("<IiiHHIIiiII", 40, width, height, 1, 32, 0, len(rows), 2835, 2835, 0, 0)
    return b"BM" + struct.pack("<IHHI", 14 + len(header) + len(rows), 0, 0, 14 + len(header)) + header + rows


class CompareScreenshotsTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = self.folder.name
        tools = os.path.join(self.root, "tools")
        os.mkdir(tools)
        for name, text in [("xcrun", FAKE_XCRUN), ("sips", FAKE_SIPS)]:
            path = os.path.join(tools, name)
            with open(path, "w") as file:
                file.write(text)
            os.chmod(path, 0o755)
        self.env = dict(os.environ, PATH=tools + os.pathsep + os.environ["PATH"])

    def tearDown(self):
        self.folder.cleanup()

    def bundle(self, name, shots):
        """A stand-in bundle; shots are (test, name, image, extra manifest fields)."""
        path = os.path.join(self.root, name)
        os.mkdir(path)
        tests = {}
        for number, (test, shot, image, extra) in enumerate(shots):
            exported = f"{number:08X}-ABCD-ABCD-ABCD-ABCDABCDABCD.png"
            with open(os.path.join(path, exported), "wb") as file:
                file.write(image)
            attachment = {
                "exportedFileName": exported,
                "suggestedHumanReadableName": f"{shot}_0_{number:08X}-BCDE-BCDE-BCDE-BCDEBCDEBCDE.png",
                "repetitionNumber": 1,
                "timestamp": 1000.0 + number,
            }
            attachment.update(extra)
            attachment = {key: value for key, value in attachment.items() if value is not None}
            tests.setdefault(test, []).append(attachment)
        with open(os.path.join(path, "manifest.json"), "w") as file:
            json.dump([{"testIdentifier": test, "attachments": items} for test, items in tests.items()], file)
        return path

    def compare(self, old, new):
        result = subprocess.run(
            [sys.executable, SCRIPT, old, new], capture_output=True, text=True, env=self.env)
        return result.returncode, result.stdout + result.stderr

    def test_identical_screenshots_pass(self):
        shots = [("A/testOne()", "01 list", bmp(2, 2), {}), ("A/testTwo()", "02 sheet", bmp(2, 2, {(0, 0)}), {})]
        code, out = self.compare(self.bundle("old", shots), self.bundle("new", shots))
        self.assertEqual(code, 0, out)
        self.assertIn("identical: 2", out)
        self.assertIn("different: 0", out)

    def test_one_changed_pixel_fails_and_names_the_screenshot(self):
        old = self.bundle("old", [("A/testOne()", "01 list", bmp(2, 2), {})])
        new = self.bundle("new", [("A/testOne()", "01 list", bmp(2, 2, {(1, 0)}), {})])
        code, out = self.compare(old, new)
        self.assertEqual(code, 1, out)
        self.assertIn('A/testOne() "01 list": 25.00% of pixels', out)

    def test_a_different_size_fails(self):
        old = self.bundle("old", [("A/testOne()", "01 list", bmp(2, 2), {})])
        new = self.bundle("new", [("A/testOne()", "01 list", bmp(2, 3), {})])
        code, out = self.compare(old, new)
        self.assertEqual(code, 1, out)
        self.assertIn("size 2x2, now 2x3", out)

    def test_a_screenshot_missing_on_either_side_fails(self):
        old = self.bundle("old", [("A/testOne()", "01 list", bmp(2, 2), {}), ("A/testOld()", "02 old", bmp(2, 2), {})])
        new = self.bundle("new", [("A/testOne()", "01 list", bmp(2, 2), {}), ("A/testNew()", "03 new", bmp(2, 2), {})])
        code, out = self.compare(old, new)
        self.assertEqual(code, 1, out)
        self.assertIn('missing in the new run: 1\n  A/testOld() "02 old"', out)
        self.assertIn('missing in the old run: 1\n  A/testNew() "03 new"', out)

    def test_a_retried_test_counts_its_last_attempt(self):
        old = self.bundle("old", [("A/testOne()", "01 list", bmp(2, 2), {})])
        # The first attempt comes later in the manifest and has the later timestamp, so only the
        # repetitionNumber says which is last.
        new = self.bundle("new", [
            ("A/testOne()", "01 list", bmp(2, 2), {"repetitionNumber": 2, "timestamp": 1.0}),
            ("A/testOne()", "01 list", bmp(2, 2, {(0, 0)}), {"repetitionNumber": 1, "timestamp": 9.0}),
        ])
        code, out = self.compare(old, new)
        self.assertEqual(code, 0, out)
        self.assertIn("identical: 1", out)

    def test_without_a_repetition_number_the_timestamp_decides(self):
        old = self.bundle("old", [("A/testOne()", "01 list", bmp(2, 2), {})])
        # Here the last attempt comes second, so neither the first nor the last in the manifest always wins.
        new = self.bundle("new", [
            ("A/testOne()", "01 list", bmp(2, 2, {(0, 0)}), {"repetitionNumber": None, "timestamp": 1.0}),
            ("A/testOne()", "01 list", bmp(2, 2), {"repetitionNumber": None, "timestamp": 9.0}),
        ])
        code, out = self.compare(old, new)
        self.assertEqual(code, 0, out)

    def test_two_bundles_without_screenshots_fail(self):
        code, out = self.compare(self.bundle("old", []), self.bundle("new", []))
        self.assertEqual(code, 2, out)
        self.assertIn("neither bundle has a screenshot", out)

    def test_a_bad_bundle_fails_with_its_error(self):
        old = self.bundle("old", [("A/testOne()", "01 list", bmp(2, 2), {})])
        bad = os.path.join(self.root, "bad")
        os.mkdir(bad)
        code, out = self.compare(old, bad)
        self.assertEqual(code, 2, out)
        self.assertIn("not a valid result bundle", out)


if __name__ == "__main__":
    unittest.main()
