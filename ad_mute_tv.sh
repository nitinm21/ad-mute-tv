#!/system/bin/sh
# Mutes Netflix, Prime Video and YouTube ad breaks on a Google TV (tested on the Philips R8G). Runs
# ON THE TV as the shell user. No root.
#
# YOUTUBE (com.google.android.youtube.tv) logs its player. Its media session and accessibility tree
# do not show ads (the session keeps the video's title and all actions during an ad).
#   - Before it plays, the app asks which formats the TV decodes, one GROUP of questions per video:
#       isTypeSupported("video/mp4; codecs=\"av01...\"; enableflushduringseek=true; ...; width=W; height=H; framerate=F; bitrate=B")
#       ... more video formats (a 60 fps video has two avc1 lines, so lines are not counted) ...
#       isTypeSupported("audio/mp4; codecs=\"mp4a.40.2\"; channels=2")       <- the audio lines end the group
#     A page with an ad before the video asks for TWO videos (the video, then the ad) between the
#     page load and the first "Creating SbPlayerPrivateImpl". A page with no ad asks for one, or
#     none when the video was preloaded. Only video lines with "enableflushduringseek" count: the
#     app's capability test at its first video has none. The watcher mutes at "Creating", about
#     0.4 s before the ad's first frame.
#   - Every ad and the video each get their own player. When a new player starts during an ad:
#     no format group was asked during the ad -> it is the video. Otherwise it can be the next ad
#     (YouTube prepares it about 5 s into an ad, and then does not always play it). The watcher
#     compares the new player's size and frame rate (CreateVideoMediaCodec: frame_size_hint=WxH,
#     fps=F, which says 25 for 24) with the video's group and the asked group. A "Video EOS
#     enqueued" (a short stream, loaded whole) also means another ad. If neither shows an ad within
#     YT_WAIT seconds, it is the video. The size line can be missing, so the deadline always runs.
#     Seen 2026-11-28 and 2026-11-30: 12 ad breaks, 5 of them with two ads.
#   - The watcher does not press Skip. The log does not show the Skip button, and a blind OK press
#     is not safe: with no Skip button on screen, OK paused one ad and opened the advertiser's
#     side panel on another. The "next" media key jumps to another video. (A format group asked
#     about 5 s into an ad is the next ad being prepared, not a sign of the Skip button.)
#   - An ad in the middle of a video is not handled yet: the watcher only logs a new player that
#     starts with no page load.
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
# position is the movie position plus the ads played so far.) The Bluetooth line stops after a
# Bluetooth restart that picks another app as its active player, so prime_poll also reads the session
# from `dumpsys media_session` every PRIME_POLL seconds and prints each change in the same format.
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
YT=com.google.android.youtube.tv
YTP=$DIR/ad_mute.ytp         # serial number of YouTube's current player
YTW=$DIR/ad_mute.ytw         # serial of the player the watcher is still deciding about, or 0
YT_CAP=180                   # longest YouTube ad break, in seconds of playing
YT_WAIT=4                    # how long a new player during an ad has to show that it is another ad
PRIME_CAP=600                # Prime tells us when the ad ends; this cap is only a last resort
PRIME_POLL=0.5               # how often Prime's media session is read while it plays, in seconds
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
yt_in_ad() {   # true while a YouTube ad break is on (muted by us, or unmuted by hand)
  read_state
  [ "$S_MODE" != movie ] && [ "$S_APP" = "$YT" ]
}
yt_movie() {   # $1 = why. The video plays: end the YouTube ad break.
  read_state
  [ "$S_APP" = "$YT" ] || return 0
  if [ "$S_MODE" = ad ]; then end_ad "$1"; elif [ "$S_MODE" = hand ]; then echo movie > "$STATE"; fi
}
yt_match() {   # player W H F, then a format group's W H F and its largest width. Prints 1 when the
  # player can be that video: the same shape and frame rate, and not larger than its largest format.
  [ $# -eq 7 ] || { echo 0; return; }
  [ "$1" -le "$7" ] || { echo 0; return; }
  d=$(($3 - $6)); { [ $d -le 1 ] && [ $d -ge -1 ]; } || { echo 0; return; }   # the player says 25 for 24
  d=$(($1 * $5 - $2 * $4)); [ $d -lt 0 ] && d=$((0 - d))
  if [ $((d * 50)) -le $(($1 * $5)) ]; then echo 1; else echo 0; fi
}
yt_wait() {    # $1 = player serial. No sign of an ad in YT_WAIT seconds (the size line can be missing): the video.
  sleep $YT_WAIT
  [ "$(cat "$YTP" 2>/dev/null)" = "$1" ] && [ "$(cat "$YTW" 2>/dev/null)" = "$1" ] || return 0
  echo 0 > "$YTW"
  yt_movie "a new player started and showed no sign of an ad"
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
  played=0; last=$(clock); cap=$CAP; [ "$2" = "$PRIME" ] && cap=$PRIME_CAP; [ "$2" = "$YT" ] && cap=$YT_CAP
  while :; do
    sleep $POLL
    read_state
    { [ "$S_MODE" = ad ] && [ "$S_TOKEN" = "$1" ]; } || return 0
    if ! on_top "$2"; then end_ad "left the app"; return 0; fi
    if [ "$S_WM" = 1 ] && [ "$(muted)" = false ]; then
      if [ "$2" = "$PRIME" ]; then
        echo hand > "$STATE"; log "sound turned back on by hand: left on until Prime Video reports the movie"
      elif [ "$2" = "$YT" ]; then
        echo "hand - 0 0 $YT" > "$STATE"; log "sound turned back on by hand: left on until the video starts"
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
echo 0 > "$YTP"; echo 0 > "$YTW"
[ "$DRY" = 1 ] || log "started, pid $$"

prime_poll() { # Reads Prime Video's media session itself and prints each change as the Bluetooth line.
  # The Bluetooth bridge logs only its "active player". After a Bluetooth restart it can pick another
  # app and stay there (2026-12-01: VLC from 20:29 on), and then Prime's ads went unseen. Every
  # PRIME_POLL seconds while Prime has a playing, buffering or paused session, 3 s otherwise.
  sleep 3                                                 # after the start-up skip in the main loop
  last=
  while :; do
    x=$(dumpsys media_session | awk -v p="package=$PRIME" '
      index($0, p) {f = 1; next}
      f && /state=PlaybackState/ {print; f = 0}')
    st=${x#*\{state=}; st=${st%%\(*}
    a=${x#*, actions=}; a=${a%%,*}
    [ -n "$x" ] || { st=NONE; a=0; }
    if [ "$st $a" != "$last" ]; then
      last="$st $a"
      echo "$(date +%s).000 prime_poll: onPlaybackStateChanged(): $PRIME : PlaybackState {state=$st(0), actions=$a, }"
    fi
    case "$st" in PLAYING|BUFFERING|PAUSED) sleep $PRIME_POLL ;; *) sleep 3 ;; esac
  done
}

source_lines() {
  if [ "$DRY" = 1 ]; then cat; else { logcat -v epoch -T 1 2>/dev/null & prime_poll; }; fi
}

started=$(date +%s)
last_small=0
# yt_watch starts at 1: the watcher can start while a watch page is open, with no page load to read.
yt_watch=1; yt_nav=0; yt_n=0; yt_keys=; yt_c=; yt_a=; yt_last=; yt_pend=0; yt_dead=0; yt_serial=0; yt_t0=0; yt_top=0; yt_g=; yt_gk=
source_lines \
  | grep --line-buffered -E '\[VO\] h_width=|offtunnel\] new-frame: .*first|onPlaybackStateChanged\(\): com\.amazon\.amazonvideo\.livingroom : PlaybackState|Navigated to https://www\.youtube\.com/tv|isTypeSupported\("video/(mp4|webm); codecs=\\"(avc1|av01|vp09)[^;]*; enable|isTypeSupported\("audio/|Creating SbPlayerPrivateImpl|CreateVideoMediaCodec: video_codec|Video EOS enqueued' \
  | while read -r line; do
  [ "$DRY" = 1 ] || [ $(($(date +%s) - started)) -ge 3 ] || continue   # the line logcat replays at start
  ts=${line%% *}                                          # logcat's own time, 1795848540.808
  now=${ts%.*}
  case "$now" in ''|*[!0-9]*) continue ;; esac
  NOW=$now

  if [ "$yt_pend" != 0 ] && [ "$now" -ge "$yt_dead" ]; then # no sign of an ad in time: the video
    yt_pend=0; echo 0 > "$YTW"
    [ "$DRY" = 1 ] && NOW=$yt_dead
    yt_movie "a new player started and showed no sign of an ad"; NOW=$now
  fi
  if [ "$DRY" = 1 ]; then                                 # the guard loop's cap, on the line clock
    read_state
    cap=$CAP; [ "$S_APP" = "$PRIME" ] && cap=$PRIME_CAP; [ "$S_APP" = "$YT" ] && cap=$YT_CAP
    if [ "$S_MODE" = ad ] && [ $((now - S_START)) -ge $cap ]; then
      end_ad "cap of ${cap}s"
    fi
  fi

  case "$line" in
    *'Navigated to https://www.youtube.com/tv'*)          # YouTube opened a page
      case "$line" in *'#/watch'*) yt_watch=1 ;; *) yt_watch=0 ;; esac   # the address can have "?..." before the "#"
      yt_nav=1; yt_n=0; yt_keys=; yt_c=; yt_last=; yt_g=; yt_top=0; yt_pend=0; echo 0 > "$YTW"
      yt_movie "YouTube opened another page"
      continue ;;
    *'isTypeSupported("video/'*)                          # a video format of the video that YouTube prepares
      w=${line#*width=}; w=${w%%;*}; h=${line#*height=}; h=${h%%;*}
      f=${line#*framerate=}; f=${f%%;*}; f=${f%%.*}; b=${line#*bitrate=}; b=${b%%[!0-9]*}
      case "$w$h$f$b" in ''|*[!0-9]*) continue ;; esac
      [ -n "$yt_g" ] || { yt_g="$w $h $f"; yt_gk="$w.$h.$f.$b"; }   # the first line gives the shape and frame rate
      [ "$w" -gt "$yt_top" ] && yt_top=$w
      continue ;;
    *'isTypeSupported("audio/'*)                          # the audio formats end the group: one group per video
      [ -n "$yt_g" ] || continue
      case "$yt_keys" in
        *"|$yt_gk|"*) ;;
        *) yt_keys="$yt_keys|$yt_gk|"; yt_n=$((yt_n + 1)); yt_last="$yt_g $yt_top"; [ -n "$yt_c" ] || yt_c="$yt_g $yt_top" ;;
      esac
      yt_g=; yt_top=0
      continue ;;
    *'Creating SbPlayerPrivateImpl'*)                     # a new player: an ad, the video or a preview
      n=$yt_n; a=$yt_last; nav=$yt_nav
      yt_n=0; yt_keys=; yt_last=; yt_pend=0; yt_nav=0; yt_t0=$now
      yt_serial=$((yt_serial + 1)); echo $yt_serial > "$YTP"; echo 0 > "$YTW"
      if yt_in_ad; then
        if [ "$n" -eq 0 ]; then yt_movie "the video's player started"
        else                                              # decide from its size, or after YT_WAIT
          yt_pend=1; yt_a=$a; yt_dead=$((now + YT_WAIT)); echo $yt_serial > "$YTW"
          [ "$DRY" = 1 ] || yt_wait $yt_serial &
        fi
        continue
      fi
      [ "$S_MODE" = movie ] || continue                   # another app's ad break
      [ "$yt_watch" = 1 ] || continue                     # a preview on a browse page
      if [ "$n" -ge 2 ]; then
        [ "$DRY" = 1 ] || on_top "$YT" || continue
        start_ad "YouTube prepared two videos" "$YT"
      elif [ "$nav" = 0 ]; then
        [ "$DRY" = 1 ] || on_top "$YT" || continue
        log "note: a YouTube player started with no page load, $n new format groups (not acted on)"
      fi
      continue ;;
    *'CreateVideoMediaCodec: video_codec='*)              # the size and frame rate of the new player
      [ "$yt_pend" = 1 ] || continue
      [ "$(cat "$YTW" 2>/dev/null)" = "$yt_serial" ] || { yt_pend=0; continue; }   # the deadline passed
      s=${line#*frame_size_hint=}; s=${s%%,*}; w=${s%x*}; h=${s#*x}; f=${line#*fps=}; f=${f%%[!0-9]*}
      case "$w$h$f" in ''|*[!0-9]*) w=0; h=0; f=0 ;; esac
      cm=$(yt_match $w $h $f $yt_c); am=$(yt_match $w $h $f $yt_a)
      if [ "$am" = 1 ] && [ "$cm" = 0 ]; then
        yt_pend=0; echo 0 > "$YTW"; log "next ad in the break (${w}x$h at $f fps is the ad's format)"
      elif [ "$cm" = 1 ] && [ "$am" = 0 ]; then
        yt_pend=0; echo 0 > "$YTW"; yt_movie "the video's player started (${w}x$h at $f fps)"
      else
        yt_pend=2                                         # the size does not settle it: wait for the short-stream sign
      fi
      continue ;;
    *'Video EOS enqueued'*)                               # the whole stream is loaded: a short one
      [ "$yt_pend" != 0 ] || continue
      [ "$(cat "$YTW" 2>/dev/null)" = "$yt_serial" ] || { yt_pend=0; continue; }
      yt_pend=0; echo 0 > "$YTW"; log "next ad in the break (a short stream)"
      continue ;;
  esac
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
  [ "$S_MODE" != movie ] && [ "$S_APP" = "$YT" ] && continue   # nor in a YouTube ad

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
