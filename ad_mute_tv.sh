#!/system/bin/sh
# Mutes Netflix and Prime Video ad breaks on a Realtek Google TV (tested on the Philips R8G). Runs ON
# THE TV as the shell user. No root.
#
# PRIME VIDEO (com.amazon.amazonvideo.livingroom) says when an ad plays, in its public media session.
# During an ad it takes away the seek, fast-forward and rewind actions, and it gives them back the
# moment the movie starts. Bluetooth's media bridge logs every change of that session:
#   AudioMediaPlayerWrapper: onPlaybackStateChanged(): com.amazon... : PlaybackState {state=PLAYING(3),
#     position=0, ..., speed=0.0, ..., actions=1049095, ...       an ad    (no ACTION_SEEK_TO, bit 256)
#     position=0, ..., speed=1.0, ..., actions=1049455, ...       the movie
# Seen 2026-11-28 on a 96 s ad before a movie: the actions dropped 0.1 s before the ad's first frame
# and came back on the movie's first frame. Pause, resume and seeks in the movie keep the seek bit.
# (The ad is stitched into the movie's stream, so the Realtek signals below do not show it: the player
# position is the movie position plus the ads played so far.) This is a level signal, so the guard
# loop also reads it from `dumpsys media_session` every POLL seconds and repairs a missed line.
#
# NETFLIX:
# Netflix gives no ad signal of its own (no text in the accessibility tree, no log line, its
# media-session position keeps counting through ads, screenshots are empty). Two driver signals do:
#
# 1. AUDIO START (a level signal: "this stream is an ad"). After every seek (a decoder flush) and
#    every new decoder (a title or the next episode starting) the Realtek audio HAL logs the first
#    audio frame it writes. A plain pause and resume logs none.
#      [offtunnel] new-frame: pts=<ms> ms ..., size=<bytes>, ..., first
#    An ad is a separate stream that starts at pts=0. The movie resumes at its own position.
#    Seen 2026-11-28: every ad after a seek started at pts=0 (6 of 6), no normal seek did (0 of 40);
#    the ad before the next episode started at 0 on a new decoder, and two titles resumed part-way
#    started at their position. The frame size is no help: the movie also starts with small frames.
#    So a first frame at pts=0 starts an ad break, and any other pts means the movie.
#
# 2. VIDEO SWITCH (an edge signal: "the stream changed"). When the player switches between the movie
#    and an ad stream in the middle of an episode, the video output (VO) driver shows a 480x270
#    picture for one second and logs "[VO] h_width=480". Start and end look the same. The audio
#    does not restart, so this is the only sign of a mid-episode break. A switch during an ad ends
#    it; a switch during the movie starts one. Every audio start (signal 1) sets the state again, so
#    a wrong guess here lasts at most until the next seek or title start.
#
# Safety nets:
#   - CAP: unmute after this many seconds of ad PLAYING (paused time does not count). The next switch
#     after a cap is a new ad starting, whichever way the watcher was out of step, so it counts.
#   - If you unmute or change the volume during an ad, the watcher takes your word that it is the
#     movie, and ignores the next switch for WINDOW seconds (it would be that ad's end).
#   - Leaving Netflix ends the ad state and restores the sound.
#   - It only acts while Netflix or Prime Video is the app on screen, each on its own signals. It never
#     mutes if you had muted already.
#   - Prime Video: after a hand unmute the watcher stays out until Prime reports the movie again.
#
# Muting uses the remote's mute key (KEYCODE_VOLUME_MUTE 164, a toggle) through `cmd input`, and reads
# the real mute state from `dumpsys audio` before and after, so a toggle never goes the wrong way.
# No kill/pkill inside (a PID-based version killed itself): a background guard loop stops when its token in the
# state file changes. Started and stopped by ad_mute.sh. Dies on a TV reboot.
#
# Replay (on a computer, no TV): AD_MUTE_DRY=1 AD_MUTE_DIR=<dir> sh ad_mute_tv.sh < epoch-format lines.
# tools/replay.py does this from a saved logcat. Mute, the app on screen and the clock are faked.

DRY=${AD_MUTE_DRY:-0}
DIR=${AD_MUTE_DIR:-/data/local/tmp}
LOG=$DIR/ad_mute.log
PIDFILE=$DIR/ad_mute.pid
STATE=$DIR/ad_mute.state     # "movie", "hand" (Prime: unmuted by hand, wait for the movie), or
                             # "ad <token> <1 if we muted, else 0> <start epoch> <package>"
IGNORE=$DIR/ad_mute.ignore   # epoch seconds until which a switch is ignored (after a hand unmute)
NETFLIX=com.netflix.ninja
PRIME=com.amazon.amazonvideo.livingroom
PRIME_CAP=600                # Prime tells us when the ad ends; this cap is only a last resort
SMALL=720                    # a VO width at or below this is the switch blip
CAP=150                      # longest ad break, in seconds of playing (the longest seen was 77 s)
WINDOW=150                   # after a hand unmute, ignore a switch for this long
SETTLE=5                     # a switch this soon after an audio-start ad belongs to that start
POLL=2                       # guard loop period during an ad break, in seconds

NOW=0                        # time of the line being handled (logcat's clock)
log() {
  if [ "$DRY" = 1 ]; then
    echo "$(date -r "$NOW" '+%m-%d %H:%M:%S' 2>/dev/null || date -d "@$NOW" '+%m-%d %H:%M:%S' 2>/dev/null || echo "$NOW") $*" >> "$LOG"; return
  fi
  if [ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 200000 ]; then mv "$LOG" "$LOG.old"; fi
  echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOG"
}
if [ "$DRY" = 1 ]; then
  muted()  { cat "$DIR/fake_muted" 2>/dev/null || echo false; }
  press_mute() { m=true; [ "$(muted)" = true ] && m=false; echo $m > "$DIR/fake_muted"; }
  on_top() { return 0; }
  prime_now() { echo unknown; }
  clock()  { echo "$NOW"; }
else
  muted() {    # prints true or false. awk reads all of dumpsys, so dumpsys never hits a closed pipe.
    dumpsys audio | awk '/^- STREAM_MUSIC:/ {f = 1; next} f && /Muted:/ {print $2; f = 0}'
  }
  press_mute() { cmd input keyevent 164; }
  on_top() {   # is this app ($1, default Netflix) the app on screen?
    dumpsys activity activities | grep topResumedActivity | grep -q "${1:-$NETFLIX}"
  }
  prime_now() {  # ad, movie or unknown, from Prime's media session as it is now
    a=$(dumpsys media_session | awk -v p="package=$PRIME" '
      index($0, p) {f = 1; next}
      f && /state=PlaybackState/ {s = $0; sub(/.*\{state=/, "", s); sub(/\(.*/, "", s)
        sub(/.*[^m] actions=/, ""); sub(/,.*/, ""); print s, $0; f = 0}')
    prime_kind ${a:-x x}
  }
  clock() { date +%s; }
fi
prime_kind() { # $1 = state name, $2 = actions. Prints ad, movie or unknown.
  case "$2" in ''|*[!0-9]*) echo unknown; return ;; esac
  case "$1" in
    PLAYING|BUFFERING|PAUSED|FAST_FORWARDING|REWINDING)
      if [ $(($2 & 256)) -eq 0 ]; then echo ad; else echo movie; fi ;;
    *) echo movie ;;                                      # NONE, STOPPED, ERROR: nothing plays
  esac
}
nf_state() {   # PLAYING, PAUSED, ... from an app's ($1, default Netflix) media session
  dumpsys media_session | awk -v p="package=${1:-$NETFLIX}" '
    index($0, p) {f = 1; next}
    f && /state=PlaybackState/ {sub(/.*state=/, ""); sub(/\(.*/, ""); print; f = 0}'
}
read_state() {
  S_MODE=movie; S_TOKEN=; S_WM=0; S_START=0; S_APP=
  read -r S_MODE S_TOKEN S_WM S_START S_APP < "$STATE" 2>/dev/null
  S_APP=${S_APP:-$NETFLIX}
}

start_ad() {   # $1 = how it was seen, $2 = the app (default Netflix)
  token=$NOW$$; app=${2:-$NETFLIX}
  if [ "$(muted)" = true ]; then
    echo "ad $token 0 $NOW $app" > "$STATE"; log "ad break started ($1); already muted, sound left alone"
  else
    press_mute
    echo "ad $token 1 $NOW $app" > "$STATE"; log "ad break started ($1): muted ($(muted))"
  fi
  [ "$DRY" = 1 ] || guard "$token" "$app" &
}

end_ad() {     # $1 = why
  read_state
  [ "$S_MODE" = ad ] || return 0
  echo movie > "$STATE"
  if [ "$S_WM" = 1 ] && [ "$(muted)" = true ]; then
    press_mute; log "ad break ended ($1): unmuted (muted=$(muted))"
  else
    log "ad break ended ($1)"
  fi
}

guard() {      # $1 = token of this ad break, $2 = the app. Enforces the cap, hand unmutes and leaving the app.
  played=0; last=$(clock); cap=$CAP; [ "$2" = "$PRIME" ] && cap=$PRIME_CAP
  while :; do
    sleep $POLL
    read_state
    { [ "$S_MODE" = ad ] && [ "$S_TOKEN" = "$1" ]; } || return 0
    if ! on_top "$2"; then end_ad "left the app"; return 0; fi
    if [ "$S_WM" = 1 ] && [ "$(muted)" = false ]; then
      if [ "$2" = "$PRIME" ]; then
        echo hand > "$STATE"; log "sound turned back on by hand: left on until Prime Video reports the movie"
      else
        echo movie > "$STATE"; echo $(($(clock) + WINDOW)) > "$IGNORE"
        log "sound turned back on by hand: taken as the movie; a switch in the next ${WINDOW}s is ignored"
      fi
      return 0
    fi
    if [ "$2" = "$PRIME" ] && [ "$(prime_now)" = movie ]; then
      end_ad "Prime Video's session shows the movie"; return 0
    fi
    now=$(clock)
    [ "$(nf_state "$2")" = PLAYING ] && played=$((played + now - last))
    last=$now
    if [ $played -ge $cap ]; then
      end_ad "cap of ${cap}s"; return 0
    fi
  done
}

# One instance.
if [ "$DRY" != 1 ] && [ -f "$PIDFILE" ]; then
  old=$(cat "$PIDFILE" 2>/dev/null)
  if [ -n "$old" ] && [ "$old" != "$$" ] && [ -d "/proc/$old" ]; then echo "already running, pid $old"; exit 1; fi
fi
[ "$DRY" = 1 ] || echo $$ > "$PIDFILE"
echo movie > "$STATE"
echo 0 > "$IGNORE"
[ "$DRY" = 1 ] || log "started, pid $$"

source_lines() {
  if [ "$DRY" = 1 ]; then cat; else logcat -v epoch -T 1 2>/dev/null; fi
}

started=$(date +%s)
last_small=0
source_lines \
  | grep --line-buffered -E '\[VO\] h_width=|offtunnel\] new-frame: .*first|onPlaybackStateChanged\(\): com\.amazon\.amazonvideo\.livingroom : PlaybackState' \
  | while read -r line; do
  [ "$DRY" = 1 ] || [ $(($(date +%s) - started)) -ge 3 ] || continue   # the line logcat replays at start
  ts=${line%% *}                                          # logcat's own time, 1795848540.808
  now=${ts%.*}
  case "$now" in ''|*[!0-9]*) continue ;; esac
  NOW=$now

  if [ "$DRY" = 1 ]; then                                 # the guard loop's cap, on the line clock
    read_state
    cap=$CAP; [ "$S_APP" = "$PRIME" ] && cap=$PRIME_CAP
    if [ "$S_MODE" = ad ] && [ $((now - S_START)) -ge $cap ]; then
      end_ad "cap of ${cap}s"
    fi
  fi

  case "$line" in
    *"$PRIME : PlaybackState"*)                           # Prime Video's media session changed
      st=${line#*\{state=}; st=${st%%\(*}
      act=${line#*actions=}; act=${act%%,*}
      kind=$(prime_kind "$st" "$act")
      read_state
      if [ "$kind" = ad ]; then
        [ "$S_MODE" = movie ] || continue                 # already in the ad, or unmuted by hand
        [ "$DRY" = 1 ] || on_top "$PRIME" || continue
        start_ad "Prime Video took away seeking" "$PRIME"
      elif [ "$kind" = movie ]; then
        if [ "$S_MODE" = hand ]; then echo movie > "$STATE"
        elif [ "$S_MODE" = ad ] && [ "$S_APP" = "$PRIME" ]; then end_ad "Prime Video gave seeking back"; fi
      fi
      continue ;;
  esac
  read_state
  [ "$S_MODE" = ad ] && [ "$S_APP" = "$PRIME" ] && continue    # the Netflix signals mean nothing in a Prime ad

  case "$line" in
    *'new-frame: pts='*)                                  # the first audio frame of a stream
      pts=${line#*new-frame: pts=}; pts=${pts%% *}
      case "$pts" in ''|*[!0-9]*) continue ;; esac
      on_top || continue
      read_state
      if [ "$pts" -eq 0 ]; then
        [ "$S_MODE" = ad ] || start_ad "a stream started at 0"
      elif [ "$S_MODE" = ad ]; then
        end_ad "playback resumed in the movie at $((pts / 1000))s"
      fi
      continue ;;
  esac

  w=${line##*h_width=}; w=${w%% *}
  case "$w" in ''|*[!0-9]*) continue ;; esac
  [ "$w" -gt $SMALL ] && continue                         # the second half of a blip
  [ $((now - last_small)) -lt 5 ] && continue             # one blip per switch
  last_small=$now
  on_top || continue
  read_state
  if [ "$S_MODE" = ad ]; then
    if [ $((now - S_START)) -lt $SETTLE ]; then log "switch ${SETTLE}s or less into an ad: ignored"; continue; fi
    end_ad "switched back to the movie"; continue
  fi
  i=$(cat "$IGNORE" 2>/dev/null); i=${i:-0}
  if [ "$now" -lt "$i" ]; then
    echo 0 > "$IGNORE"; log "switch soon after a hand unmute: taken as the end of that ad, sound left on"
    continue
  fi
  start_ad "video switch"
done
[ "$DRY" = 1 ] || log "stopped (log stream ended)"
