# Mute Netflix, Prime Video and YouTube ads on Google TV, instantly

A 385-line shell script that runs on your TV. When a Netflix, Prime Video or YouTube ad starts, it
mutes the sound. When your show comes back, it restores the sound. On YouTube, it also presses Skip
when the button appears. You do not touch the remote.

No root. No app to install. The script does not modify Netflix, Prime Video or YouTube. One command
removes it.

<!-- DEMO: put a 15-second clip here (movie, ad starts, mute icon appears, movie returns, sound returns). -->

This is the log from a real evening on my TV:

```
17:10:38 ad break started (video switch): muted
17:11:54 ad break ended (switched back to the movie): unmuted
17:21:00 ad break started (a stream started at 0): muted
17:21:14 ad break ended (switched back to the movie): unmuted
17:32:04 ad break started (a stream started at 0): muted
17:32:33 ad break ended (switched back to the movie): unmuted
23:13:02 ad break started (Prime Video took away seeking): muted
23:15:41 ad break ended (Prime Video gave seeking back): unmuted
00:03:56 ad break started (YouTube prepared two videos): muted
00:04:05 pressed OK for Skip: ad skipped
00:04:06 ad break ended (the video's player started): unmuted
```

The first six lines are Netflix. The next two are Prime Video. The last three are YouTube.

On Netflix, the watcher presses mute one to two seconds after an ad starts. On Prime Video and
YouTube, it presses mute as the ad starts. On Netflix and Prime Video it does not skip or block
ads: the ad still plays, in silence. On YouTube it presses the OK button on the remote for you,
about 6.5 seconds into each ad. If the ad has a Skip button, that skips the ad. It does not block
ads.

## Will it work on my TV?

For Netflix, the watcher reads two log lines that Realtek's audio and video drivers write. Your TV
must have those drivers. For Prime Video, the watcher reads the playback status that the Prime
Video app reports to Android, so that part does not depend on the chip. For YouTube, the watcher
reads the log lines that the YouTube app writes about its player, so that part does not depend on
the chip either.

| Requirement | Detail |
|---|---|
| TV chip | Realtek. Tested on the RTD2851F. |
| TV software | Google TV. Tested on Google TV 14 (Android 14). |
| Tested model | Philips R8G, firmware UKRE.260524.058. This is the only model tested so far. |
| App | The Netflix TV app (`com.netflix.ninja`) or the Prime Video TV app (`com.amazon.amazonvideo.livingroom`), on a plan with ads, or the YouTube TV app (`com.google.android.youtube.tv`). One watcher covers all three apps. |
| Computer | A Mac or Linux computer on the same Wi-Fi as the TV, with Python 3. On Windows, use WSL. |
| TV setting | USB debugging stays on. |

Other Realtek Google TVs probably work, because TV makers share the chip vendor's drivers. I did
not test them. TVs with MediaTek or Amlogic chips do not write these log lines, so the watcher sees
no Netflix ads there. The Prime Video and YouTube parts can work on those TVs, but I tested them
only on the Philips R8G.

You do not need to know your chip. The `--check` command reads it from the TV and gives you a yes
or a no. It changes nothing on the TV.

## Setup with your coding agent

If you use Claude Code, Codex, Gemini CLI or a similar agent with shell access, paste this prompt
into it. First, do step 1 of the manual setup (turn on USB debugging). The agent cannot do that
step for you.

```text
Set up the ad-mute watcher on my Google TV. It mutes ads in Netflix, Prime Video and YouTube, and
it presses Skip on YouTube ads. Use this repository:
https://github.com/nitinm21/ad-mute-tv

Follow these steps in order. Tell me what you are doing at each step.

1. Clone the repository and read README.md, ad_mute.sh and ad_mute_tv.sh before you run anything.
2. Ask me for the TV's IP address. Tell me where to find it: Settings > Network & Internet > my
   Wi-Fi network. Do not scan my network.
3. Run: TV_HOST=<ip> ./ad_mute.sh --check
   The first connection shows "Allow USB debugging?" on the TV. Ask me to select "Always allow
   from this computer" and press OK, then wait for me.
4. Show me the full output of --check.
   - "RESULT: yes": continue.
   - "RESULT: partly" or "not yet known": ask me to play something on Netflix for one minute and
     to seek forward once. Then run --check again.
   - "RESULT: no", or no signal lines after I played Netflix: Netflix is not supported on this TV.
     If the output has the line "Prime Video ads: yes" or "YouTube ads: yes" and I want only those
     apps, continue. If not, stop and tell me the TV is not supported. Do not try another method.
5. Run: TV_HOST=<ip> ./ad_mute.sh
   Then run --status and make sure that it prints "running".
6. Ask me to watch Netflix, Prime Video or YouTube until an ad break. The same watcher covers all
   three apps. Then run --log and show me the lines for that break.
   - On YouTube, tell me not to press any button during the ad. The watcher presses OK about 6.5
     seconds into the ad, to skip it. A correct break has three log lines: "ad break started
     (YouTube prepared two videos)", "pressed OK for Skip", and "ad break ended".
   - An ad in the middle of a YouTube video is not muted yet. That is a known limit, not a fault
     in the setup.
7. Finish with a short summary: how to start the watcher again after a TV reboot, how to stop it,
   and how to remove it (--stop and --remove).

Rules:
- Use only ad_mute.sh to change anything on the TV. Use tools/tv.py only for read-only commands.
- Do not root the TV. Do not disable, uninstall or install any package. Do not change any TV
  setting. Do not edit the scripts to force them to work on an unsupported TV.
- Do not take screenshots of the TV and do not send any key to the TV yourself. The watcher sends
  two keys only: mute, and OK on a YouTube ad.
- If a command fails twice, stop and show me the error. Do not retry in a loop.
- Do not put my TV's IP address, serial number or Wi-Fi name in any file, commit or issue.
```

## Manual setup

You need about five minutes. Every command runs on your computer, not on the TV.

### 1. Turn on USB debugging on the TV

1. Open Settings > System > About.
2. Go to "Android TV OS build" and press OK seven times. The TV says that you are a developer.
3. Go back to Settings > System > Developer options.
4. Turn on "USB debugging". If you see "Wireless debugging" or "Network debugging", turn that on
   too.

The name is misleading. You do not need a USB cable. The connection goes over Wi-Fi.

### 2. Find the TV's IP address

Open Settings > Network & Internet and select your Wi-Fi network. The IP address looks like
`192.168.1.50`. The commands below use that example. Replace it with yours.

### 3. Get the code

```bash
git clone https://github.com/nitinm21/ad-mute-tv
cd ad-mute-tv
```

### 4. Make sure that your TV is supported

```bash
TV_HOST=192.168.1.50 ./ad_mute.sh --check
```

The first run installs a small ADB client into a `.venv` folder inside the repository. ADB is the
standard Android tool that lets a computer run commands on a device.

Look at the TV. It shows "Allow USB debugging?". Select "Always allow from this computer" and
press OK.

The output looks like this:

```
TV:        PHILIPS R8G, Android 14
Chip:      Realtek RTD2851F
Netflix:   yes
Prime Video: yes
YouTube:   yes
Signals in the log now: 2 audio-start lines, 6 video-switch lines
Prime Video ads: yes. That signal comes from the app, not from the chip. The RESULT below is for Netflix.
YouTube ads: yes. That signal comes from the app, not from the chip. The RESULT below is for Netflix.
RESULT: yes. Both signals are present. Start the watcher with ./ad_mute.sh
```

If the result is "partly" or "not yet known", the TV's log is empty of signals for now. Play
something on Netflix for one minute, seek forward once, and run `--check` again. If there are
still no signal lines, the watcher cannot mute Netflix ads on your TV. Prime Video and YouTube do
not need these signal lines.

### 5. Start the watcher

```bash
TV_HOST=192.168.1.50 ./ad_mute.sh
```

It prints `ad-mute watcher running`. You can close the terminal and turn off the computer. The
watcher runs on the TV.

### 6. Watch something

Open Netflix, Prime Video or YouTube. At the next ad break, the mute icon appears. When the show
returns, the icon goes away. On YouTube, do not press a button during the ad: the watcher presses
OK for you when the Skip button is on screen.
To see what the watcher did:

```bash
TV_HOST=192.168.1.50 ./ad_mute.sh --status
```

## Commands

| Command | What it does |
|---|---|
| `./ad_mute.sh --check` | Reports the TV's chip and the support result. Read-only. |
| `./ad_mute.sh` | Copies the watcher to the TV and starts it. Run it again to restart. |
| `./ad_mute.sh --status` | Shows the watcher's state (running or not) and the last five log lines. |
| `./ad_mute.sh --log` | Shows the full log of ad breaks. |
| `./ad_mute.sh --stop` | Stops the watcher. If the watcher muted the sound, this restores it. |
| `./ad_mute.sh --remove` | Stops the watcher and deletes its files from the TV. |

Put `TV_HOST=<your TV's IP>` in front of each command.

## Limits

- A TV restart stops the watcher. Android does not let an unrooted shell script start at
  boot. After a restart, run `./ad_mute.sh` again. Standby does not stop it.
- It is tested on one TV model. See the table above.
- On Netflix, it mutes one to two seconds after the ad starts, so you hear the first moment of an
  ad.
- A Netflix title that you start from its first second, with no ad before it, is an untested case.
  If it starts muted, press mute on the remote. The watcher accepts your choice and stays out of
  the way.
- Netflix, Prime Video and YouTube can change their players, and a firmware update can change the driver
  logs. Each change can stop the detection. If the watcher is ever wrong on Netflix, the
  150-second cap restores the sound. On Prime Video, the watcher reads the playback status again
  every two seconds, with a 600-second cap as the last resort.
- The Prime Video part is new. It is tested on one evening with two ad breaks.
- The YouTube part is new. It is tested on one evening with six ad breaks, all before a video.
  An ad in the middle of a YouTube video is not muted yet. The watcher only writes a log line
  when it sees a possible one.
- On YouTube, the watcher presses OK about 6.5 seconds into each ad, which is one to two seconds
  after the Skip button appears. An ad with no Skip button is an untested case. If the press
  pauses playback, the watcher presses OK again to resume. Do not press a button yourself at that
  moment, because two presses can pause the video.
- On YouTube, when two ads play in a row, the watcher tells the second ad from your video by the
  picture size and frame rate. If they are the same, it waits up to 3 seconds, so a video can
  start with up to 3 seconds of silence. If the YouTube watcher is ever wrong, a 180-second cap
  restores the sound.
- USB debugging stays on, which lets a computer that you approved on the TV screen run commands on
  the TV. Use it on a home network that you trust. Do not forward port 5555 from your router.

## How it works

Netflix gives an outside program no sign that an ad is playing. I looked at each usual source
first:

- Screenshots of Netflix are empty, because the video is protected.
- The accessibility tree, the text that screen readers use, has no text in it.
- The app's own log says nothing about ads.
- The playback position that Netflix reports to Android keeps counting through an ad.

The sign is one layer down, in the logs of the TV's chip drivers. The watcher reads two lines.

Signal 1 is the audio start. After each seek and at the start of each title, the audio driver logs
the timestamp of the first audio frame of the new stream. The movie resumes at its own position,
for example `pts=453280 ms`. An ad is a separate stream, so it starts at `pts=0`. In my
measurements, 6 of 6 ads after a seek started at 0, and 0 of 40 normal seeks did.

```
AudioHw: [offtunnel] new-frame: pts=453280 ms ..., first     <- the movie, after a seek
AudioHw: [offtunnel] new-frame: pts=0 ms ..., first          <- an ad
```

Signal 2 is the video switch. In the middle of an episode the audio does not restart, so signal 1
is silent. But the video output driver shows a 480-pixel-wide picture for one second each time the
player changes between the movie and an ad.

```
[VO] h_width=480      <- the player changed streams
[VO] h_width=1920
```

Signal 1 tells the watcher which state it is in. Signal 2 only says that the state changed. The
watcher is a small state machine with two states, movie and ad. Signal 2 flips the state, and each
signal 1 sets it again from the facts. A wrong guess therefore lasts until the next seek at most.

The watcher also protects you from its own mistakes:

- It restores the sound after 150 seconds of ad playing time. The longest break that I measured
  was 77 seconds.
- If you turn the sound back on during an "ad", it accepts that the movie is playing.
- If you leave the app during an ad, it restores the sound.
- If you muted the TV before the ad, it leaves the sound off after the ad.
- It reads the real mute state before and after each key press, so a toggle never goes the wrong
  way.

### Prime Video

Prime Video is simpler, because the app reports its ads. Each Android media app publishes a
playback status: playing or paused, the position, and the actions that a remote can use. During an
ad, Prime Video removes the seek, fast-forward and rewind actions from that status. It restores
them on the first frame of the movie.

```
PlaybackState {state=PLAYING(3), position=2262778, speed=0.0, ..., actions=1049095, ...}   <- an ad
PlaybackState {state=PLAYING(3), position=2262875, speed=1.0, ..., actions=1049455, ...}   <- the movie
```

The watcher reads each change of that status from the TV's log and looks at one bit of the
`actions` number, the bit for seeking. If the bit is absent, an ad is playing. This is a direct
statement of the state, so there is nothing to guess. On my TV, one evening had an ad before the
movie, one ad break in the middle, more than ten seeks and several pauses. The watcher muted the two breaks
and nothing else. During an ad, the watcher also reads the status directly every two seconds, so a
missed log line cannot leave the sound off.

If you turn the sound back on during a Prime Video ad, the watcher leaves it on until the movie
returns.

### YouTube

YouTube does not report its ads the way Prime Video does. During an ad, its playback status keeps
the title of your video and all the usual actions. Its accessibility tree is empty. But the
YouTube app writes a detailed log of its video player, and the ad shows there before it plays.

Before YouTube plays a video, it asks the TV which video formats it can decode. It asks one group
of questions for each video that it prepares. A page with no ad prepares one video. A page with an
ad prepares two: your video, and the ad.

```
Navigated to https://www.youtube.com/tv#/watch?v=...
isTypeSupported("video/mp4; codecs=\"avc1.640028\"; ...; width=1920; height=804; framerate=24; ...")    <- your video
isTypeSupported("video/mp4; codecs=\"avc1.640028\"; ...; width=1920; height=1080; framerate=30; ...")   <- the ad
Creating SbPlayerPrivateImpl. There are 1 players.                                                      <- the ad starts
```

The watcher counts the groups between the page load and the first player. If there are two, the
first player is an ad, and the watcher mutes about 0.4 seconds before the ad's first frame. On my
TV, one evening had five ad breaks, four videos with no ad, and several previews on the home page.
The watcher muted the five breaks and nothing else.

Each ad and your video get a player of their own, so the end of the break is a new player. Two of
the five breaks had two ads. If YouTube asked about no new format during the ad, the new player is
your video. If it did, the watcher compares the new player's picture size and frame rate with your
video's. If that does not decide it, a stream that loads completely within 3 seconds is another
ad.

To skip, the watcher waits 6.5 seconds after an ad's player starts and then sends the OK key. The
Skip button has the focus when it appears, so OK presses it. Two seconds later, the watcher reads
YouTube's playback status. If the press paused playback, it presses OK again.

If you turn the sound back on during a YouTube ad, the watcher leaves it on until your video
starts.

The full reasoning is in the comments at the top of [`ad_mute_tv.sh`](ad_mute_tv.sh).

## Tests

You can run the watcher on a computer with no TV. `tools/replay.py` feeds a saved TV log through
the same script, with the mute key and the clock replaced by fakes. The test replays a real
Netflix evening: 13 normal seeks, one mid-episode ad break, and two ads after a seek. A second test
replays a Prime Video evening: an ad before a movie, one ad break in the middle, and more than ten seeks.
A third test replays a YouTube evening: five ad breaks, two of them with two ads, and four videos
with no ad. The replay does not send the OK key, so the Skip press is tested only on the TV.

```bash
python3 -m unittest discover -s tests -v
```

To replay your own TV's log, save it with `logcat -d -v epoch` and run
`python3 tools/replay.py <file>`.

## Your TV is not supported?

Open an issue with the output of `./ad_mute.sh --check`. If your TV has a different chip, the same
method can still work: record `logcat` through one ad break and look for lines that appear only at
the start and the end of the break. I am glad to help you look.

Remove your IP address, serial number and Wi-Fi name from anything that you post.

## Credits

The ADB client in `tools/tv.py` comes from [CleanYourTV](https://github.com/Gathin23/cleanyourtv)
by Gathin, under the MIT license. I found the ad signal while I worked in my fork of that project,
which removes bloatware from Android TVs. If your TV's home screen is full of ads, start there.

This project is not affiliated with Netflix, Amazon, Google, YouTube, Philips or Realtek.

## License

MIT. See [LICENSE](LICENSE).
