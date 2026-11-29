"""Replays a real evening of TV log lines through the watcher and checks every decision.

The fixture holds only the driver lines the watcher reads, from a Philips R8G on 2026-11-28:
13 normal seeks, one mid-episode ad break, and two ads that Netflix played after a seek.
prime_evening.log holds Prime Video's media-session lines from the same TV and day: an ad before a
movie, one mid-movie ad break, more than ten seeks, pauses, and titles that started with no ad.
youtube_evening.log holds the YouTube app's player lines from the same TV and day, with the video
IDs replaced: five ad breaks before a video (two of them with two ads), four videos that started
with no ad, and several previews on the home page.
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
    return [re.sub(r"^.*?(ad break|next ad|switch|sound)", r"\1", line) for line in out.splitlines()]


class ReplayTest(unittest.TestCase):
    def test_evening(self):
        self.assertEqual(decisions("evening.log"), EXPECTED)

    def test_prime_evening(self):
        self.assertEqual(decisions("prime_evening.log"), EXPECTED_PRIME)

    def test_youtube_evening(self):
        self.assertEqual(decisions("youtube_evening.log"), EXPECTED_YOUTUBE)


EXPECTED = [
    "ad break started (video switch): muted (true)",
    "ad break ended (switched back to the movie): unmuted (muted=false)",
    "ad break started (a stream started at 0): muted (true)",
    "ad break ended (switched back to the movie): unmuted (muted=false)",
    "ad break started (a stream started at 0): muted (true)",
    "ad break ended (switched back to the movie): unmuted (muted=false)",
]

EXPECTED_PRIME = [
    "ad break started (Prime Video took away seeking): muted (true)",
    "ad break ended (Prime Video gave seeking back): unmuted (muted=false)",
    "ad break started (Prime Video took away seeking): muted (true)",
    "ad break ended (Prime Video gave seeking back): unmuted (muted=false)",
]

EXPECTED_YOUTUBE = [
    "ad break started (YouTube prepared two videos): muted (true)",
    "next ad in the break (1920x1080 at 25 fps is the ad's format)",
    "ad break ended (the video's player started): unmuted (muted=false)",
    "ad break started (YouTube prepared two videos): muted (true)",
    "ad break ended (the video's player started (1920x804 at 25 fps)): unmuted (muted=false)",
    "ad break started (YouTube prepared two videos): muted (true)",
    "ad break ended (the video's player started (3840x2160 at 25 fps)): unmuted (muted=false)",
    "ad break started (YouTube prepared two videos): muted (true)",
    "ad break ended (the video's player started): unmuted (muted=false)",
    "ad break started (YouTube prepared two videos): muted (true)",
    "next ad in the break (1920x1080 at 25 fps is the ad's format)",
    "ad break ended (the video's player started): unmuted (muted=false)",
]

if __name__ == "__main__":
    unittest.main()
