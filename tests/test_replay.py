"""Replays a real evening of TV log lines through the watcher and checks every decision.

The fixture holds only the driver lines the watcher reads, from a Philips R8G on 2026-11-28:
13 normal seeks, one mid-episode ad break, and two ads that Netflix played after a seek.
Run: python3 -m unittest discover -s tests -v
"""
import os
import re
import subprocess
import sys
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def decisions(fixture):
    out = subprocess.run(
        [sys.executable, os.path.join(ROOT, "tools", "replay.py"),
         os.path.join(ROOT, "tests", "fixtures", fixture)],
        capture_output=True, text=True, check=True).stdout
    return [re.sub(r"^.*?(ad break|switch|sound)", r"\1", line) for line in out.splitlines()]


class ReplayTest(unittest.TestCase):
    def test_evening(self):
        self.assertEqual(decisions("evening.log"), EXPECTED)


EXPECTED = [
    "ad break started (video switch): muted (true)",
    "ad break ended (switched back to the movie): unmuted (muted=false)",
    "ad break started (a stream started at 0): muted (true)",
    "ad break ended (switched back to the movie): unmuted (muted=false)",
    "ad break started (a stream started at 0): muted (true)",
    "ad break ended (switched back to the movie): unmuted (muted=false)",
]

if __name__ == "__main__":
    unittest.main()
