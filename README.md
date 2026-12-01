# Mute Netflix, Prime Video and YouTube ads on Google TV

When an ad starts, your TV goes quiet. When your show comes back, so does the sound. You never
touch the remote.

Ad Mute TV is a small script that runs on the TV itself. It needs no root and no app install, and
it leaves Netflix, Prime Video and YouTube untouched. One command removes it.

<!-- DEMO: put a 15-second clip here (movie, ad starts, mute icon appears, movie returns, sound returns). -->

It mutes ads. It doesn't skip or block them, so the ad still plays, just in silence. On YouTube,
you can press Skip yourself when the button appears.

Built and tested on a Philips R8G running Google TV 14. Not sure about your TV? Setup starts with a
check that gives you a yes or a no and changes nothing on the TV.

## Set up with your coding agent

The fastest route, if you use Claude Code, Codex, Gemini CLI or another agent with shell access.

You need a Mac or Linux computer with Python 3, on the same Wi-Fi as the TV. On Windows, use WSL.

1. Turn on USB debugging on the TV. This is step 1 of the manual setup below, and it's the one
   step the agent can't do for you.
2. Paste this prompt into your agent.

```text
Set up the ad-mute watcher on my Google TV. It mutes ads in Netflix, Prime Video and YouTube. Use
this repository:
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
   - A correct YouTube break has two log lines: "ad break started (YouTube prepared two
     videos)" and "ad break ended". The watcher does not press Skip. I can press it myself.
   - An ad in the middle of a YouTube video is not muted yet. That is a known limit, not a fault
     in the setup.
7. Finish with a short summary: how to start the watcher again after a TV reboot, how to stop it,
   and how to remove it (--stop and --remove).

Rules:
- Use only ad_mute.sh to change anything on the TV. Use tools/tv.py only for read-only commands.
- Do not root the TV. Do not disable, uninstall or install any package. Do not change any TV
  setting. Do not edit the scripts to force them to work on an unsupported TV.
- Do not take screenshots of the TV and do not send any key to the TV yourself. The watcher sends
  one key only: mute. Do not add a Skip press: with no Skip button on screen, the OK key pauses
  the ad or opens a side panel, and the "next" media key jumps to another video.
- If a command fails twice, stop and show me the error. Do not retry in a loop.
- Do not put my TV's IP address, serial number or Wi-Fi name in any file, commit or issue.
```

<details>
<summary><h2>Manual setup</h2></summary>

It takes about five minutes. Every command runs on your computer, not on the TV.

#### 1. Turn on USB debugging on the TV

1. Open Settings > System > About.
2. Go to "Android TV OS build" and press OK seven times, until the TV says you are a developer.
3. Go back to Settings > System > Developer options.
4. Turn on "USB debugging". If you see "Wireless debugging" or "Network debugging", turn that on
   too.

Despite the name, you don't need a USB cable. The connection goes over Wi-Fi.

#### 2. Find the TV's IP address

Open Settings > Network & Internet and select your Wi-Fi network. The IP address looks like
`192.168.1.50`. The commands below use that example, so swap in your own.

#### 3. Get the code

```bash
git clone https://github.com/nitinm21/ad-mute-tv
cd ad-mute-tv
```

#### 4. Check that your TV is supported

```bash
TV_HOST=192.168.1.50 ./ad_mute.sh --check
```

The first run installs a small ADB client into a `.venv` folder inside the repository. ADB is the
standard Android tool for running commands on a device from a computer.

Now look at the TV. It asks "Allow USB debugging?". Select "Always allow from this computer" and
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

If the result is "partly" or "not yet known", the TV just hasn't played enough Netflix yet. Play
something on Netflix for a minute, seek forward once, and run `--check` again. If the result
doesn't change, the watcher can't mute Netflix ads on your TV. Prime Video and YouTube can still
work.

#### 5. Start the watcher

```bash
TV_HOST=192.168.1.50 ./ad_mute.sh
```

It prints `ad-mute watcher running`. You can close the terminal and even turn off the computer,
because the watcher runs on the TV.

#### 6. Watch something

Open Netflix, Prime Video or YouTube. At the next ad break, the mute icon appears. When the show
returns, it goes away.

To see what the watcher did:

```bash
TV_HOST=192.168.1.50 ./ad_mute.sh --status
```

</details>

## Commands

Put `TV_HOST=<your TV's IP>` in front of each one.

| Command | What it does |
|---|---|
| `./ad_mute.sh --check` | Tells you whether your TV is supported. Changes nothing. |
| `./ad_mute.sh` | Copies the watcher to the TV and starts it. Run it again to restart. |
| `./ad_mute.sh --status` | Shows whether the watcher is running, and its last five log lines. |
| `./ad_mute.sh --log` | Shows the full log of ad breaks. |
| `./ad_mute.sh --stop` | Stops the watcher and restores the sound if it was muted. |
| `./ad_mute.sh --remove` | Stops the watcher and deletes its files from the TV. |

## Limitations

- **A TV restart stops the watcher.** Android doesn't let a script start at boot without root, so
  run `./ad_mute.sh` again after a restart. Standby is fine.
- **It's tested on one TV.** Other Google TVs with a Realtek chip will likely work. On MediaTek
  and Amlogic TVs, Netflix detection won't work, but Prime Video and YouTube may.
- **Netflix mutes a beat late.** You hear the first second or two of each ad.
- **YouTube ads in the middle of a video aren't muted yet.** Ads before a video are. After two
  ads in a row, your video can start with up to four seconds of silence.
- **Prime Video and YouTube support is newer** and has seen less testing than Netflix.
- **Apps and firmware change.** An update to Netflix, Prime Video, YouTube or the TV can break
  detection. If the watcher ever gets it wrong, press mute on your remote and it backs off. If
  you do nothing, a safety timer restores the sound.
- **USB debugging stays on.** A computer you've approved on the TV screen can run commands on the
  TV. Use this on a home network you trust, and don't forward port 5555 from your router.

## Your TV isn't supported?

Open an issue with the output of `./ad_mute.sh --check`. The same approach can work on other
chips, and I'm glad to help you look.

Remove your IP address, serial number and Wi-Fi name from anything you post.

## Credits

The ADB client in `tools/tv.py` comes from [CleanYourTV](https://github.com/Gathin23/cleanyourtv)
by Gathin, under the MIT license. I found the ad signal while working in my fork of that project,
which removes bloatware from Android TVs. If your TV's home screen is full of ads, start there.

This project is not affiliated with Netflix, Amazon, Google, YouTube, Philips or Realtek.

## License

MIT. See [LICENSE](LICENSE).
