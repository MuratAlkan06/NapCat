# NapCat

[![CI](https://github.com/MuratAlkan06/NapCat/actions/workflows/ci.yml/badge.svg)](https://github.com/MuratAlkan06/NapCat/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/github/license/MuratAlkan06/NapCat)](LICENSE)
![Platform: macOS 14+](https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey)

A tiny macOS menu bar cat that tells you — at a glance — what your Mac's
power state is, and gives you two switches that macOS hides:

- **The cat runs** when Stay Awake is on: your Mac will keep working with the
  lid closed (`pmset disablesleep`).
- **The cat grooms itself** when Stay Awake is off: normal sleep behavior,
  nothing held open.
- **The cat sits** when charging is paused at your charge limit: plugged in,
  battery parked at (for example) 90%.

It is one cat in original frames, rendered as template images so they follow
light/dark menu bars: a hand-drawn 17-frame grooming cycle (it licks its paw,
settles into a sit, then raises the paw again), and the same cat getting up,
running, and turning round once to sit down again.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/menu-panel-dark.png">
    <img src="docs/menu-panel-light.png" width="300" alt="The NapCat menu panel: Battery 80%, on AC power, not charging. Stay Awake is off. Charge Limit is on at 80%. Lid alert and Session alerts are on. Claude is idle.">
  </picture>
</p>

## Features

- **Stay awake with the lid closed**, on demand, from the menu bar. Verified
  by reading the system state back (`pmset -g`) — the menu never shows a
  cached guess.
- **Lock Screen**, one click (the lock icon in the top-right corner of the
  menu): NapCat locks your session, confirms the screen really is locked, and
  only then turns the display off — your Mac keeps running the whole time,
  which is the point when Stay Awake is on (walk away or close the lid without
  stopping the work in progress). The order matters: lock → verify → dark, so
  a failure can never leave you with a dark screen on an *unlocked* Mac; if
  the lock cannot be confirmed within two seconds the display stays on and
  NapCat tells you. It needs no privileges of any kind (no `sudo`, no setup)
  but it does use one private macOS entry point (`SACLockScreenImmediate` in
  `login.framework`), resolved at runtime — the lock is verified through the
  public `CGSessionCopyCurrentDictionary()`. If a future macOS drops that
  entry point, the button simply shows as disabled with an explanation instead
  of misbehaving. With Stay Awake on, closing the lid does the same whenever
  no other display is connected (Settings › General › **Lock when the lid
  closes**, on by default): NapCat locks, confirms the lock and only then turns
  the display off. Only a display whose monitor macOS identifies counts as
  connected. With another display connected, the Mac stays signed in
  while that display is connected; once the last one is disconnected with the
  lid still closed, NapCat locks the same way shortly after. If that lock
  cannot be confirmed, the display is left on and the menu shows a warning
  until the next confirmed lock.
- **Battery charge limit** (Apple Silicon only): switch it on from the
  menu, set it in Settings (50–100% in steps of 5, default 90%). Charging
  pauses at the limit and resumes when the battery drifts 5 points below it.
- **Crash failsafe, three layers deep** — if NapCat dies, crashes, or the
  machine reboots mid-session, sleep is re-enabled automatically (details
  below).
- **A glance panel, plus a Settings window**: the menu shows the battery
  gauge and every switch in two cards, and everything you set once lives in
  Settings (⌘,) — see [The menu and the Settings window](#the-menu-and-the-settings-window).
- **Launch at Login** via `SMAppService` — one checkbox in Settings, one entry
  in System Settings › General › Login Items.
- **Claude Code awareness** (optional, opt-in): the menu shows whether a Claude
  turn is running, and NapCat can push a notification to your phone (via ntfy,
  or through iCloud in beta) if the Mac starts sleeping while one still is — see
  [Claude busy detection](#claude-busy-detection-track-b--optional-read-only).
- **Session alerts** — a push when a Claude Code session finishes (main
  turn plus any background subagents) or stops to wait for your input; same
  topic as the lid alert. If the connection drops, they are held and delivered
  once it returns — see
  [Session alerts](#session-alerts--finish-and-waiting-pushes).
- **Phone alerts via iCloud (beta)** — both alerts can go to the NapCat Alerts
  iPhone app through your own iCloud, with no topic to guard on that path;
  ntfy stays the fallback. Off by default — see
  [Phone alerts via iCloud](#phone-alerts-via-icloud-beta).
- **Update check** — one quiet line in the menu when a newer NapCat release
  is out, and **Check for Updates…** in Settings. It never downloads or
  installs anything, sends no telemetry, and can be switched off — see
  [Network use and privacy](#network-use-and-privacy).
- **Debug battery simulator** so the whole charge-limit state machine can be
  driven without hardware (and provably without privileged calls).
- No Dock icon. The one window is Settings. Quit from the menu (⌘Q while it
  is open works).

## The menu and the Settings window

Click the cat and the menu opens on two cards and a footer:

- **The Power card** — the battery ring with **Battery N%** and the charging
  state, the lock icon in its top-right corner (Lock Screen), **Stay Awake**,
  and **Charge Limit** with the current limit next to its switch.
- **The Alerts card** — **Lid alert** and **Session alerts**, one switch each.
- **The footer** — the Settings gear, the Claude status (**Claude: running**,
  **idle** or **paused**), and **Quit NapCat**.

When all is well the rows say nothing more. When something needs you, a short
caption appears under its row — for example "Not armed — send the test
message in Settings to check your phone gets it". A problem whose fix lives in
Settings (a message that did not go out, an out-of-date busy hook, a login item
waiting for approval) appears below the cards, right above the gear, and the
gear carries a warning badge until it is fixed. A problem never hides in
Settings alone. A newer NapCat release is not a problem: it gets one quiet
line, **Update available — vX.Y.Z**, right above the footer, and never a
badge.

**Settings** opens from the gear, or with ⌘, while the menu is open or NapCat
is active. It reopens on the pane you used last, is as tall as that pane, and
never taller than your screen has room for: a longer pane scrolls.

| Pane | What lives there |
|---|---|
| **General** | Launch at Login · the charge limit (its switch, the 50–100% slider and its status) · whether Lock Screen is available on this macOS, and **Lock when the lid closes** · Updates: **Check for Updates…** and **Check for updates automatically** |
| **Alerts** | the ntfy server and topic (the topic itself is never shown), **ntfy settings…** and **Send test message** · how long a Claude run must last before a session alert, and **Project names in alerts** · History: the last lid alert, session alert and phone alert · Phone alerts (beta) |
| **Claude** | the Claude status, when the busy hook last ran and whether its installed copy is current, whether Claude is holding the Mac awake · **Pause detection** · the command that installs the busy hook · Remote approvals: the **Preview: listed prompts to iPhone** switch and the iPhone pairing (**Pair iPhone…** while no iPhone is paired, then the paired phone's code, **Pair a New iPhone…** and **Unpair…**, and **Try Again** after an Unpair the keychain refused, which holds until the key is gone, across relaunches while NapCat's record of that Unpair names the key; a warning, with **Unpair…**, when the stored key cannot be read; a warning to pair again when the iPhone was paired by an earlier version, and one when this Mac could not make its pairing key in its Secure Enclave; pairing alone sends nothing, and the iPhone app shows the prompts it is sent and can answer them, each answer after Face ID or Touch ID; the Mac looks for the iPhone's reply in your iCloud, sent from the iPhone app's Settings › Pairing › **Pair with Mac**; the first live pairing waits on the pairing record type's deploy to NapCat's CloudKit schema in Production), then **Advanced**, collapsed: a switch for each riskier kind of prompt (admin commands; Claude settings and startup files; secrets) and whether the iPhone may turn them on, with what each one means and what is never sent in info-circle tooltips — shown only: every control there is disabled in this version and changes nothing · Replies: the **Preview: replies from your iPhone** switch, off by default |

The Alerts and Claude panes are absent in the
[debug battery simulator](#debug-battery-simulator) mode, like the Alerts card
and the Claude status in the menu; so are General's Updates group and **Lock
when the lid closes**, and that mode never checks for updates or watches the
lid.

## Requirements

- macOS 14 (Sonoma) or later. Developed and tested on a MacBook Pro 16"
  (M4 Pro, macOS Sequoia 15.6.1); also verified on macOS 27.2.1.
- Apple Silicon for the charge limit. Stay Awake also works on Intel.
- Xcode Command Line Tools (`xcode-select --install`) to build from source
  and to run the one-time setup below.

## Install

### From a release disk image

1. Download `NapCat-<version>.dmg` from the
   [latest release](https://github.com/MuratAlkan06/NapCat/releases/latest).
2. Open it and drag **NapCat** onto **Applications**.
3. Open NapCat from Applications. The cat appears in the menu bar (there is
   no Dock icon).

If the latest release has no `.dmg` attached yet, install from source
instead. Each `.dmg` comes with a `.sha256` file:
`shasum -a 256 -c NapCat-<version>.dmg.sha256`, run in the folder holding
both, catches a corrupted download. It is a checksum, not a signature.

### From source

```sh
git clone https://github.com/MuratAlkan06/NapCat.git NapCat
cd NapCat
make            # swift build + assemble dist/NapCat.app (ad-hoc signed)
open dist/NapCat.app
```

**One keychain prompt per rebuild.** If you use the ntfy alerts, NapCat keeps
your topic in the login keychain (the **NapCat ntfy topic** item). A plain
`make` signs the app ad hoc, so macOS treats every rebuild as a different app,
and the first launch of each rebuild asks once whether NapCat may use that
item. Click **Always Allow** (**Allow** works too, but asks again at the next
launch). The menu-bar cat appears after you answer. If you click **Deny**, NapCat
runs that session without a topic; nothing is deleted, and the next launch
asks again. The signed release from the disk image keeps the same identity
across updates, so updating it does not ask.

### One-time privileged setup

The app runs immediately, but both power features need a **one-time
privileged setup** that you run yourself (the app never asks for or uses
your password). It runs from a clone of this repository: the script lives
there, and on Apple Silicon it installs the SMC helper you build from the
vendored source. If you installed from the disk image, clone the repository
first, ideally at the tag matching your NapCat version
(`git clone --branch v<version> …`), then run:

```sh
make            # ensures dist/smc is built
sudo ./scripts/setup.sh
```

Before you run it:

- **You need an administrator account.** On a stock macOS install only admin
  users may use `sudo`; from a standard account setup.sh cannot run at all.
- **Run it with `sudo` from your own account**, not from a root shell.
  setup.sh scopes every entry to the user who invoked `sudo` (`$SUDO_USER`)
  and refuses to run if that is unset or `root`.
- **Your short user name must match `^[a-z_][a-z0-9_-]*$`**: lowercase
  letters, digits, `_` and `-`, starting with a letter or `_`. The name is
  written into a sudoers rule, so setup.sh refuses anything else (a short
  name with a dot or an uppercase letter, for example) and also refuses a
  user that does not exist. Check yours with `id -un`.
- **Symlinked home folders are refused.** setup.sh will not write through a
  symlinked `~/Library` or `~/Library/LaunchAgents` (a defense against
  privilege-escalation traps), and it stops with a `chown` hint if your
  `LaunchAgents` folder exists but is not owned by you — common with some
  dotfiles setups. Fix the ownership or the symlink, then re-run.

Until then, NapCat runs in a degraded mode: battery percentage and charging
state still display (plain IOKit reads), and the toggles explain that setup
is required.

### What setup.sh installs — exactly

Read [`scripts/setup.sh`](scripts/setup.sh) before running it; it is short
on purpose. It installs three things:

**1. `/etc/sudoers.d/napcat`** (0440, root:wheel, `visudo`-validated before
install) — eight NOPASSWD entries scoped to *your user only*, each one an
exact, immutable command string:

```
<you> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 1
<you> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0
<you> ALL=(root) NOPASSWD: /usr/local/napcat/smc -k CH0B -w 02
<you> ALL=(root) NOPASSWD: /usr/local/napcat/smc -k CH0C -w 02
<you> ALL=(root) NOPASSWD: /usr/local/napcat/smc -k CHTE -w 01000000
<you> ALL=(root) NOPASSWD: /usr/local/napcat/smc -k CH0B -w 00
<you> ALL=(root) NOPASSWD: /usr/local/napcat/smc -k CH0C -w 00
<you> ALL=(root) NOPASSWD: /usr/local/napcat/smc -k CHTE -w 00000000
```

On Intel Macs only the two `pmset` lines are installed (charge limiting is
Apple Silicon-only, see below).

**2. `/usr/local/napcat/smc`** (755, root:wheel) — the SMC command-line
helper, copied from the `dist/smc` you just built. Apple Silicon only.

**3. `~/Library/LaunchAgents/com.napcat.failsafe.plist`** (0644, owned by
you) — a one-shot `RunAtLoad` agent that runs
`sudo -n /usr/bin/pmset -a disablesleep 0` at login. This is crash-failsafe
layer three (see below). It is installed but not loaded into the current
session, so it cannot interrupt anything you have running; it takes effect
from your next login.

The script is idempotent — run it again after updating and it only replaces
what changed (an already-current helper still gets its root:wheel owner and
755 mode re-applied).

### Verify what was installed

Don't just trust the script's output. Check the result yourself:

```sh
sudo cat /etc/sudoers.d/napcat                          # root-only file, hence sudo
ls -l /usr/local/napcat/smc                             # Apple Silicon only: root wheel, -rwxr-xr-x
ls -l ~/Library/LaunchAgents/com.napcat.failsafe.plist  # owned by you
```

The sudoers file should contain a short comment header and then exactly the
entries listed above, with your user name in place of `<you>` (two entries on
Intel). Anything more means something other than setup.sh edited it.

> **Never widen these entries by hand.** Do not "simplify" them to something
> like `/usr/bin/pmset *` or `/usr/local/napcat/smc *`, and never add
> wildcards or drop arguments. A wildcard turns a few fixed, harmless commands
> into arbitrary `pmset` settings and arbitrary SMC writes as root, with no
> password, for anything running as you. If an entry looks wrong, re-run
> `sudo ./scripts/setup.sh` (it rewrites the file whenever it differs) or
> remove everything with `sudo ./scripts/uninstall.sh`.

## Security model

NapCat needs root for exactly two things: flipping `pmset disablesleep` and
writing two SMC keys. Instead of a privileged helper daemon or an
`AuthorizationExecuteWithPrivileges`-style prompt, it uses the smallest
mechanism macOS offers: **sudoers entries with exact argument matching.**

- **Fixed argv strings, nothing variable.** sudo's NOPASSWD matching is
  byte-exact over the full command line. The eight strings above are the
  *complete* set of privileged commands NapCat can ever run — there is no
  entry with arguments left open, so there is nothing to inject into. The
  charge limit slider does not change the privileged commands: percent
  thresholds are decided *inside the app*, which then issues one of the two
  fixed disable/enable writes. Try it after setup:
  `sudo -n pmset -a hibernatemode 25` is denied. sudo matches an entry's
  arguments as one space-joined string, so a wildcard is never confined to a
  single argument (it can match across several) — which is why these entries
  are never widened with wildcards.
- **Root-owned target binary.** The smc helper is installed to
  `/usr/local/napcat/smc` owned by `root:wheel` — never inside the app
  bundle, which is user-writable and re-signed on every rebuild. A NOPASSWD
  target that the user can overwrite would be a self-service root shell;
  this one cannot be replaced without already being root.
- **`/usr/local` ownership requirement.** The path *to* the target matters
  as much as the target: if `/usr/local` were user-writable (some Intel-era
  Homebrew setups chown it), anyone could swap the whole `napcat` directory
  and plant their own `smc`. setup.sh refuses to install if `/usr/local` is
  not root-owned, is group/other-writable, or is a symlink.
- **Trust assumption: you build `smc` yourself.** setup.sh copies whatever
  `dist/smc` you built. The source is vendored in
  [`third_party/smc/`](third_party/smc/) with a pinned upstream commit and
  SHA-256 hashes ([PROVENANCE.md](third_party/smc/PROVENANCE.md)), so you
  can audit exactly what you are compiling — but the model is "the user
  builds and installs the helper", not "a signed binary from a trusted
  distributor". If you don't want to extend that trust, read the ~800
  lines of `smc.c` first, or skip setup entirely.
- **Honest tradeoffs.** Anything running *as your user* can invoke the same
  eight commands once setup is installed — that is inherent to NOPASSWD
  sudoers and is the price of no password prompts. The blast radius is
  deliberately small: the worst any of the eight commands can do is keep
  the Mac awake, or pause/resume battery charging. None of them read data,
  write files, or accept variable arguments. If that tradeoff is not
  acceptable to you, don't run setup.sh — NapCat degrades gracefully.

## Network use and privacy

NapCat has no telemetry and no account. It makes exactly three kinds of
network request, and the code that may make them lives in five files: the
ntfy sender, the update check and three CloudKit files (structure tests fail
if any other file of the six Mac targets names URL loading or imports
CloudKit):

- **ntfy** — only for the alerts you switched on (the lid alert, session
  alerts, and the catch-up summary after a dropped connection) and the test
  message you send: each is one HTTPS `POST` of one of NapCat's fixed
  sentences to the server and topic you configured; with **Project names in
  alerts** on, a session alert's sentence also names its project. See
  [Notify me if the Mac sleeps mid-task](#notify-me-if-the-mac-sleeps-mid-task).
- **iCloud** — only in a build signed with NapCat's iCloud entitlement, as
  the release build is (a plain `make` build is not, and cannot reach
  iCloud), and only for these things. With **Phone alerts (beta)** on: one
  record per alert in your own private iCloud database (see
  [Phone alerts via iCloud](#phone-alerts-via-icloud-beta)). And while you
  pair an iPhone in **Settings › Claude**, whatever Phone alerts is set to:
  the Mac looks up the iPhone's one pairing record by its name every few
  seconds while the pairing is under way, and asks iCloud to delete it when
  the pairing ends. A deletion that did not go through is tried again at
  each later launch, until it does or you start a new pairing. While
  **Remote approvals** is on and an iPhone is paired: one record for each
  permission prompt NapCat sends to that iPhone (only Bash prompts for a
  short list of commands; see
  [Remote approvals](#remote-approvals-register-the-channel-server-preview)),
  a look every few seconds for that prompt's answer record while it is
  open, and a deletion of both when it ends; before each prompt is sent,
  and with each look for an answer, a look for the stop record (Stop remote
  control), by its name. When you switch **Remote approvals** or **Replies**
  back on after a stop: one deletion of the stop record and one look that it
  is gone. And at launch, whatever
  **Remote approvals** is set to: if NapCat still remembers a
  remote-approval prompt whose records it may have saved, it asks iCloud
  to delete that prompt's two records, by their names.
  While **Replies** is on and an iPhone is paired: when a Claude Code
  session reports that it is idle, at most five tries to offer a reply, each
  with a look for the stop record, by its name, and then at most one record
  for the reply NapCat offers; while that offer is open, a look for the stop
  record and for the reply to that offer, by their names, every few seconds
  at first and then less often; one record for that offer's outcome; and
  deletions of both and of any reply to it, by their names (see
  [Remote approvals](#remote-approvals-register-the-channel-server-preview)).
  Switching Replies off does not stop a deletion or an outcome still owed.
  And at launch, whatever **Replies** is set to: if NapCat still remembers
  reply offers whose records it may have saved, it asks iCloud to delete
  those records, by their names, and once more twenty minutes later or at
  the next launch.
- **The update check** — one unauthenticated HTTPS `GET` to `api.github.com`
  for this repository's latest release.

**The update check.** NapCat compares its own version with the latest
release's tag. When a newer release exists, the menu shows one line,
**Update available — vX.Y.Z**. **Check for Updates…** in **Settings ›
General** checks right away and, when it finds a newer release, opens that
release's page on GitHub in your browser. NapCat never downloads or installs
anything itself.

- **When.** Only when you click **Check for Updates…**, or — while **Check
  for updates automatically** is on (the default) — when you open the menu or
  Settings and the last check is at least 24 hours old. There is no timer. A
  failed check also waits 24 hours, and shows only as "Couldn’t check" in
  Settings, never in the menu.
- **What it exposes.** The request exposes your IP address, the app name and
  version in the User-Agent, and standard macOS HTTPS headers; nothing else is
  sent. No token, no cookies, no account or device identifier.
- **What it reads back.** Only the release's `tag_name`, and only if it is a
  plain `vX.Y.Z` tag. The response is capped at 256 KiB, redirects are
  refused, and the release page it opens is built from a fixed
  `https://github.com/MuratAlkan06/NapCat/releases/tag/` prefix plus that tag,
  never from a link in the response.
- **Turn it off** with **Settings › General → Check for updates
  automatically**, or

  ```sh
  defaults write com.muratalkan.napcat updateCheckAutoEnabled -bool NO
  ```

  The button still works when you want it. NapCat stores three values for
  this: the switch, the time of the last check (`updateCheckLastAttempt`) and
  the latest tag it saw (`updateCheckLatestTag`).

## Crash-failsafe design

`disablesleep` is system state, not app state — it survives NapCat exiting.
So NapCat assumes it *will* die at the worst moment and layers three
independent reverts:

1. **Clean path** — quitting the app (menu, ⌘Q, SIGTERM, SIGINT, logout)
   reverts `disablesleep` and re-enables charging before exit.
2. **Watchdog** — while Stay Awake is on, a tiny shell script polls the
   app's PID every 5 seconds. `kill -9` the app and sleep is re-enabled
   within ~5 seconds — and charging is un-paused too, if the privileged
   helper is installed. The watchdog is handed the PID explicitly (not
   PPID — orphaned processes get reparented) and stale watchdogs are reaped
   at launch.
3. **Login failsafe LaunchAgent** — covers crash-then-reboot: if the machine
   went down with sleep disabled and nothing above got to run,
   `com.napcat.failsafe` clears `disablesleep` once at the next login. The
   app *never* auto-enables Stay Awake at launch, so this cannot race a
   real session.

On top of the three layers, NapCat reconciles at every launch and every menu
open: the UI shows the *observed* `pmset -g` state, never a stored intent.
If you flip `disablesleep` outside the app, the menu reflects it on the next
open.

## Stay Awake — what is actually claimed

Tested on an M4 Pro MacBook Pro, macOS Sequoia 15.6.1: with Stay Awake on,
the machine keeps running **with the lid closed, on battery, with no
external display attached** (verified via SSH and `pmset -g log` across the
closed-lid window). That is the strong case — closed-lid *without* being
docked — and it works on Apple Silicon.

With **Lock when the lid closes** on (the default), closing the lid while
Stay Awake is on and no other display is connected locks your session and
turns the display off; the Mac keeps running, and you unlock it as after any
lock. With another display connected, the Mac stays signed in while that
display is connected, so you can keep working on it; it locks the same way
shortly after the last other display is disconnected with the lid still
closed. A display that disconnects itself when it goes to sleep counts as
disconnected. A display counts as connected only while macOS identifies the
monitor on it; if it cannot, NapCat treats the display as disconnected and
locks.

A one-time warning is shown before the first enable, because it is real: a
closed, running MacBook in a bag or on a duvet can get hot. Give it
ventilation, and turn Stay Awake off before packing it away. If you forget,
the failsafes above mean a crash or reboot won't leave sleep disabled
forever — but a running NapCat with Stay Awake on will happily keep the
machine awake, as designed.

## Charge limit — behavior and caveats

- **Apple Silicon only.** Intel charge control uses the `BCLM` SMC key,
  which is blocked on macOS 15+, and its variable values are incompatible
  with the exact-argument sudoers model above. Rather than ship something
  half-broken, Intel gets a disabled control with an explanation. Stay
  Awake is unaffected on Intel.
- **How it pauses.** NapCat probes at runtime which SMC key family your
  machine uses (`CHTE` on recent macOS, `CH0B`/`CH0C` on older systems) and
  writes the corresponding disable/enable values. Every write is verified
  by reading the key back, and a pause is additionally confirmed by
  watching the charging flag actually drop within 60 seconds — a failed
  write shows an error in the menu, never a false "paused".
- **Unavailable where macOS hides the keys.** On the newest macOS (seen on
  27.2) the charge-control keys read back empty, `CHTE` and `CH0B` alike and
  even as root, so no write can take effect. NapCat detects this and,
  instead of attempting writes, hides the Charge Limit row from the menu;
  Settings › General says "Unavailable on this version of macOS". Your
  limit is kept and re-checked each time the menu opens, and the row comes
  back as soon as the keys do. Systems that still expose the keys are
  unaffected.
- **Hysteresis.** Charging pauses at ≥ limit and resumes at ≤ limit − 5, so
  it does not flap around the threshold. A limit of 100 means "no limit".
  Unplugging, disabling the feature, or an unreadable battery all release
  the pause explicitly — NapCat fails open, never holding charging off
  blindly.
- **Not enforced when the app is not running.** The limit is a userspace
  loop, not firmware. If NapCat is quit while paused, it re-enables
  charging on the way out; if it crashes while Stay Awake is on, the
  watchdog re-enables charging within ~5 seconds; otherwise the next
  launch reconciles. But
  while it simply isn't running, nothing pauses charging — enable **Launch
  at Login** so it is always on duty. There is also a 60-second re-assert
  while paused, because macOS has been observed re-enabling charging on its
  own.
- **Optimized Battery Charging.** macOS's own OBC may hold the battery at
  80% with its own logic. The two don't conflict destructively — NapCat
  holds its pause regardless of what percentage OBC parks the battery at —
  but for predictable behavior you may want to disable OBC while using a
  custom limit (System Settings › Battery).
- **macOS 26.4+ has this built in.** macOS Tahoe 26.4 added a native charge
  limit (80/85/90/95/100%) in System Settings › Battery. On those systems,
  prefer the native control — NapCat's limiter exists because Sonoma and
  Sequoia have no user-facing equivalent.

## Uninstall

```sh
sudo ./scripts/uninstall.sh
```

Idempotent and thorough even after partial failures: clears `disablesleep`,
re-enables charging (before deleting the helper it needs to do so — and only
after re-checking that `/usr/local`, `/usr/local/napcat` and the helper are
still root-owned and not writable by anyone else; if they are not, that one
step is skipped and reported, and everything else still runs), then
removes the sudoers file, `/usr/local/napcat`, the failsafe LaunchAgent,
NapCat's saved settings and its two login-keychain items, the ntfy topic and
an earlier version's paired iPhone key (without printing any of them), and
prints a summary of everything it reverted. If you paired an iPhone, choose
**Unpair…** in Settings › Claude first: it removes the pairing (the
**NapCat paired iPhone key v2** item, in the data-protection keychain). Then delete the app (`/Applications/NapCat.app` if
you installed the disk image) and the repo / `dist/NapCat.app` and, if you
enabled Launch at Login, remove the NapCat
entry in System Settings › General › Login Items (or untick it in NapCat's
Settings › General before uninstalling).

If you installed the optional Claude busy hook, remove it as well — as
yourself, no `sudo`:

```sh
./scripts/uninstall-claude-busy-hook.sh
```

It deletes `~/.claude/hooks/napcat-busy-hook.sh` and the marker directory, then
prints the eight NapCat entries to delete from `~/.claude/settings.json` by hand
(`UserPromptSubmit`, `Stop`, `StopFailure`, `SubagentStop`, `SessionEnd`,
`Notification`, and the `PreToolUse` and `PostToolUse` entries matched to
`AskUserQuestion` — it never edits that file); restart Claude Code afterwards.
If you registered the remote approvals channel server, run
`./scripts/uninstall-channel.sh` as yourself too: it removes the `napcat`
registration from Claude Code, but only if it runs the NapCat channel server
its receipt records, and deletes the receipt.
If you registered the reply plugin, run `./scripts/uninstall-claude-plugin.sh`
as yourself too, then the one command it names,
`claude plugin marketplace remove napcat-app --scope user`. The script ends
with status 1 while that marketplace is declared; run it again afterwards to
check that nothing is left.
Finally, once NapCat has quit, you can delete its state folder
`~/Library/Application Support/NapCat` if you want nothing of NapCat's
left on this Mac. What NapCat and the iPhone app saved in your iCloud
(phone alert records; the approvals zone, any records in it and the iPhone
app's push subscriptions) is not on this Mac, and none of these steps
removes it.

Manual equivalent:

```sh
sudo pmset -a disablesleep 0
sudo /usr/local/napcat/smc -k CHTE -w 00000000   # or CH0B/CH0C -w 00 on older systems
sudo rm /etc/sudoers.d/napcat
sudo rm -rf /usr/local/napcat
launchctl bootout gui/$UID/com.napcat.failsafe 2>/dev/null
rm -f ~/Library/LaunchAgents/com.napcat.failsafe.plist
defaults delete com.muratalkan.napcat             # as yourself, not with sudo
security delete-generic-password -s com.muratalkan.napcat -a ntfy-topic >/dev/null   # as yourself
security delete-generic-password -s com.muratalkan.napcat -a paired-iphone-key >/dev/null   # as yourself
```

Don't skip the last three lines. The first keychain item is the ntfy topic,
a bearer credential (anyone who has it can read and post to your feed), and an
older install's settings may still hold a plaintext copy. The second is an
earlier version's paired iPhone key (the **NapCat paired iPhone key** item):
not a secret, but what that version would trust a signed answer by. This
version keeps the pairing in the **NapCat paired iPhone key v2** item, in the
data-protection keychain, with the Mac's own pairing key (made in its Secure
Enclave, and usable by that Secure Enclave alone). **Unpair…** in
Settings › Claude asks the keychain to delete it; if the keychain refuses, the
item stays, and
Settings › Claude says so and offers **Try Again** until a deletion or a new
pairing goes through. While NapCat's record of the refused Unpair names the
item, that holds across relaunches too. The record is kept twice — a small
file in `~/Library/Application Support/NapCat/approvals/` and a value in
NapCat's preferences — and either is enough. NapCat counts the stored key
only while a small marker file in the same folder names it; **Unpair…**
removes that marker first.

## Debug battery simulator

The entire power interface (reads *and* writes) can be swapped for an
in-memory simulator — useful for exercising the charge-limit state machine
on a desktop or without touching real hardware:

```sh
defaults write com.muratalkan.napcat debugBattery -bool YES
# restart NapCat — the key is read once at startup
```

A "Debug — Simulated Battery" section appears in the menu with a percent
slider and an AC toggle. In this mode NapCat performs zero IOKit reads and
zero privileged calls — the simulator source file has no imports at all,
and a test fails if any subprocess-capable API ever appears in it.

```sh
defaults delete com.muratalkan.napcat debugBattery   # and restart again
```

## Claude busy detection (Track B — optional, read-only)

NapCat can show whether a Claude Code turn is in flight, whether Claude is
holding your Mac awake, and how recently the companion hook last fired — the
menu's footer reads **Claude: running**, **idle** or **paused**, and
**Settings › Claude** has the rest. It can also **push a notification to your phone**
if the Mac starts sleeping while a Claude task is still running (see "Notify me
if the Mac sleeps mid-task" below). Everything here is unprivileged: no `sudo`,
no new privileged commands, no elevated helper.

It works by way of a tiny **companion Claude Code hook** that drops a per-session
marker file under `~/Library/Application Support/NapCat/claude-busy/` while a turn
is running and removes it when the turn ends. When the main turn ends but a
**background subagent** is still running, the hook keeps the marker until the last
subagent finishes (it reconciles on the `background_tasks` the `Stop`/`SubagentStop`
events carry), so NapCat still shows **running** during orchestrator-plus-subagent
work. The hook also tracks whether the main turn has ended, so a subagent finishing
mid-turn never clears the marker and a later wait in the same turn can notify again
(an existing install picks this up once you refresh the hook — see the upgrade note
under "Install and register" below). NapCat only reads those markers (cross-checked
against the live process list, fail-open so it never falsely reports "idle").

**What the hook reads and keeps.** Claude Code passes the hook each event's
details as JSON; for some events they include text such as your prompt, Claude's
final message, or the command lines of background tasks. The hook copies them to
a private temporary file in the marker folder, takes the few fields it uses, and
deletes the file before it exits (a run that was killed can leave its copy
behind; the next run more than a minute later deletes it, but not while
detection is paused). What stays is the marker, short status lines in the
folder's `hook.log`, which hold no prompt or message text, and, only while
project names are on, the last part of the session's folder name (see below).
Since hook version 8,
one of those fields can be the final message: when a turn ends while background
work is still running, the hook looks at the last 400 bytes of Claude's final
message, on the Mac, to judge whether the turn ended with a question, and logs
one word for it (`asks`, `no`, `absent` or `unreadable`). It keeps none of the
text, and nothing acts on that word yet. On every other event, and when a turn
ends with nothing left running, it does not look at the message. Since hook
version 9, the two entries matched to `AskUserQuestion` (Claude Code's tool for
asking you a question) hand the hook that question, its options and, once you
answer, your answer. The hook copies them to the temporary file with the rest;
of those two events it reads the event name, the session id and
`background_tasks`, as it does for every event, and the tool's name. None of
the question or the answer is kept, logged or sent.

Since hook version 11, and only while **Project names in alerts** is on (see
"Session alerts" below), the hook also reads the session's folder when you
send a prompt. It keeps the last part of the folder's name, not the path, in
a file of its own beside the marker. `hook.log` gets one word for it
(`written`, `kept`, `absent` or `refused`), never the name. The hook deletes
that file when the session ends, on its first run after 12 hours without a
prompt in the session and, once the switch is off, on its next run; like
everything the hook does, not while detection is paused. With the switch off
the hook does not read the folder.

### Install and register — BY HAND

```sh
./scripts/install-claude-busy-hook.sh
```

That copies the hook to the stable path `~/.claude/hooks/napcat-busy-hook.sh`
(so `make clean` never removes it), creates the marker directory, and **prints**
the exact registration to paste into `~/.claude/settings.json`. The new copy
is written under a temporary name, checked with `bash -n` and checked to end
with its final `exit 0` line, then put in place of the old one in a single
rename; a copy that does not parse, or does not end with that line, is refused
and the old one is kept. The installer
never edits `settings.json` itself. Merge these eight entries into your existing
`"hooks"` object (replace `<HOME>` with your home directory — the installer
prints the absolute paths for you):

```json
"UserPromptSubmit": [ { "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ],
"Stop":            [ { "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ],
"StopFailure":     [ { "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ],
"SubagentStop":    [ { "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ],
"SessionEnd":      [ { "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ],
"Notification":    [ { "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ],
"PreToolUse":      [ { "matcher": "AskUserQuestion", "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ],
"PostToolUse":     [ { "matcher": "AskUserQuestion", "hooks": [ {"type":"command","command":"/usr/bin/env","args":["-i","HOME=<HOME>","/bin/bash","<HOME>/.claude/hooks/napcat-busy-hook.sh"],"timeout":5} ] } ]
```

The `SubagentStop` entry is what keeps NapCat showing **running** while a
background subagent is still working after the main turn ends (the
orchestrator-plus-subagents workflow). The `Notification` entry has **no
matcher**: the hook tells waiting-on-you notifications (a permission prompt, an
MCP input request) apart from idle ones, keeping the session busy while Claude
waits for you, so it needs to receive every notification type. The
`PreToolUse` and `PostToolUse` entries are the opposite: each **keeps its
`"matcher": "AskUserQuestion"`**, so the hook runs only around Claude Code's
tool for asking you a question (see "Session alerts" below). Every path
through the hook ends in exit 0 and it prints nothing, so it does not block or
change the question. It runs before the question is shown and normally takes
well under a second; the registration's 5-second timeout bounds it, and a
hook that times out does not block the tool call. If the matcher is left off,
the hook runs before and after every tool call instead: it still prints
nothing, and for any other tool it changes nothing but adds a line to
`hook.log`. If you already have `PreToolUse` or `PostToolUse` hooks, add the
NapCat object to that array instead of a second key. **If you registered an
earlier version of this hook**, add whichever of the `SubagentStop`,
`PreToolUse` and `PostToolUse` entries you are missing, remove
`"matcher":"idle_prompt",` from your `Notification` entry, re-run
`./scripts/install-claude-busy-hook.sh` to refresh the installed script, and
start a new Claude Code session so it loads. The installer prints the hook
version it installed, and NapCat warns — in the menu and in **Settings ›
Claude** — when the installed copy is older than the one this build expects.

**The exec form (`/usr/bin/env -i HOME=… /bin/bash …`) is a security requirement,
not cosmetic.** `env -i` strips `$BASH_ENV` and every exported `BASH_FUNC_*`
before bash starts; registering the bare script path (shell form) would let those
run attacker code before the hook's own safeguards ever execute. Paste it exactly.
Hooks load at session start, so **open a new Claude Code session** afterward.

The hook is written to stay out of your Claude Code session's way: every path
through the complete script ends in exit 0, it never prints to stdout, it does
its marker write in the background, and it does nothing at all if a
kill-switch flag is present.
A copy of the hook that was cut short stops at once, without reading the event
or writing anything. Before anything else, the hook looks at the last
non-blank line of its own file and goes on only if that line is the final
`exit 0`; a copy cut anywhere runs nothing beyond that check. Spaces, tabs and
blank lines after that line are fine (the check reads the file's last 256
bytes), so an editor adding a newline does not switch the hook off. A copy cut
short inside its very first line of code can still end with a blocking status
until the hook is reinstalled; the installer never installs such a copy.

### Kill switch

Pause detection at any time from **Settings › Claude** (**Pause detection** —
kept out of the menu so it cannot be flipped by accident), or by hand.
While it is paused the menu's footer reads **Claude: paused** with a warning
sign, and an armed lid alert reads "Cannot fire — Claude detection is paused":
with no busy markers, the alert can never fire. Pausing detection silences
**Session alerts** too — no finish or waiting push goes out until you resume.

```sh
touch "$HOME/Library/Application Support/NapCat/claude-busy/DISABLED"   # pause
rm    "$HOME/Library/Application Support/NapCat/claude-busy/DISABLED"   # resume
```

While the flag exists the hook no-ops immediately.

### Uninstall — BY HAND

```sh
./scripts/uninstall-claude-busy-hook.sh
```

Removes the installed hook and the marker directory and prints which
`settings.json` entries to delete. Like the installer, it never edits
`settings.json`; delete the eight NapCat entries yourself and restart Claude Code.

### Notify me if the Mac sleeps mid-task

The classic mistake this guards: you turn **Stay Awake** off, close the lid a
minute later, and only discover hours afterwards that the long Claude run died
with the machine. When it is armed, NapCat notices the sleep starting, checks
that a Claude turn is actually in flight, and pushes one notification to your
phone via [ntfy](https://ntfy.sh) before the Mac goes down. With **Phone
alerts (beta)** on, it goes through iCloud first and ntfy is the fallback (see
[Phone alerts via iCloud](#phone-alerts-via-icloud-beta)); the ntfy setup below
is still what arms it.

It is **notify-only**: it never controls Claude, never changes sleep or charging
state, never arms itself, and never sends anything but its own fixed sentence.

> **Why ntfy and not iMessage?** NapCat originally texted you an iMessage. Two
> things killed that: iOS suppresses notification *banners* for messages you send
> to yourself (the text arrived, but silently — exactly the one thing this
> feature exists to do), and the AppleScript path only worked while Messages.app
> was open, which is not something you can assume as a Mac goes to sleep. ntfy
> has neither problem, needs no Automation permission, and survives rebuilds.

**Set it up:**

1. Install the **ntfy** app on your iPhone or Android phone (App Store / Play
   Store / F-Droid), or just open <https://ntfy.sh> in a browser.
2. Invent a **topic name** and subscribe the app to it. ⚠️ **The topic name is
   the password.** ntfy has no accounts, so anyone who guesses your topic can
   read *and* post to it. Use something long and random — the shape is
   `napcat-<paste-your-own-random-suffix>`, not `napcat`. Generate the suffix
   rather than typing one you thought of (`openssl rand -hex 8` is enough), and
   **do not copy any example from this README or from the app**: an example
   everybody can read is a feed everybody can read. Allowed: letters, digits,
   `_` and `-`, up to 64 characters. Or let NapCat make one: **Generate** in
   step 3 fills in `napcat-` plus 22 random characters. Tick **Show**, then
   subscribe your phone to exactly that.
3. Open **Settings › Alerts** (the gear in the menu, or ⌘,) and click
   **ntfy settings…**, paste the topic,
   and leave the server as `https://ntfy.sh` unless you run your own instance.
   The topic field is masked like a password; tick **Show** to proofread it.
   **Generate** (next to **Show**) fills in a long random topic. A topic under
   16 characters gets a gentle "Short" note, but it still saves.
   If a password suggestion ever appears over the topic field, press **Esc**
   instead of clicking it, and check the topic with **Show** before **Save**.
   A custom server must be an `https://` origin and nothing more — no path,
   query, fragment, or `user@` part, and a plain ASCII host name or IP address
   (`https://ntfy.example.com:8443`). Anything else is refused with an
   explanation in the dialog rather than half-saved.
4. Turn the **Lid alert** toggle on.
5. **Send test message** (in **Settings › Alerts**; switching the toggle on with an
   untested topic sends one automatically) — your phone should show a banner
   within a couple of seconds. **The feature does not arm until a test message
   is accepted**, so the lid-close alert is never the first thing your topic is
   trusted with.

The menu then shows a caption under the toggle whenever it is not armed, and
**Settings › Alerts** keeps the outcome and time of the last message under
History — which also shows in the menu, below the cards, whenever it is a
failure. It deliberately never displays the topic itself.

You can check a topic from the terminal without NapCat:

```sh
curl -d "hello from the terminal" https://ntfy.sh/<your-topic>
```

**What it actually promises — read this.**

- **Best effort, not guaranteed.** NapCat holds the sleep for about 1.5 seconds,
  which gives the POST a chance to leave the Mac — *not* a guarantee that ntfy
  answered before the machine went down. If it did not, the menu says
  "unconfirmed", never "sent". Once ntfy *has* the message it holds it for 12
  hours, so a phone that is briefly offline still gets it.
- **A deliberate sleep notifies you too.** The lid alert does not tell a
  closed lid from Apple menu → Sleep. If a Claude task is running and Stay
  Awake is off, both send the message.
- **Not while Stay Awake is on** (the Mac is not really sleeping on you), not
  when no Claude turn is in flight, and at most once every 15 minutes.
- **Changing the topic or server disarms it** until you run the test message
  again — a feed nobody has proven should never be trusted with the real alert.
- **Your topic is a shared secret with a public server.** Treat it like a
  password: do not paste it into screenshots, issues, or logs. NapCat never
  writes it to the unified log, and the menu never renders it. It is stored in
  your login keychain (the **NapCat ntfy topic** item), never synced through
  iCloud Keychain. An older install's plaintext copy in NapCat's preferences
  is moved there at first launch and then deleted. Other apps have to ask
  you before they can read it, but that is not a wall against software already
  running as you. `sudo ./scripts/uninstall.sh` deletes the item. The operator
  of whichever ntfy server you use also sees the topic and the message text,
  and holds it for 12 hours.

**How it works, briefly.** NapCat registers for system power notifications
(`IORegisterForSystemPower`) *only while armed* — switched off, it has no
presence on the sleep path at all. The message is a plain-text HTTP POST to
`<server>/<topic>` with fixed `Title`/`Priority`/`Tags` headers, and the body is
built by NapCat from a fixed template plus the time and the number of busy
sessions. **Nothing from your Claude conversation, prompts, or file paths can
reach this message** — the sending API has no free-text parameter at all, not
even a String. The URL is assembled only from a topic that already matched
`^[A-Za-z0-9_-]{1,64}$` and an `https` origin with no path, and the finished URL
must match those two pieces byte-for-byte or the send is refused. The origin is
checked in its *un*-decoded form and its host must be a plain
`[A-Za-z0-9._-]` name, so a percent-encoded address cannot smuggle a path,
query, fragment, or `user@` back in; and before publishing, the built request is
re-checked to be exactly “that origin plus one path segment”. HTTP redirects are
refused outright — following one would hand your topic to whatever host the
server named — so a redirected publish is reported as a failure.

### Session alerts — finish and waiting pushes

Two more pushes ride the same ntfy feed (or iCloud first, with
[Phone alerts](#phone-alerts-via-icloud-beta) on), behind one **Session alerts** toggle
(right under **Lid alert** in the menu). **Finished:** the busy hook keeps a
session's marker until the main turn *and* every background subagent it started
have ended, so the marker going away *is* the finish — NapCat pushes then.
**Waiting:** when Claude stops mid-turn to wait for you (a permission prompt, an
MCP input request, a usage-limit wait), the hook marks the session as waiting
and NapCat pushes once for that wait. When the wait is a direct question
(Claude Code's `AskUserQuestion` tool, with the two entries hook version 9
registers), the push opens with "Claude is asking you a question" instead of
"Claude is waiting for you"; the rest of it is the same. A push that stands for
two or more waits keeps the plain wording.

While armed, NapCat watches the marker folder with a file-system notification on
that one folder — nothing polls, and with the toggle off the watcher does not
exist. Detection being paused (**Settings › Claude → Pause detection**)
silences both pushes, and the row says so.

- **Same topic, server and test message as the lid alert** (set under
  **Settings › Alerts → ntfy settings…**). Switching Session alerts on with a topic that
  has never been tested sends the test message first, and nothing arms until it
  is accepted — a session alert is never the first thing your topic is trusted
  with. The two toggles are otherwise independent.
- **A minimum run before either push fires** — configurable, default 60 s
  (measured from when the session became busy): with one, a quick answer, or a
  permission prompt seconds after you hit Enter, stays quiet — you are still
  looking. Choose it in **Settings › Alerts** ("Minimum run before alerting"),
  or under **ntfy settings… → Session alerts**: Immediately, 30 seconds, or 1,
  2, 5 or 10 minutes. One value
  covers both pushes, and a change takes effect at once, without restarting
  NapCat. Any other whole number of seconds from 30 to 600 can be set with
  `defaults write com.muratalkan.napcat finishAlertMinimumRunSeconds -int <seconds>`
  (0 is Immediately; any other value outside 30 to 600 is clamped); the dialog
  shows it as its own entry and keeps it until you save a different choice.
- **Immediately means no minimum.** Every finish and every wait pushes,
  however short the run, and finishes close together still fold into one
  message. A push for a run under a minute names no minutes ("A Claude
  session finished — none still working", "Claude is waiting for you").
  NapCat reads the marker folder once it has been quiet for 2 seconds, so a run
  or a wait that is over within about 2 seconds can be missed and push nothing.
- **Finishes close together fold into one message** ("3 Claude sessions finished
  — none still working"), which also keeps the feed clear of ntfy's rate limit.
- **One waiting push per turn**, unless the session stops or resumes in between,
  or you answer a direct question: a later wait in that turn pushes again.
- **The message vocabulary is closed**: fixed words, counts and minutes. For
  example: "A Claude session finished after 42 min — 1 still working",
  "Claude is waiting for you — 12 min in", "Claude is asking you a question —
  3 min in". A question push never carries the question itself. With
  **Project names in alerts** switched on, a session alert also names its
  project: the last part of the session's folder name. The name is used only
  when it is 1 to 64 ASCII letters, digits, spaces and `. _ - ( ) & + ,` with
  at least one letter or digit (spaces at its ends are dropped, and several
  in a row count as one). Any other name is left out. So is one with a dot
  between two letters or digits (`example.com`, `v1.2`), and one that is too
  long for its alert; a name is never shortened. No other text from your
  session is in an alert.
  While the Remote approvals preview is switched on, a waiting push may add how
  many permission prompts wired sessions just opened, and their tool kind from
  a fixed list ("— 1 Bash permission prompt") — never a command, a path or any
  other text from the session. Only prompts the safety gate could ever let
  leave the Mac are counted, and today those are only Bash prompts whose
  whole command is one of a short list of build, test and status commands
  (the list is in [design/remote-approvals-catalogue.md](design/remote-approvals-catalogue.md)).
  A Read prompt is never counted, whatever file it names, since a list cannot
  name every credential file; nor is a prompt the gate recognizes as
  privileged, settings or secret from its fixed list of commands and
  locations.
  Both publish at ntfy priority `high`, tagged `white_check_mark`
  (finished) or `raised_hand` (waiting).
- **Project names in alerts** (Settings › Alerts, under "Session alerts").
  Project names are off by default. When on, the name can be read wherever the
  alert is: on your iPhone's lock screen, in your iCloud alert records, which
  Apple can read, and on your ntfy topic, which the ntfy server and anyone who
  knows the topic can read. For example: "A Claude session finished in “napcat”
  after 42 min — 1 still working on this Mac". An alert names one project or
  none: one that stands for sessions of several projects goes out without a
  name. It needs busy hook version 11; refresh an older one (see "Install and
  register"). A session that was already running when you switched it on is
  named from the first prompt you send it after its work has finished.
- **Settings › Alerts shows the outcome of the last session alert** under
  History; a refused, failed or unconfirmed one also shows in the menu, below
  the cards. A send that provably never
  left the Mac (no connection, DNS, TLS) is held and delivered once the
  connection is back (next bullet); anything that may have reached ntfy — one
  the server refused (for example, rate-limited), or one whose answer never came
  back — is never sent again, so you may occasionally miss one rather than get a
  duplicate. After ntfy answers a session alert with HTTP 429 (rate-limited),
  session alerts are held and folded for ten minutes, then sent as one message;
  the lid alert is unaffected.
- **Session alerts heal across a lost connection.** When this Mac loses its
  network (for more than two seconds), or a session alert cannot leave the Mac,
  NapCat holds session alerts instead of dropping them. They go out once, in
  order, as soon as the connection is back: when the network returns, on the
  next session event, or the next time you open the menu, whichever comes
  first. An open rate-limit hold still comes first. If the outage lasted at
  least a minute, one more push follows, for example "Connection was down 14 min.
  2 session alerts delivered late." (priority `high`, tagged `signal_strength`).
  A held alert older than 12 h is dropped and counted ("1 session alert
  dropped.") rather than delivered stale. While session alerts are held the
  menu shows one warning under Session alerts. NapCat watches the network only
  while that could matter: Stay Awake is on, a Claude session is being tracked,
  or something is still held. **Lid alerts are unaffected.** A lid alert fires
  the moment the Mac starts sleeping and is never held for later, because one
  delivered at wake would be stale. If it cannot leave the Mac during an outage,
  it is only counted ("1 lid alert missed.") in that same push.
- **The marker folder has to exist.** Until the busy hook is installed — or
  after its folder is deleted — the row says to install the Claude busy hook first.
  After the folder is created or recreated, the feature re-arms on the next
  menu open.

### Phone alerts via iCloud (beta)

The lid alert and session alerts can also reach your iPhone through iCloud.
NapCat saves each alert as one small record in your own private iCloud
database (CloudKit), and the companion iPhone app shows it as a notification.
The record carries the same sentence an ntfy message would and, with project
names on, the project's name; nothing else: no topic, no server address,
nothing more from your Claude session. No server
besides Apple's iCloud is involved, so on this path there is no topic to guard.

It is a **beta** and it is **off by default**:

- **The iPhone app, NapCat Alerts** (NapCat on the Home Screen), is a
  TestFlight beta, version 0.1.0 (build 1), for iOS 18 or later. It is not on
  the App Store. Your iPhone and your Mac must be signed in to the same Apple
  Account.
- **Switch it on** in **Settings › Alerts → Phone alerts (beta)**. NapCat then
  tries iCloud first and **ntfy becomes the fallback**. An alert goes out over
  ntfy instead when it never reached iCloud (no connection, iCloud unreachable,
  this Mac not signed in to iCloud), when iCloud refuses it for any reason
  (your iCloud storage is full, for example), and when iCloud reports the
  request done but never confirms the alert itself was saved. Rarely, that
  means the same alert arrives twice, in the iPhone app and over ntfy; NapCat
  prefers that to sending nothing. The exception is when the answer never comes
  back (the request times out or the connection drops), or iCloud reports an
  error NapCat does not recognize for the request as a whole: the alert may
  already be in iCloud, so it is not sent again over ntfy, and you may
  occasionally miss one this way.
  **Send test message** takes the same path, so the test should arrive in the
  iPhone app.
- **Your ntfy setup stays as it is.** The alerts still arm through it: a topic
  and an accepted test message (see the setup steps above). Existing topics
  keep working unchanged, and with Phone alerts off NapCat sends through ntfy
  exactly as before.
- **iCloud delivery needs the signed and notarized release build** (the
  v1.6.0 disk image or later). A build you make yourself with `make` is ad-hoc
  signed, without the iCloud entitlement, and cannot use iCloud. NapCat reads
  its own entitlements at runtime and, without that one, keeps sending
  through ntfy; with Phone alerts on, the menu and **Settings › Alerts** say
  "Phone alerts: unavailable in this build — it is not signed for iCloud, so
  alerts go to ntfy".
- **Install the iPhone app before you switch it on.** An alert that iCloud
  accepts is not also sent over ntfy, so it reaches the iPhone app only.
- **"Accepted by iCloud" is as far as NapCat can see**, like "accepted by
  ntfy": the push to the phone happens after that. **Settings › Alerts** shows
  the last phone alert under History; a failed or unconfirmed one also shows
  in the menu, below the cards. When iCloud refused it because your iCloud
  storage is full, that line says so and what ntfy did with the alert, and
  Settings adds the way out: free up space in iCloud or upgrade your iCloud
  plan. Both go away with the next alert iCloud accepts.
- **The records stay in your iCloud database.** This beta never deletes them.

### Remote approvals: register the channel server (preview)

Remote approvals are a preview, off by default. While the switch is on, an
iPhone is paired and this build can reach iCloud (a build signed for
iCloud; a plain `make` build cannot), NapCat sends a permission prompt to
that iPhone only when it is a Bash prompt whose whole command is one of a
short list of build, test and status commands (`git status`, `git diff`,
`make test`, `swift build`, `swift test`, `npm test`). It goes as one
record in your private iCloud database, with the tool's name, the command
and the project label encrypted (its two times and its format version are
not), and the iPhone shows it. NapCat reads those three facts as each
prompt opens; every other prompt stays on this Mac, and so does every
prompt while any of them is missing or cannot be read. A read of the
paired iPhone's key that the keychain has not answered within two seconds
counts as one that cannot be read; once the keychain has answered it, the
next read asks the keychain again. You can answer a prompt on the iPhone
while it is listed under Waiting, after Face ID or Touch ID, and the paired
key signs your answer; its dialog stays answerable in the terminal.
A switch-on stored
before an answer could reach a dialog is not carried over: after that
update the switch stays off until you switch it on. This build's channel
server passes an answer back to Claude Code only for a Bash prompt whose
whole command is one of the short list of build, test and status commands,
as the server itself reads the prompt Claude Code sent it, and only once
for each prompt; you answer every other dialog in the terminal.

**Stop remote control.** A stop record in Remote approvals' zone of your
iCloud keeps Remote approvals off on the Mac. NapCat looks for it before
each prompt it sends and with each look for an answer: while it is there,
or while a look does not find it gone (for a prompt, within three seconds),
prompts stay on this Mac and no answer counts. Once found, NapCat switches
Remote approvals off, notes the stop in its preferences, and the menu and
**Settings › Claude** say so. A stop turns Replies off too. It stays in
force until you switch Remote approvals or Replies back on at the Mac; the
Mac then removes the stop and confirms it is gone, and both stay off if it
cannot. Each of the two switches comes back only when you switch that one on.

**Replies.** The Replies switch in **Settings › Claude** is off by default,
and only that switch, on this Mac, turns Replies on. While the switch is on,
an iPhone is paired and this build can reach iCloud, NapCat listens on this
Mac for Claude Code sessions that take replies from the paired iPhone. It
listens at a socket only your user can reach.

Switching it off, **Unpair…**, a new pairing, a stop found from the iPhone
and quitting NapCat each end every open reply. When a session reports a
reply it could not confirm, reports one as a command, or sends no word after
one, NapCat turns Replies off until you turn them on here. The menu and
**Settings › Claude** then say so, also after NapCat quits and opens again.

While Replies are on, NapCat gives you a chance to reply from the iPhone
each time a session reports that it is idle after finishing a turn. If an
offer cannot be made or saved, NapCat tries again by itself while the
session still waits and the Mac stays awake: after half a minute, then at
longer intervals, for the first ten minutes. The iPhone may then alert you
again. Each offer is one record in your private iCloud database,
signed by this Mac, and it ends within ten minutes. It carries the project
label the session states and the end of Claude's last message, both as
received. NapCat looks for the stop record before every offer: while it is
there, or if NapCat cannot check iCloud for it, NapCat makes no offer. When
an offer ends, NapCat writes its outcome as at most one signed record. It
starts no such write after **Unpair…** or a new pairing. When an offer could
not be saved in iCloud, when iCloud twice did not answer for an offer with
none published in between, when this Mac's key did not sign one, or when
NapCat could not make the file that tells sessions Replies are on, the menu
and **Settings › Claude** say so in one line with what to do. The line goes
with the next published offer or when Replies end.

While an offer is open, NapCat looks for the reply to it, by that offer's
own name. Every look reads the stop record first: while it is there, or
while the look does not find it gone, no reply is handed on. A reply counts
only when the paired iPhone's key signed exactly its text, its time and what
that offer showed, and when its text passes the reply rules. NapCat then
hands the text, unchanged and once, to the link that offer was made for and
to no other, and only while Replies are on. An offer takes one reply. NapCat
deletes each reply it has read. Anything else delivers nothing.

The iPhone app has a Replies switch of its own in its Settings, off by
default: it decides whether that iPhone looks for offers, shows them and is
notified of them, and it never turns Replies on at the Mac. With it off, the
Mac still stores its offers in your iCloud while Replies are on there.

While a reply offer is open, the end of Claude's last message, as it was
written, and your reply are stored in your private iCloud database until
NapCat deletes them, normally when the offer ends. With Advanced Data
Protection off, Apple can read them; NapCat recommends turning it on. The
project label a session states is stored with its offer in the same way, can
be read by Apple on the same condition, and is deleted with it. NapCat
deletes these records by the names of its own offers, which it keeps in its
preferences until the last deletion is confirmed, and at launch whatever a
past run left.

Registering the
channel server connects the Claude Code sessions you start with the flag
below to whatever is listening at NapCat's socket: normally NapCat itself,
while **Preview: listed prompts to iPhone** in **Settings › Claude** is on,
so that it can see their prompts. The server checks that the listener runs as you, not
yet that it is NapCat, so a program already running as you could listen
there instead, whether the preview is on or off, and read those sessions'
permission prompts: the tool's name and its arguments (for a shell command
the command, for a file write the path and the content). Such a program
could also answer those sessions' prompts for the listed build, test and
status commands, allow or deny; the server passes no other answer back.

The server is built into the app, at
`NapCat.app/Contents/MacOS/napcat-channel`, and signed with it. Register it
with Claude Code once, from a clone of this repository (the disk image does
not include the scripts), as yourself, with no `sudo`:

```sh
./scripts/install-channel.sh                    # /Applications/NapCat.app
./scripts/install-channel.sh dist/NapCat.app    # or a make build signed with NapCat's Developer ID
```

The script:

- **verifies the server's code signature, and the app's, before doing
  anything else**, and stops if either check fails. Both must be signed
  with a Developer ID Application certificate of NapCat's own team, the
  one releases are signed with, so a plain `make` build (signed ad hoc),
  an Apple Development build, or another team's build is refused;
- **checks the receipt's folder before registering anything**, so a folder
  it refuses leaves no registration behind. It creates that folder,
  `~/Library/Application Support/NapCat/approvals`, if it is missing, and
  sets it to 0700, before it looks for Claude Code or reads the entry, so a
  run that stops after that point can leave the folder in place;
- **registers the server through Claude Code's own CLI**, at user scope and
  under the name `napcat`:
  `claude mcp add --scope user --transport stdio napcat -- <NapCat.app>/Contents/MacOS/napcat-channel`.
  Running it again leaves a matching entry as it is; only the entry's
  command is compared, not its arguments or environment. If the entry
  points at another copy of NapCat (for example, after you moved the app),
  the script points it at this one. It stops without registering or
  removing anything if a different server is already registered as
  `napcat`, or if it cannot read the entry (`claude mcp get napcat`
  answered in a way it does not recognise, as a newer Claude Code might);
- **writes a small receipt**, mode 0600, holding the server's version and
  path, to `~/Library/Application Support/NapCat/approvals/channel-registration`;
- **prints the flag** to start each session with. It never edits Claude
  Code's configuration files or your shell profile itself.

Claude Code loads the channel only in sessions started with this flag, and
asks you to confirm it when the session starts:

```sh
claude --dangerously-load-development-channels server:napcat
```

Add the flag to the command you start Claude Code with. Because the entry is
at user scope, Claude Code starts the server in every session. Without the
flag the server stays idle: it offers no tools, and no prompt reaches it.
The server passes prompts on only from Claude Code builds NapCat has
checked; in a session from any other build, NapCat does not see them.

**What the check is not.** The script verifies the bundle once, when it
runs. The registration names a path, not the code: Claude Code starts
whatever is at that path in every later session, and nothing re-checks its
team or Developer ID signature. Anything that can write to the bundle can
change what runs there, as it could by running `claude mcp add` itself, and
an update that replaces the app in place is picked up the same way. What a
server may do once it reaches NapCat is decided by NapCat, not by this
registration.

**If you move or rename NapCat.app, run the script again**, because the
registration names the server's path. **Run it again after you install a new
NapCat build, too**: it keeps a matching registration as it is and rewrites
the receipt with the new server's version. Then end every Claude Code session
you started with the flag, and start it again. A session keeps the server it
started with, so what this section says about this build's server holds for a
session only once that session has started it. NapCat refuses the prompts of
a server whose version is not its own, which keeps them out of NapCat but does
not change that server. A channel server of version 3 (the receipt's
`version=` line) passes no answer back; one of version 4 passes one back
only for the listed build, test and status commands; one from a build before
version 3 passes one back for any prompt, from whatever is listening at the
socket.

To undo the registration:

```sh
./scripts/uninstall-channel.sh
```

That removes the `napcat` registration, but only if it runs the NapCat
channel server the receipt records, and deletes the receipt. A NapCat
registration the receipt does not record is left in place and reported, with
the command that removes it; if the script cannot read the entry, it says
so and exits with an error rather than reporting success, and keeps the
receipt for the next run.

To undo it by hand instead, look at the entry first with
`cd / && claude mcp get napcat` (from `/`, as the scripts run it, so that no
project's own `napcat` entry stands in for the user-scope one), because
`claude mcp remove napcat --scope user` removes any user-scope server of
that name, not only NapCat's. If the entry's command is NapCat's channel
server (`<NapCat.app>/Contents/MacOS/napcat-channel`), remove it with that
command, then delete
`~/Library/Application Support/NapCat/approvals/channel-registration`.

### Replies: register the plugin for Claude Code

A Claude Code session takes replies through a small plugin, `napcat`, that is
built into the app, at `NapCat.app/Contents/Resources/claude`. NapCat never
puts it into Claude Code by itself. You do, once, from a clone of this
repository (the disk image does not include the scripts), as yourself, with no
`sudo` and no argument:

```sh
./scripts/install-claude-plugin.sh
```

It turns nothing on: the Replies switch in **Settings › Claude** stays off by
default. Replies need Claude Code 2.1.355 or later: on an older version the
plugin opens no link, and no reply reaches a session.

The script:

- **accepts NapCat at one place**, `/Applications/NapCat.app`, on the startup
  volume, and checks that place first: every folder on the way to the reply
  helper and to the plugin, the helper itself and the plugin's four files
  belong to root or to you and are writable by nobody else but the groups
  wheel and admin, and the plugin's folder holds its four files and nothing
  else;
- **verifies the signatures of the app and of its reply helper, and then the
  plugin's own manifests.** Both must be signed with NapCat's Developer ID, so
  a plain `make` build (signed ad hoc), an Apple Development build, or another
  team's build is refused. If a check fails, the script says why and registers
  nothing;
- **checks the receipt's folder before registering anything**. It creates that
  folder, `~/Library/Application Support/NapCat/approvals`, if it is missing,
  and sets it to 0700, so a run that stops after that point can leave the
  folder in place;
- **changes Claude Code's configuration only through Claude Code's own
  commands**, both at user scope. The first declares the marketplace
  `napcat-app`, which is the folder in the app; the second installs the plugin
  `napcat` from it:
  `claude plugin marketplace add /Applications/NapCat.app/Contents/Resources/claude --scope user --json`
  and `claude plugin install napcat@napcat-app --scope user --json`. Running it
  again leaves a matching registration as it is. It stops without registering
  anything if another marketplace has that name, if a plugin named `napcat` is
  installed from anywhere else or at another scope, if you disabled this
  plugin, or if it cannot read Claude Code's answer;
- **writes a small receipt**, mode 0600, holding the plugin's version as its
  manifest in the bundle names it, the plugin's marketplace folder and the
  date, to
  `~/Library/Application Support/NapCat/approvals/napcat-link-registration`.

There is nothing to add when you start a session: new Claude Code sessions load
the plugin by themselves. If you move or rename NapCat.app, the plugin stops
until the app is back at `/Applications/NapCat.app` and you run the script
again.

To undo the registration:

```sh
./scripts/uninstall-claude-plugin.sh
```

That uninstalls the plugin, but only if Claude Code lists it at user scope from
NapCat's own folder and the receipt records that folder, and deletes the
receipt. Anything else named `napcat` or `napcat-app` is left in place and
reported. The script never removes the marketplace. It ends with status 1 and
names the one command that does:

```sh
claude plugin marketplace remove napcat-app --scope user
```

That command is yours to run: Claude Code then also uninstalls every plugin you
installed from that marketplace, this plugin at another scope or for one
project included, and deletes what those plugins saved. Status 1 is the normal
end of the run that uninstalls the plugin, because the marketplace is still
declared then. To check that nothing is left, run the script again: with
nothing left it ends with "Done." and status 0.

### Honest limitations

- **Best-effort markers.** If a Claude session ends uncleanly a marker may linger;
  markers older than 12 h are ignored and swept automatically, and the live
  process cross-check suppresses "running" when no Claude process is present.
- **Classification is heuristic.** A process whose executable basename is exactly
  `claude` is confirmed; `node` and other claude-adjacent images are treated as
  "uncertain" (which keeps a real marker standing rather than dropping it).
- **The lid alert can miss.** If NapCat cannot read the sleep state or sample
  Claude quickly enough as the machine goes down, it stays quiet rather than
  guessing — with one exception: if the sleep state is unreadable but a Claude
  task *is* running, it errs toward sending the push.
- **A phone on silent may stay silent.** Lid alerts publish at ntfy's `urgent`
  priority (5, alias `max`); session alerts publish at `high` (4), so silent
  mode still applies to them. As of October 2026 the App Store's ntfy iOS app
  is 1.7.0 (May 2026); v1.8.0, which adds Critical Alerts for `urgent`
  messages (bypassing silent mode and Do Not Disturb), is still unreleased
  (check the [ntfy release notes](https://docs.ntfy.sh/releases/)). Until
  then, iOS shows a normal notification and silent mode applies.
- **Session alerts have a horizon.** Detectable run length is capped at 12 h
  since the session's last hook event.
- **A restart can under-count the minutes with an older hook.** Since busy
  hook version 7 the marker records when its episode began, so a NapCat
  restart mid-run (or Session alerts switched off and back on) keeps that
  session's run minutes. Markers written by hook version 6 or earlier carry no
  episode start, so until the hook is reinstalled such a session is still
  re-anchored at its latest hook event: the minutes in its pushes can come out
  low or be left out, and a run that ends within the minimum run (60 seconds by
  default, none with Immediately) of that point stays quiet. Upgrade in this
  order: rebuild and relaunch NapCat first, then reinstall the hook
  (`./scripts/install-claude-busy-hook.sh`) and start a new Claude Code session.
  A NapCat build older than the hook cannot read version 7 markers at all.
- **An outage lives in memory only.** When an outage began and which alerts are
  held across it are kept by the running app, not saved. Quitting or
  restarting NapCat mid-outage forgets the outage and its held alerts: they are
  not delivered, and no "Connection was down" push follows.
- **Session alerts reveal when you work.** Every alert adds a little
  work-pattern metadata (when you start and stop) to your topic feed — the topic
  is the password, keep it private.
- **The question wording is best-effort.** NapCat learns of a direct question
  from the two hook events around Claude Code's `AskUserQuestion` tool. A
  question you dismiss without answering leaves the session marked as asking
  until another hook event replaces it (your next prompt or the end of the
  turn at the latest), so a permission wait in between can be pushed as a
  question. If you answer at the very moment the question's waiting
  notification fires, that push can be lost, or the session can stay marked as
  waiting on the question: the push may then still read as a question, and a
  later wait in that turn may not push separately. Anything else that rewrites
  the busy marker while a question is open (a subagent finishing, say) makes
  its push use the plain wording. With a NapCat build older than hook version 9,
  a question wait pushes nothing at all, so relaunch NapCat before you
  reinstall the hook.
- **A finish alert can come early with an older hook.** With a hook installed
  before the main-turn tracking above, a subagent finishing mid-turn can clear
  the busy marker early and trigger a premature finish alert; refresh the hook
  (the upgrade note under "Install and register") to get the fix.
- **Lid and finish can overlap.** If the finish send is in flight when the lid
  closes, the lid alert still goes out (separate lanes) — best-effort, like
  every push.
- **One rate-limit budget for both.** ntfy.sh rate-limits per IP, so session
  alerts and the lid alert draw on one daily budget; if a session alert is
  refused with HTTP 429, turn Session alerts off for the rest of the day so the
  lid alert keeps its headroom.

## Development

```sh
make            # release build + assemble dist/NapCat.app + ad-hoc codesign
make run        # build, then (re)launch the app
make test       # unit tests (Swift Testing)
make frames     # re-render the menu bar cat's frames from art/idle and art/run
make smc        # build the vendored smc CLI to dist/smc
make release-artifacts  # make, then dist/NapCat-<version>.dmg + .sha256
make clean      # remove .build/ and dist/
```

Notes:

- **Use `make test`, not bare `swift test`.** On machines with Command Line
  Tools only (no Xcode.app), SwiftPM passes the Testing framework path
  incorrectly to its derived test runner and `swift test` exits 0 having
  executed *zero* tests. `make test` passes the framework flags explicitly
  so the tests really run. (With full Xcode installed both work.)
- `make test` is `make build-tests` (compile; retried once if the compile
  hits the known intermittent `plugin for module 'TestingMacros' not found`
  error) then `make run-tests` (run the last test build, never compiling;
  fails if no test ran). To hold a shared machine's test lock for the run
  alone: `make build-tests && <take the lock> && make run-tests`.
- `make run-tests TEST_FILTER=<pattern>` runs only the tests whose names
  match the pattern (handed to `swift test --filter`); the filter is read
  from the make command line only, never from the environment. A filtered
  run says so in its output, is not a whole-suite result and still fails
  when no test matched; `make test` always runs the whole suite and stops
  with an error when given a `TEST_FILTER`.
- Clean checkouts build offline with `make` alone — no package
  dependencies, no network.
- Frames are committed *and* regenerable: `scripts/render_frames.swift`
  emits byte-deterministic PNGs, so `make frames` leaves a clean
  `git status` unless the art actually changed.
- History is tagged at phase boundaries (`v0.1.0` scaffold, `v0.2.0` stay
  awake, `v0.3.0` charge limit, `v0.4.0` animation, `v1.0.0` polish, and
  later `v1.0.1` watchdog charging re-enable + MIT license, `v1.1.0`
  menu-stays-open UX fix + hand-drawn sleep icon, `v1.2.0` lid-close ntfy
  alert + hardware-validated sleep pipeline, `v1.3.0` Lock Screen +
  frozen menu redesign, `v1.4.0` session alerts — finish and waiting
  pushes, `v1.4.1` the quieter menu panel, `v1.4.2` hardened alert delivery,
  hook and build, `v1.4.3` the masked ntfy topic field in the settings
  dialog and the Lock Screen button moved into the panel header,
  `v1.4.4` session alerts only after at least 60 seconds of work, no
  false "finished" push while a background subagent or background shell
  is still running, run minutes measured from the start of the episode
  (when the session first became busy), the busy-hook fix for newer macOS
  described below, plus docs and code-comment parity — the topic field's
  AutoFill comment and the Lock Screen button wording, `v1.5.0` the first
  Developer ID signed and notarized release (app and disk image signed and
  notarized by Apple, the disk image stapled, so it opens with no
  Gatekeeper warnings) plus the stabilized ntfy settings dialog,
  `v1.5.1` the "Night Groom" app icon and the hand-drawn 17-frame idle
  grooming animation in the menu bar, plus VoiceOver and first-run
  polish, `v1.5.2` thicker, readable detail lines on the idle cat,
  the honest charge-limit unavailable state on systems whose firmware
  gates the control keys, and privileged-helper error output treated as
  failure, and `v1.6.0` the grouped-cards menu panel with a Settings
  window, quiet press feedback on the panel and Settings buttons, the
  Charge Limit row hidden on Macs whose firmware gates it, and phone
  alerts through iCloud (beta) to the NapCat Alerts iPhone app, a
  TestFlight beta at 0.1.0 (1), with ntfy as the fallback, and `v1.7.0`
  the built-in update check, the keychain-stored ntfy topic with a
  Generate button, the hardened helper and setup scripts, and iPhone-app
  Settings with selectable palettes). Each
  annotated tag carries its release notes (`git tag -n99`); the detailed
  build plan and verification matrix are maintained privately.
- **v1.4.4 ships busy hook version 6 — refresh it.** On newer macOS (seen on
  macOS 27.2.1) the system `plutil` rejects `\u0000` and lone-surrogate JSON
  escapes. The busy hook validates each payload with `plutil` and used to drop
  such payloads whole, which could leave a stale busy marker behind — NapCat
  then kept showing a finished session as running. The hook now maps those
  escapes before validation. Re-run `./scripts/install-claude-busy-hook.sh`
  and start a new Claude Code session; until then NapCat (the menu and
  **Settings › Claude**) reports the installed copy as out of date.

## Security

Please report vulnerabilities privately through GitHub's private
vulnerability reporting, not in a public issue. [SECURITY.md](SECURITY.md)
covers how to report and which versions get fixes. The design rationale is
in [Security model](#security-model) above.

## License and attribution

- **NapCat itself** is licensed under the **MIT License** — see
  [LICENSE](LICENSE).
- **`third_party/smc/`** (not covered by NapCat's MIT license):
  the SMC command-line tool is vendored from
  [hholtmann/smcFanControl](https://github.com/hholtmann/smcFanControl)
  (`smc-command/`, pinned at commit
  `e1bd672bcd2d72eddff9b6da7b9cae38e35c4206`; `smc.c` carries local
  hardening changes, listed at the top of the file and in PROVENANCE.md)
  and is licensed under **GPL-2.0** — see [third_party/smc/LICENSE](third_party/smc/LICENSE)
  and [third_party/smc/PROVENANCE.md](third_party/smc/PROVENANCE.md). The
  `smc` binary is built and installed as a separate standalone program
  invoked via `sudo`; it is not linked into NapCat.
- The cat frames are original artwork drawn for this project.
