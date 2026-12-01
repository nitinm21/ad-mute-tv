#!/usr/bin/env python3
"""Replay a saved TV logcat through ad_mute_tv.sh on your computer, with mute and the clock faked.

Usage: tools/replay.py <logcat file> [--year 2026] [--from HH:MM:SS] [--to HH:MM:SS]

The file is `logcat -d -v time -b all` (11-28 16:25:26.271 ...) or `-v epoch` output. Prints the
watcher's decisions, one line each, as ad_mute.log would show them on the TV.
"""
import argparse
import datetime
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TIME = re.compile(r"^(\d\d)-(\d\d) (\d\d):(\d\d):(\d\d)\.(\d{3}) ")
EPOCH = re.compile(r"^\s*(\d{9,11})\.(\d{3})\s")
TAG = re.compile(r"^([VDIWEF])/([^(]*?)\s*\(\s*(\d+)\):\s?")  # D/OMX_VDEC(  670): -> 670 670 D OMX_VDEC:
KEEP = re.compile(r"\[VO\] h_width=|OMX_VDEC: flush: port|offtunnel\] new-frame: .*first"
                  r"|onPlaybackStateChanged\(\): com\.amazon\.amazonvideo\.livingroom : PlaybackState"
                  r"|Navigated to https://www\.youtube\.com/tv|isTypeSupported\(\"video/(mp4|webm); codecs=\\\"(avc1|av01|vp09)[^;]*; enable|isTypeSupported\(\"audio/"
                  r"|Creating SbPlayerPrivateImpl|CreateVideoMediaCodec: video_codec|Video EOS enqueued")


def to_epoch_lines(path, year, start, end):
    rows = []
    with open(path, errors="replace") as f:
        for line in f:
            m = TIME.match(line)
            if m:
                mo, d, h, mi, s, ms = map(int, m.groups())
                if start and f"{h:02}:{mi:02}:{s:02}" < start:
                    continue
                if end and f"{h:02}:{mi:02}:{s:02}" > end:
                    continue
                t = datetime.datetime(year, mo, d, h, mi, s).timestamp()
                rest = line[m.end():]
                g = TAG.match(rest)
                if g:
                    lvl, tag, pid = g.groups()
                    rest = f"{pid} {pid} {lvl} {tag}: {rest[g.end():]}"
                rows.append((t + ms / 1000, f"{int(t)}.{ms:03} {rest}"))
                continue
            m = EPOCH.match(line)
            if m:
                rows.append((int(m.group(1)) + int(m.group(2)) / 1000, line.lstrip()))
    rows = [r for r in rows if KEEP.search(r[1])]
    rows.sort(key=lambda r: r[0])  # kernel lines are logged out of order
    return "".join(r[1] for r in rows)


def main():
    p = argparse.ArgumentParser()
    p.add_argument("log")
    p.add_argument("--year", type=int, default=datetime.date.today().year)
    p.add_argument("--from", dest="start")
    p.add_argument("--to", dest="end")
    a = p.parse_args()
    data = to_epoch_lines(a.log, a.year, a.start, a.end)
    with tempfile.TemporaryDirectory() as d:
        env = dict(os.environ, AD_MUTE_DRY="1", AD_MUTE_DIR=d)
        subprocess.run(["sh", os.path.join(HERE, "..", "ad_mute_tv.sh")], input=data, text=True,
                       env=env, check=True)
        out = os.path.join(d, "ad_mute.log")
        sys.stdout.write(open(out).read() if os.path.exists(out) else "(no decisions)\n")


if __name__ == "__main__":
    main()
