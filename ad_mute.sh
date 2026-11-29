#!/usr/bin/env bash
# Start, stop and inspect the Netflix, Prime Video and YouTube ad-mute watcher on the TV. Run this on your computer.
# The watcher itself is ad_mute_tv.sh. It runs on the TV and stops when the TV reboots,
# so run this script again after a reboot (USB debugging must still be on).
#
# Usage: TV_HOST=192.168.1.50 ./ad_mute.sh --check    # read-only: can this TV run the watcher?
#        TV_HOST=192.168.1.50 ./ad_mute.sh            # push the watcher to the TV and (re)start it
#        TV_HOST=192.168.1.50 ./ad_mute.sh --status   # is it running? last log lines
#        TV_HOST=192.168.1.50 ./ad_mute.sh --log      # the whole log
#        TV_HOST=192.168.1.50 ./ad_mute.sh --stop     # stop, and unmute if it had muted
#        TV_HOST=192.168.1.50 ./ad_mute.sh --remove   # stop and delete its files from the TV
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in ''|--check|--status|--log|--stop|--remove) ;; *) sed -n '2,11p' "$0"; exit 2 ;; esac
if [ -z "${TV_HOST:-}" ]; then
  echo "Set TV_HOST to the TV's IP address, for example: TV_HOST=192.168.1.50 ./ad_mute.sh --check" >&2
  exit 2
fi
PY=.venv/bin/python
if [ ! -x "$PY" ]; then          # first run: a private Python environment with the ADB client
  echo "First run: installing the ADB client into .venv ..." >&2
  python3 -m venv .venv
  .venv/bin/pip install --quiet -r requirements.txt
fi
tv() { "$PY" -I tools/tv.py "$@"; }
D=/data/local/tmp
# Kills the watcher's whole process group (setsid made it the group leader), so its logcat, grep and
# guard loop go with it. Restores the sound if the watcher had muted it.
STOP="p=\$(cat $D/ad_mute.pid 2>/dev/null); if [ -n \"\$p\" ] && [ -d /proc/\$p ]; then kill -- -\$p 2>/dev/null; echo stopped; else echo 'was not running'; fi; rm -f $D/ad_mute.pid
read -r m t w s < $D/ad_mute.state 2>/dev/null
if [ \"\$m\" = ad ] && [ \"\$w\" = 1 ] && dumpsys audio | awk '/^- STREAM_MUSIC:/{f=1;next} f&&/Muted:/{print \$2;f=0}' | grep -q true; then cmd input keyevent 164; echo 'sound restored'; fi
echo movie > $D/ad_mute.state"
# Read-only. Prints the facts the watcher depends on, then a verdict.
CHECK='soc=$(getprop ro.soc.manufacturer); [ -n "$soc" ] || soc=$(getprop ro.board.platform)
echo "TV:        $(getprop ro.product.brand) $(getprop ro.product.model), Android $(getprop ro.build.version.release)"
echo "Chip:      $soc $(getprop ro.soc.model)"
nf=no; pm list packages com.netflix.ninja | grep -q "^package:com.netflix.ninja$" && nf=yes
echo "Netflix:   $nf"
pv=no; pm list packages com.amazon.amazonvideo.livingroom | grep -q "^package:com.amazon.amazonvideo.livingroom$" && pv=yes
echo "Prime Video: $pv"
yt=no; pm list packages com.google.android.youtube.tv | grep -q "^package:com.google.android.youtube.tv$" && yt=yes
echo "YouTube:   $yt"
a=$(logcat -d 2>/dev/null | grep -c "offtunnel\] new-frame: .*first")
v=$(logcat -d 2>/dev/null | grep -c "\[VO\] h_width=")
echo "Signals in the log now: $a audio-start lines, $v video-switch lines"
rt=no; case "$soc$(getprop ro.board.platform)" in *[Rr]ealtek*|*rtd*) rt=yes ;; esac
if [ $pv = yes ]; then echo "Prime Video ads: yes. That signal comes from the app, not from the chip. The RESULT below is for Netflix."; fi
if [ $yt = yes ]; then echo "YouTube ads: yes. That signal comes from the app, not from the chip. The RESULT below is for Netflix."; fi
if [ $nf = no ] && { [ $pv = yes ] || [ $yt = yes ]; }; then echo "RESULT: yes. Netflix is not installed, and Prime Video and YouTube need no driver signals. Start the watcher with ./ad_mute.sh"
elif [ $nf = no ]; then echo "RESULT: no. Netflix (com.netflix.ninja), Prime Video (com.amazon.amazonvideo.livingroom) and YouTube (com.google.android.youtube.tv) are not installed."
elif [ "$a" -gt 0 ] && [ "$v" -gt 0 ]; then echo "RESULT: yes. Both signals are present. Start the watcher with ./ad_mute.sh"
elif [ "$a" -gt 0 ] || [ "$v" -gt 0 ]; then echo "RESULT: partly. Only one signal is present. Play Netflix, seek once, wait for an ad break, then run --check again."
elif [ $rt = yes ]; then echo "RESULT: not yet known. This is a Realtek TV but the log has no signal lines. Play Netflix for a minute, seek once, then run --check again."
else echo "RESULT: no signal lines. This TV does not have the Realtek drivers the watcher reads. Play Netflix, seek once and run --check again to be sure."
fi'
case "${1:-}" in
  --check)
    tv "$CHECK" ;;
  --status)
    tv "if [ -f $D/ad_mute.pid ] && [ -d /proc/\$(cat $D/ad_mute.pid) ]; then echo \"running, pid \$(cat $D/ad_mute.pid), state: \$(cat $D/ad_mute.state)\"; else echo 'not running'; fi; tail -5 $D/ad_mute.log 2>/dev/null" ;;
  --log)
    tv "cat $D/ad_mute.log.old $D/ad_mute.log 2>/dev/null" ;;
  --stop)
    tv "$STOP" ;;
  --remove)
    tv "$STOP; rm -f $D/ad_mute_tv.sh $D/ad_mute.state $D/ad_mute.ignore $D/ad_mute.ytp $D/ad_mute.ytw $D/ad_mute.log $D/ad_mute.log.old; echo 'files removed'" ;;
  '')
    tv "$STOP" >/dev/null
    tv --push ad_mute_tv.sh $D/ad_mute_tv.sh >/dev/null
    tv "chmod 755 $D/ad_mute_tv.sh; setsid nohup sh $D/ad_mute_tv.sh >/dev/null 2>&1 < /dev/null & sleep 2; if [ -d /proc/\$(cat $D/ad_mute.pid) ]; then echo \"ad-mute watcher running, pid \$(cat $D/ad_mute.pid)\"; else echo 'ERROR: watcher did not start'; exit 1; fi" ;;
esac
