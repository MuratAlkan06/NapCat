# NapCat Phone (iOS receiver)

The iPhone half of F3: it shows the alerts NapCat on the Mac sends. A
**device build** reads them from the owner's private iCloud database (the
one the Mac writes) and gets a push for each new one. For remote
approvals it also pairs with the Mac and, while its own switch is on,
lists the permission prompts it finds in that database and lets you
answer them, each answer after Face ID or Touch ID; every dialog stays
answerable in the terminal on the Mac. While its own Replies switch is on,
it also shows when a Claude session on the Mac is waiting and lets you send
it one reply, after Face ID or Touch ID; and Settings can stop remote
control at the Mac. **Simulator builds, previews and tests use fixture
data only.** They never build a CloudKit container, so they still build and
run without code signing. See [Live alerts](#live-alerts-device-builds),
[Live prompts](#live-prompts-device-builds) and
[Live replies](#live-replies-device-builds).

## Requirements

- **Xcode 16 or later** (full Xcode.app, not just the Command Line Tools).
  The project uses Xcode 16 synchronized folders and needs an iOS 18+ SDK.
  It is verified with Xcode 27.2 and the iOS 27.2 simulator runtime.
- An installed iOS simulator runtime. The app's deployment target is iOS 18.0.
- You don't need XcodeGen to build. You only need it to regenerate the
  project after you edit `project.yml` (see below).

The Mac app does not depend on any of this. `make` and `make test` at the
repository root never build `ios/`.

## Build (simulator, unsigned)

Run from the repository root:

```sh
xcodebuild \
  -project ios/NapCatPhone/NapCatPhone.xcodeproj \
  -scheme NapCatPhone \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -derivedDataPath /tmp/NapCatPhone-DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Change the destination `name=` to any installed iPhone simulator. To list
them, run `xcrun simctl list devices available`. The app bundle lands at
`/tmp/NapCatPhone-DerivedData/Build/Products/Debug-iphonesimulator/NapCatPhone.app`.

Unit tests (Swift Testing, hosted in the app) use the same invocation with
`test` in place of `build`.

## Install and launch on a simulator

```sh
xcrun simctl boot 'iPhone 17'        # once; "already booted" is fine
xcrun simctl install booted /tmp/NapCatPhone-DerivedData/Build/Products/Debug-iphonesimulator/NapCatPhone.app
xcrun simctl launch booted com.muratalkan.napcat.phone
```

## Style and fixture states

The style is **Pixel Nap**: cream grounds (warm charcoal in dark mode), ink
borders, square corners, monospaced labels and an 8 pt spacing rhythm. On
the main screen the hard shadow is only under what can be tapped. It comes
in three palettes, which change colors only:
**Night Groom** (the default), **Deep Cream** (deeper cream grounds and a
warmer night) and **Neutral** (plain gray grounds, inks and lines, and a
gray cat in light mode).

The main screen's **header** is one row that stays while the list scrolls:
the app's name, the connection state and the Settings gear. **Connected**
and **Checking…** are a quiet line; every other state stands in a box framed
in its severity's color. Each has its glyph and words. Where the three do
not fit side by side, the state goes under the name. That is decided by
what fits, not by the text size, and the name is never broken. The list
stands below the header, never under it, and a line parts them as soon as
the list has moved.

The **alerts** stand in one block a day, newest first, under **Today**,
**Yesterday** or the date (with its year, where that is another one). Days
follow the iPhone's calendar and time zone and turn at midnight while the
app is open; an alert stamped a little ahead of the iPhone's clock counts as
just now. A row has a glyph, the Mac's sentence, the kind of alert and when
it came: an age today, the time of day under an earlier day. At the
accessibility text sizes these stand under each other over the row's whole
width. No word of the Mac's sentences or of a day's name is broken: where
one would not fit, that text is drawn one or more text sizes smaller. A name
can also break after a hyphen or an underscore. One still too long for a line
wraps, at your text size or, where that is larger, at the third of the five
accessibility sizes, and no hyphen is drawn that is not in it. A number stays
on one line with the word it counts ("12 min in" in one piece), and no line
begins with a dash, unless a name fills the line before it. A date's month
and day stay on one line too, with the year where it fits. VoiceOver reads
the sentence as it came.

While project names are switched on at the Mac, an alert's sentence names its
project between quotation marks, and the record carries the name in a field
of its own. The app takes the project from that field alone, and only when it
is a project label and the sentence holds it between those marks; otherwise
the alert has no project. Nothing on the screen is sorted by it yet.

A session alert's glyph is read from how the Mac's sentence begins, because
the record has no field for it: a flag (finished), a bubble with dots
(Claude is waiting), a bubble with a question mark (Claude is asking), a
Wi-Fi sign (the connection was down), and an envelope for any other
sentence. A test holds these openings to the Mac's own source text. A lid
alert has a bell, and so has the Mac's test message, which it sends as one.
The glyph's color is the lane's.

A **prompt that waits** stands above the alerts on a card in the accent
color, with the tool, the project and its age. A long project name breaks and
wraps as in an alert, but below the accessibility text sizes it is drawn
smaller where that keeps each of its parts on one line. A tool's name too long
for a line at the smallest text size wraps there, and the page stays as wide
as the iPhone.

Under the card stands what the prompt's sheet says of your answer: a
note (**Unverified**, **Unsigned**, **Unsent**, **Unconfirmed**) with the
sheet's own warning or error, or the state (**Confirming**, **Sending**,
**Sent**, **Answered**). A prompt that has ended with your answer left
Unverified, Unsigned, Unsent or Unconfirmed keeps a line of its own: how
the prompt ended, what became of your answer, and when the prompt came.
A line that says your answer may have reached the Mac is a warning. One
that says it was not sent is a warning where you did not confirm it, and
an error where this iPhone could not sign or save it. The line stays
while the app holds the prompt. VoiceOver hears the severity before the
row.

For each state of the **pairing** that Settings' **Status** does not
call **Paired**, a line under the prompts and the replies says so, with
that status's severity: a note where the status is **Not paired**, a
warning in every other case. It has an icon and says what to do next.
Where only pairing again helps, **Unsigned** says so too; where the key
could not be read, it says to answer on your Mac. **Pair with Mac** is in
Settings.

The **cat** is the one in the Mac's menu bar, solid, in one tint. On an
empty list he sits large on a floor line, with the message under him. On a
list he sits, 58 pt tall, on the top edge of the first card or block,
whichever it is. While the app is still checking an empty list, the
sentence stands alone, where the good outcome's will: he comes with the
answer, and nothing jumps. While all is well he grooms once (one turn of the
menu bar's own loop, about 8 s) and sits down again; then nothing runs.
While a prompt waits, or in any state that is not well, he only sits, as he
does under Reduce Motion. VoiceOver never meets him.

Launch arguments choose what the screen shows. They are read from the
`UserDefaults` argument domain, and unknown values fall back to the default.
A recognised `-NapCatFixture` value also forces fixtures on a device build;
`-NapCatConnection` applies to fixtures only (a live pill is probed).

| Argument | Values | Default |
|---|---|---|
| `-NapCatFixture` | `populated`, `empty` | `populated` |
| `-NapCatConnection` | `connected`, `iCloudUnavailable`, `notificationsOff`, `pushNotSetUp` | `connected` |
| `-palette` | `nightGroom`, `deepCream`, `neutral` | the stored choice |
| `-NapCatScreen` | `receiver`, `settings` | `receiver` |
| `-NapCatRequest` | `pending`, `expired`, `withdrawn`, `unpaired`, `changed` | none |
| `-NapCatPairing` | `scan`, `camera`, `cameraOff`, `code`, `stray`, `taken`, `noCamera` | none |
| `-NapCatReply` | `shown`, `cut`, `suppressed`, `otherVersion`, `longLife`, `badSignature`, `badLabel`, `badContext`, `pastExpiry`, `delivered`, `unconfirmed`, `notDelivered`, `answeredAtMac`, `expired`, `refused`, `withdrawn`, `saveUnconfirmed` | none |

The chosen palette is kept in the app's defaults under the key `palette`.
Passing `-palette` picks one for that launch only and leaves the stored
choice alone. `-NapCatScreen settings` opens the launch on Settings (for
screenshots). Neither forces fixtures on a device build.

`-NapCatRequest` opens the launch on a fixture permission prompt (remote
approvals, slice S3) in that state, answered in memory and signed by a
software fixture key: nothing leaves the phone. Allow and Deny each ask for
Face ID or Touch ID (slice S-PAIR-B: every answer is signed); with none
enrolled neither is offered. `unpaired` shows a pending prompt on a phone
with no paired key (no answer is offered), and `changed` one whose
biometrics changed since it paired. It leaves the alert list's source alone.
In a launch without it, the main screen's pairing line is about this
device's own key.

`-NapCatPairing` opens the launch on the pairing screen (slice S-PAIR-B)
over a fixture ceremony: a software key in memory, a fixture writer and a
fixture camera (the simulator has no camera, so the viewfinder is drawn
empty). `scan`, `camera` and `cameraOff` wait for a scan with the camera
allowed, not yet asked, or off; `code` scans the fixture code at launch
(the simulator's Face ID asks, then the screen shows this iPhone's code to
compare); `stray` scans a code that is not NapCat's; `taken` scans the
fixture code when a response for it is saved already; `noCamera` opens
on the ending a camera that couldn't scan leaves (the scanner wouldn't
start, or stopped mid-scan): its line and **Scan Again**. Outside the
fixtures, the pairing screen opens from Settings › Pairing › **Pair with
Mac** (slice S-PAIR-C1.6), and its code comes from the camera alone.

`-NapCatReply` opens the launch on the reply screen (replies, #362) and
nothing else, over a fixture board: one offer signed by a software Mac key
made at launch, a software key in memory, a fixture writer and the real
Face ID; nothing leaves the phone. `shown`, `cut` and `suppressed` show an
offer that takes a reply; `otherVersion`, `longLife`, `badSignature`,
`badLabel` and `badContext` an offer the phone does not draw (the screen
stays empty); `pastExpiry` an offer whose time has run out, as its ended
card; `answeredAtMac`, `expired`, `refused` and
`withdrawn` an offer with that status; `delivered`, `unconfirmed` and
`notDelivered` an offer whose status, naming the reply sent, arrives on a
pull once a reply is sent; `saveUnconfirmed` an offer whose saves iCloud
never confirms. It is not combined with `-NapCatRequest` or
`-NapCatPairing`. A live launch opens the replies from the main screen
instead (see [Live replies](#live-replies-device-builds)). Its words are
stand-ins.

A live launch's first pill, **Checking…**, is not a launch value (no
probe answers it). The SwiftUI preview "Checking" shows it. Nor is a failed
fetch; the previews "Couldn't check, …" show it. With
`-NapCatConnection iCloudUnavailable` a fixture list reads as not checked,
exactly as a live one would: the populated set shows the stale line and the
empty set says iCloud is unavailable.

```sh
xcrun simctl launch booted com.muratalkan.napcat.phone \
  -NapCatFixture empty -NapCatConnection notificationsOff
xcrun simctl ui booted appearance dark      # or light; relaunch to compare
xcrun simctl io booted screenshot shot.png  # wait ~3 s after launch first
```

The 3 s wait covers the launch. The cat grooms for about 8 s; wait 10 s for
a picture of him sitting.

Every style decision lives in `NapCatPhone/Theme/`. `Theme.swift` defines
the token set: colors, type, surfaces and spacing, the icon variant, the
cat's sizes and an arriving row's curve. `PixelNapTheme.swift`
holds the one style, Pixel Nap, and takes its colors from a palette.
`Palette.swift` holds the palettes: each is a set of color tokens (an sRGB
value and alpha for light and for dark mode) and nothing else. The views
read only the `theme` environment value, so a color change is an edit to
`Palette.swift`.

The fixtures are synthetic. Each alert carries the wire record's body, lane
and firedAt and names no project, and each body is written word for word as
the Mac generates it. No topic, server, host or user name appears anywhere.

## Settings

The gear in the main screen's header opens Settings
(`NapCatPhone/Settings/`) as a sheet; **Done** or a swipe down closes it.
It is one standard grouped form in the current palette, each section on one
of the main screen's bordered blocks (`blockRow`):

- **Notifications**: whether this iPhone may buzz (**On**, **Off** or
  **Checking…**), and a button to this app's page in the system's
  notification settings. It shares its words and that button with the main
  screen's permission row.
- **Pairing** (slice S-PAIR-C1.6): **Status** says whether this iPhone
  keeps a pairing key; it can't tell whether your Mac still accepts it.
  **Pair with Mac** opens the pairing
  screen over Settings, a new pairing each time, only when you tap it. On
  your Mac, choose **Pair iPhone…** (a Mac never paired) or **Pair a New
  iPhone…** (a Mac already paired) in NapCat's Settings › Claude, then scan
  the code it shows and confirm with Face ID or Touch ID (the footer names
  the one this iPhone has). A launch with a request fixture has no row.
- **Remote approvals** (shown with Pairing): **Prompts on This iPhone**,
  this iPhone's own switch, off by default and kept across launches. It can
  be set only on a paired iPhone; on an unpaired one it shows off and its
  footer says to pair first. It tells the Mac nothing: off pauses this
  iPhone only (see [Live prompts](#live-prompts-device-builds)).
- **Replies** (shown with Pairing, #368): **Replies on This iPhone**, this
  iPhone's own Replies switch, off by default, kept across launches, and
  set only on a paired iPhone, as the switch above. It tells the Mac
  nothing (see [Live replies](#live-replies-device-builds)).
- **Remote control** (#368): **Stop Remote Control**, shown whenever the
  launch can reach iCloud, paired or not. After a confirmation, and with
  no Face ID, it writes the stop record that stops remote control at the
  Mac until you turn it back on there. Once the stop saved, or may have,
  both switches above go off. Its footer says what the last stop came to.
- **Appearance**: the palette, each with a small sample of its ground, card
  and accent (VoiceOver reads the names alone). It changes colors only,
  applies at once (the form included), and is kept across launches.
- **About**: the version and build, read from the app's Info.plist, and a
  link to the [project site](https://muratalkan06.github.io/NapCat/).

Settings works only on what it is handed and on the Info.plist. It makes no
iCloud or network calls of its own, and a test scans its source to keep it
that way; the pairing it opens writes its one record to iCloud through the
live pairing it is handed, and the switch it sets is handed on to the
inbox, which does the reading.

## The sheets

Settings, a permission prompt, pairing and Replies are full-height sheets
with one title style, and their section names are the main screen's.

- A button's words are at the body's size and centered, also when they wrap;
  at the accessibility text sizes the glyph has a line of its own, and no
  word is broken at any of the 12 text sizes. Allow and Deny are always of
  one height.
- The line that says how a request, a pairing, a reply or a stop stands or
  ended is in the ink at the body's size, and so is the reason a prompt can't
  be answered here. Its glyph tells a good end from any other: the accent for
  Sent, Paired and Delivered, the warning's or the error's color for the rest
  that have one.
- An outcome VoiceOver is told also plays one haptic: a success for Sent,
  Paired, Delivered and a stop that was saved; a warning for a line drawn as
  one, such as an answer iCloud did not confirm or a draft that was not
  sent; an error for one drawn as an error, such as a reply that was not
  signed or not saved. A note (Expired, Withdrawn, Cancelled, Answered at
  the Mac, Ended, an offer's time that ran out) plays none. A sheet that
  opens on something finished plays none, and neither does a row or a press.
- The main screen shows one sheet at a time. A tapped notification opens
  its prompt, or the replies, only while no sheet is open, and otherwise
  leaves the open one as it is. An open prompt, and the replies, say how
  many other prompts wait, by their number alone.
- A prompt's sheet closes when the app goes to the background, for
  example to the Home screen, to another app or when the iPhone locks.
  Settings, pairing and the replies stay open, and so does a prompt's
  sheet while the app is only inactive. The prompt stays under Waiting
  while it waits and opens again as it stands: an answer being saved goes
  on to its end, and the main screen keeps what it says of an answer.
- On a prompt the notes and the state stand below Allow and Deny, so both
  keep their place while the sheet is open, at every text size. An answer
  takes a touch only if the touch began on it, and only once it has stood
  still, on offer for that prompt, for a short time. Send on a reply card
  does the same, for its own card and draft, and so does Codes Match, for
  the code shown. While a reply is being
  typed Send is off; once the keyboard has gone it is on again, and its
  time starts anew.
- While an answer is under way the prompt sheet's title says Confirming or
  Sending. While a line under the answers says why one did not go out, or
  that it may have, the title says that line's first word with its glyph.
  Whatever it says, the title keeps one frame, so nothing moves. VoiceOver
  is told that line as it comes, with its haptic.
- While a reply is typed, the field stays over the keyboard together with
  the preview of exactly what is sent and the line that says whether it can
  be, where the three fit. Done over the keyboard puts the keyboard away and
  does nothing else; only Send sends.
- A reply's preview has its header only while there is a draft, and Send is
  on only while both are drawn. In the last minute in which a reply can be
  sent, a warning under Send says so.

## Live alerts (device builds)

Where the list comes from is one seam, `AlertSource`. `FixtureAlertSource`
serves fixtures. `CloudKitAlertSource` (`NapCatPhone/Live/`, the app's only
CloudKit file) serves the real thing. A launch goes live only when it is a
device build and no `-NapCatFixture` argument was passed. Simulator builds
are always fixture builds: an unentitled CloudKit container traps instead of
returning an error, and the simulator only reaches CloudKit's Development
environment anyway.

A live launch:

1. Asks once for notification permission (alerts and sound) and registers
   for remote notifications. Until the first account check answers, the
   pill reads **Checking…**, and until the first fetch answers an empty
   list reads **Checking for alerts…**. "No alerts. Your Mac hasn't needed
   you." appears only once a fetch has come back empty.
2. Checks the iCloud account. No usable account shows **iCloud unavailable**
   (and, with nothing listed, "iCloud unavailable. Alerts can't arrive
   without it."; with rows listed, they stay under one note: "Stale —
   iCloud unavailable, so new alerts can't arrive").
3. Makes sure the one push subscription exists. It fetches the subscription
   by its fixed ID (`AlertWire.subscriptionID`) and creates it only when the
   server has none. A refusal is logged and retried on the next foreground
   or pull to refresh. Until the subscription is confirmed, the pill reads
   **Connected — no push**: alerts still load whenever the app opens, but
   none is pushed. A card says so, below the prompts and the replies that
   wait: "Your iPhone may not buzz. NapCat tries again whenever you open the
   app or pull down."
   (**Notifications off** takes precedence, because the owner can fix that in
   Settings.)
4. Fetches the newest `Alert` records (newest first, up to 50). It does this
   again on every return to the foreground, on every push, and when you
   pull the list down. A pull runs the whole pass (the account check, the
   subscription retry while it is unconfirmed, the fetch), and its spinner
   stays up until a pass begun after the pull has finished. A push also
   names the record it announces, and that record is fetched directly by ID,
   because the query's index can lag a record created moments ago. A push
   that names no usable record relies on the query alone. Rows are keyed
   by the record name the Mac wrote, so a record seen twice is one row.
   Records with a missing or unknown field are skipped, but for `project`,
   which is optional: a record without it, or with one that is not a project
   label, is an alert without a project. A fetch that fails
   keeps the list and says so: with rows listed, one line under the header
   reads "Stale — couldn't check for new alerts just now"; with none,
   the empty state reads "Couldn't check for alerts just now. Pull down to
   check again." The next fetch that answers clears it. Wherever the screen
   says it couldn't get alerts (that hero, the iCloud one, or a stale
   note), VoiceOver and Switch Control also offer a **Check again** action
   that runs the same pass as a pull. The list keeps at
   most 50 rows; a full list ends with "Capped — the list keeps the latest
   50 alerts" (it says the rule; it can't know whether older ones exist).

The notification itself is rendered by iOS from the subscription: title
"NapCat", the record's body as the text, default sound. The app schedules no
notification of its own. A push that arrives while the app is open still
shows its banner and plays its sound, and its row comes into the list on
the entrance curve (under Reduce Motion it is simply there). The app
declares no background modes, so it is
never woken in the background. Whatever arrived while it was closed is
fetched when it opens.

Logs (codes and counts only) are the iPhone's own, not the Mac's: open
Console.app on the Mac, select the iPhone under Devices, and search for
subsystem `com.muratalkan.napcat.phone`. A plain `log stream` on the Mac
never shows them. For a simulator run, read the simulator's log instead:
`xcrun simctl spawn booted log stream --predicate 'subsystem == "com.muratalkan.napcat.phone"'`.

### Entitlements and the CloudKit environment

`project.yml` generates `NapCatPhone.entitlements` with CloudKit (container
`iCloud.com.muratalkan.napcat`), `aps-environment` (development; an App Store
or TestFlight export rewrites it) and
`com.apple.developer.icloud-container-environment`. That last one is set from
the build setting `NAPCAT_CLOUDKIT_ENVIRONMENT`, which defaults to
**Production**, where the Mac writes. Override it for one build like this:

```sh
xcodebuild … NAPCAT_CLOUDKIT_ENVIRONMENT=Development
```

Apple documents that a subscription is created in Development first and then
promoted with a schema deploy. Creating one directly in Production fails, and
the F3 spike's Mac run hit exactly that refusal (CloudKit error 12). If the
device run shows `push subscription not created (code 12)`, do this:

1. Run one Development build so the subscription is created there.
2. Deploy the schema to Production in the CloudKit Console.
3. Run the Production build again.

Which environment a dev-signed build actually reaches is recorded in #94
once the device run measures it.

## Live prompts (device builds)

A device build does this only while **Prompts on This iPhone** is on and
the iPhone is paired:

1. Makes sure the prompt push subscription exists: looked up by its fixed
   ID (`ApprovalWire.promptSubscriptionID`) before the launch's first read,
   created only when missing, and tried again at the next read if that
   failed.
2. Reads one snapshot of the approvals zone, asking for the prompt record's
   six fields only, at launch, on every return to the foreground, as
   **Prompts on This iPhone** is turned on, on a pull to refresh, as
   Settings or the launch's pairing sheet closes, and on a prompt push that
   reaches the open app or is tapped; never on a timer. A prompt record is
   read strictly, and any other record is dropped after its type is
   checked. A failed read changes nothing.
3. Lists the prompts under **Waiting** (tool, project and age). Under a row
   stands what its sheet says of your answer. A row, or a prompt push tapped
   while no sheet is open, opens the prompt: the tool, the project and the
   command, with Allow and Deny.
4. Sends an answer only after Face ID or Touch ID asked for that one
   answer, only while the prompt is in its window and not withdrawn, and
   signed by the paired key. It is saved once, create-only, as the
   prompt's one decision record. Once the app has entered the background,
   a match that arrives sends nothing, and the answer ends Unverified. The
   dialog on the Mac stays open, and you can answer it in the terminal
   instead.

The prompt push says "A permission prompt is waiting." under
the title "NapCat", with the default sound: nothing of the prompt but its
record's ID, which opens it, and no action. Switching **Prompts on This
iPhone** off empties the list; it deletes the subscription only if the
switch took effect earlier in the same launch, and if that fails it tries
again on each return to the foreground, pull to refresh, close of Settings
or the launch's pairing sheet, or prompt push while the app stays open. A
deletion still owed when the app quits is not retried by a later launch, so
that subscription stays and its pushes still come. Nothing tells the Mac.
What the live database runs for this path is listed in
[design/remote-approvals.md](../../design/remote-approvals.md), "The
phone's prompt path".

The prompt screen draws a Bash prompt's command in a field of its own,
decoded from the record's copy with the reader the Mac's gate uses: the
whole command, each space and line break drawn as a mark, never shortened.
A timeout, or a run in the background, is said under it in fixed words. A
record the app cannot read this way (another tool, a member the gate does
not send, a command holding anything but printable ASCII and line feeds) is
not listed and takes no answer; its dialog stays answerable on the Mac.

## Live replies (device builds)

With **Replies on This iPhone** on, on a paired iPhone (#368), the live
reply board:

1. Makes sure the offer push subscription exists, as the prompt one: looked
   up by its fixed ID (`ReplyWire.offerSubscriptionID`) and created only
   when missing.
2. Reads one snapshot of the approvals zone, asking for the offer's and
   the status's fields only, at launch, on every return to the foreground,
   on a pull to refresh, as the switch changes, as Settings closes, after
   a pairing is committed or removed in the app, and on an offer push;
   never on a timer. Each record is read
   strictly as an offer or a status, and any other record is dropped. A
   failed read changes nothing.
3. Holds an offer only if the Mac's signature verifies as it arrives,
   against the Mac key this iPhone's pairing pins; at most 24 at once, each
   gone ten minutes after its end.
4. Shows a **Replies** card on the main screen while it has something to
   show. The card, or an offer push tapped while no sheet is open, opens
   the replies: each offer's project label, its age and the end of
   Claude's last message, drawn as plain text, exactly as it arrived
   (nothing in it is a link or can be opened), with a field for one reply.
5. Sends a reply only after Face ID or Touch ID asked for that one reply,
   signed by the paired key, and saved once, create-only. Once the app has
   entered the background, a match that arrives sends nothing, and the
   draft stays. A status the Mac signs says what became of the offer.
6. Keeps the card of an offer that has ended for ten minutes, without its
   message, its draft or Send. Until a status arrives the card says that
   the offer's time ran out on this iPhone. Where a draft was typed, no
   send is under way, this iPhone holds no reply sent for the offer and no
   status names one, a card that can take no reply any more says that the
   draft was not sent and is not kept.

The offer push says "A session is waiting for your reply." under the title
"NapCat", with the default sound: nothing of the offer, and no action.
Switching Replies off empties the board, and an offer subscription this
launch made is removed, as the prompt switch removes its own. Nothing tells
the Mac. What the live database runs for this path is listed in
[design/remote-approvals.md](../../design/remote-approvals.md), "Replies on
the iPhone, live".

## How the project is put together

- `project.yml` is the [XcodeGen](https://github.com/yonaskolb/XcodeGen)
  spec and the source of truth. `NapCatPhone.xcodeproj` is generated from it
  and committed, so the app builds with Xcode alone. Don't hand-edit the
  `.xcodeproj`. After you change `project.yml`, run `xcodegen generate` in
  this directory and commit both. The local-package entry in the project is
  labelled with the name of the checkout's directory, so regenerate from a
  checkout named `NapCat` to keep that label unchanged.
- `NapCatPhone.entitlements` is written by `xcodegen generate` from
  `project.yml` too. Commit it with the project, and never edit it by hand.
  The app's Info.plist is generated from build settings (the
  `INFOPLIST_KEY_…` entries in `project.yml`), merged with the source tree's
  `Info.plist`, which holds the launch screen's ground alone (no build
  setting can name it). That color, `LaunchGround` in the asset catalog, is
  the default palette's ground in light and dark mode; a test holds the two
  alike. The built Info.plist declares `ITSAppUsesNonExemptEncryption` as
  NO, because the app's only encryption is the system's HTTPS and CloudKit
  transport.
  The pairing and the signed answers use cryptography to authenticate
  only: a P-256 signature from the Secure Enclave, a SHA-256 digest and an
  HMAC-SHA256 tag. None of them encrypts anything, so the answer stays NO.
- `NapCatPhone/PrivacyInfo.xcprivacy` is the app's privacy manifest: no
  tracking, no collected data, and the one required-reason API the app
  uses, `UserDefaults` (reason CA92.1: it reads its own launch arguments
  and keeps the chosen palette, the Remote approvals switch and the
  Replies switch).
  A test scans the app's code and NapCatWire for every required-reason API
  category and fails if the manifest declares more or fewer than it finds.
- Versions: the app has its own version line, independent of the Mac app.
  `MARKETING_VERSION` starts at 0.1.0, and `CURRENT_PROJECT_VERSION` (the
  build number) goes up by 1 for every TestFlight upload. TestFlight builds
  get no `vX.Y.Z` tag.
- `NapCatPhone/` and `NapCatPhoneTests/` are synchronized folders. You can
  add or remove Swift files there without regenerating the project.
- The repository root is a **local Swift package** dependency. The app links
  only its `NapCatWire` product, the shared wire contract (record type, field
  keys, lanes). Nothing else from the Mac package is built for iOS. There is
  no second `Package.swift`.
- The cat comes from the repository's own committed drawings, referenced in
  place rather than copied: `art/idle/`, the folder `make frames` renders
  the Mac's menu bar frames from. It is bundled whole, as it is, so a
  drawing changed there is the phone's with the next build. A test compares
  the app's drawings with the folder's, byte for byte.
- The app icon, `NapCatPhone/Assets.xcassets/AppIcon.appiconset/AppIcon.png`,
  is committed and regenerated byte for byte by `make iosicon`.
