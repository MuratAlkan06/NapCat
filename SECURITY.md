# Security Policy

## Supported versions

Only the latest tagged release receives security fixes. There are no
backports.

| Version                          | Supported |
|----------------------------------|-----------|
| The latest tagged release        | Yes       |
| Anything older                   | No        |

If you are on an older tag, update to the latest one and re-run
`sudo ./scripts/setup.sh`. It is idempotent, so the installed sudoers
entries and helper end up matching the version you are running.

## Reporting a vulnerability

Report it privately through GitHub's **private vulnerability reporting**:
open this repository's **Security** tab and click **Report a vulnerability**
(direct link: <https://github.com/MuratAlkan06/NapCat/security/advisories/new>).
Please do not open a public issue, pull request, or discussion for a suspected
vulnerability.

A useful report includes the NapCat tag or commit, your macOS version and Mac
model (Apple Silicon or Intel), steps to reproduce, and the impact you
observed. **Never include your ntfy topic.** It is a credential, so redact it
from logs, screenshots, and command lines before attaching them.

Please allow reasonable time for a fix before any public disclosure. The
discussion and the eventual advisory happen in the private report thread.

## Security model in brief

NapCat itself always runs unprivileged, as your user, and never asks for,
stores, or uses your password. Its only privileged operations are toggling
`pmset disablesleep` and pausing or resuming battery charging through two SMC
keys. Both go through `sudo -n` with a fixed set of NOPASSWD sudoers entries,
each an exact, argument-complete command string with no wildcards. Those
entries are installed only by `scripts/setup.sh`, a short script you read and
run yourself; the app never installs or changes them. They point at a
root-owned helper outside the app bundle (`/usr/local/napcat/smc`), so the
helper cannot be swapped without already being root. sudo matches an entry's
arguments as one space-joined string, which is why the entries are never
widened with wildcards. The optional lid-close and session alerts share an
ntfy topic that is a bearer credential: anyone who knows it can read and post
to the feed. It is stored as one generic-password item in your login keychain
(service `com.muratalkan.napcat`, account `ntfy-topic`) and is never synced
through iCloud Keychain. An older NapCat kept it in its user defaults
(`com.muratalkan.napcat`); the first launch of a keychain-era build moves it
across and deletes the plaintext copy only after the keychain copy reads back
identical, keeping it (and retrying at the next launch) if that fails. Once the
keychain accepts a topic you save or clear in NapCat, a plaintext copy still in
its user defaults is deleted too, so the next launch does not move it back over
your choice. NapCat moves and deletes only the copy in its own user defaults;
any other copy of the old key is never moved into the keychain or deleted, and
your saved topic stays. NapCat reads the item once at startup and keeps the
topic in memory. It is never written to the log or shown in the menu (the
settings dialog masks it unless you tick Show), and `scripts/uninstall.sh`
deletes the keychain item and the user defaults without printing either. The
full rationale and the honest trade-offs are in the README's [Security
model](README.md#security-model) section.

The optional Claude busy hook (`scripts/claude-busy-hook.sh`) runs as you,
makes no network request, and writes only inside its own folder,
`~/Library/Application Support/NapCat/claude-busy/`, which it creates, with
its parent folders, if missing. Claude Code passes it each event's details,
which can include text such as your prompt, Claude's final message, or the
command lines of background tasks; the hook keeps them in a private
temporary file there while it runs and deletes the file before it exits (a
run that was killed can leave one behind; the next run more than a minute
later deletes it, but not while detection is paused). Since hook version 8,
when a turn ends while background work is still running, the hook looks at
the last 400 bytes of Claude's final message, on the Mac, to judge whether
the turn ended with a question. It keeps none of the text and logs one word
for it in that folder's `hook.log`. Since hook version 9 it is also
registered, with the matcher `AskUserQuestion`, for the `PreToolUse` and
`PostToolUse` events of Claude Code's tool for asking you a question: those
details carry the question, its options and your answer, which the hook
copies to the same temporary file and deletes with it. Of those details it
reads the event name, the session id and `background_tasks`, as it does for
every event, and the tool's name; it records in the busy marker only that a
question is open. Since hook version 11, and only while project names in
alerts are switched on, it also reads the session's folder when you send a
prompt and keeps the last part of the folder's name, not the path, in a file
of its own beside the marker. It deletes that file when the session ends, on
its first run after 12 hours without a prompt in the session and, once the
switch is off, on its next run (not while detection is paused); the name is
never logged. Every path through the hook ends in exit 0 and it prints
nothing, so it does not block or change the question. It runs before the
question is shown and normally takes well under a second; the registration's
5-second timeout bounds it, and a hook that times out does not block the tool
call. If the matcher is left off, the hook runs before and after every tool
call: it still prints nothing, and for any other tool it changes nothing but
adds a line to `hook.log`. Before it reads anything, the hook reads the last
256 bytes of its own file, looks at the last non-blank line there and does
nothing unless that line is the final `exit 0` (spaces, tabs and blank lines
after it are allowed), so a copy that was cut short runs nothing beyond that
check and writes nothing. The installer checks a new copy the same way, and
with `bash -n`, before it replaces the installed one. A copy cut short inside
its very first line of code can still end with a blocking status until the
hook is reinstalled; the installer never installs such a copy. The README's
[Claude busy detection](README.md#claude-busy-detection-track-b--optional-read-only)
section has the details.

## Remote approvals: what is sent

Remote approvals (a preview, off by default) send a Claude Code permission
prompt to the paired iPhone only while the switch is on, an iPhone is
paired and the build can reach iCloud (a build signed for iCloud; a plain
`make` build cannot). NapCat reads those three facts as each prompt opens,
the switch first and again last; any of them missing, or one that cannot
be read, keeps the prompt on the Mac. A read of the paired key that the
keychain has not answered within two seconds counts as one that cannot be
read. A switch-on stored before an answer could reach a dialog is not
carried over: after that update the switch stays off until you switch it
on. Only a Bash prompt whose whole command is one of a
short list of build, test and status commands is sent; NapCat's safety
gate keeps every other prompt on the Mac, and so does a prompt it cannot
read. A sent prompt is one record in your own private iCloud database, in
a zone of its own, named by a random ID. It holds six fields: the tool's
name, NapCat's own copy of the command and the project label (empty in
this version), each encrypted; and, not encrypted, when it was sent, when
its window ends and the record format's version number. Switching off,
the session's end, the window's end and the next launch each ask iCloud
to delete it. An answer from the iPhone is one record in the same zone,
named after its prompt. It holds the prompt's ID, the answer and the
paired key's signature, each encrypted; and, not encrypted, when it was
answered and the record format's version number. NapCat counts it only
when the paired key's signature verifies over NapCat's own copy of the
prompt, inside the prompt's window. The channel server passes an answer
back to Claude Code only
for a listed command it marked itself (see "The channel server's answers"
below); every other dialog is answered in the terminal.

A stop record in the same zone (Stop remote control) keeps Remote approvals
off on the Mac. NapCat reads it before each prompt it sends and with each
read of answers, by its one name: while it is there, or while it is not
read as gone within three seconds, nothing is sent and no answer counts.
Once found, NapCat switches Remote approvals off and keeps one flag in its
own preferences, `remoteControlStopped`, read back before it acts; any
value of that flag but a false one keeps Remote approvals off. A found stop
switches Replies off in the same write. It stays in force until you switch
Remote approvals or Replies back on at the Mac; the Mac then removes the
stop and confirms it is gone, and both stay off if it cannot. Each of the
two switches comes back only when you switch that one on at the Mac.

## Replies

Replies (a preview, off by default) are turned on only by the Replies switch
in NapCat's Settings on this Mac. The stored switch counts only when
NapCat's own preferences hold it as on. While Replies are on, an iPhone is
paired and the build can reach iCloud, NapCat listens on this Mac at a
socket of its own, in a folder only your user can enter, and checks that
each peer runs as you before it reads a byte. An empty file beside it,
`napcat-reply-armed`, tells a session that Replies are on; NapCat never
reads it, and removes it with every off and at launch.

Switching Replies off, Unpair, a new pairing, a stop found from the iPhone
and quitting NapCat each end every open reply, close every session's link and
remove the socket. Unpair does so before the pairing's key is touched, and a
new pairing before its key is stored. When a session reports a reply it
could not confirm, reports one as a command, or sends no word after one,
NapCat turns Replies off on this Mac until they are turned on here, and the
menu and Settings › Claude say so. To say so after it quits and opens again,
NapCat keeps one of three fixed codes in its own preferences: which line to
show, and nothing of a session or a reply. When NapCat opens and finds that
code, Replies start off and stay off until they are turned on here. Turning
Replies on here removes it. A pairing, a stop or a stored switch that cannot
be read as it should be keeps Replies off or not listening. An offer or a
status that NapCat cannot sign is not written.

While Replies are on, NapCat gives you a chance to reply from the iPhone
each time a session reports that it is idle after finishing a turn. An offer
that could not be made or saved is tried again while that report stands; no
try begins, and no offer is made, later than ten minutes after the report,
and none after the Mac has slept since it. Every try reads the stop record
first and makes a new offer with its own random ID, times and signature.
Each offer is one record in your own private iCloud database, in Remote
approvals' zone, named by a random ID and signed by the Mac's pairing key.
It holds the project label the session states, the end of Claude's last
message, whether that end was cut, a digest of the pairing and the
signature, each encrypted; and, not encrypted, its kind, when it was made,
when it ends (within ten minutes) and the record format's version number.
The label and the end of the message are the session's own statements, shown
as received. NapCat reads the stop record before every offer: while it is
there, or while it is not read as gone, no offer is made. A stop found ends
every open reply.

A reply from the iPhone is one record in the same zone, named after its
offer. It holds its kind, its text and the paired key's signature, each
encrypted; and, not encrypted, when it was sent and the record format's
version number. While an offer is open, NapCat asks for its reply by that
name alone, together with the stop record, and hands no reply on unless that
same answer says the stop record is gone. A reply counts only when its
record has exactly the expected type, zone, name and fields, its text passes
the reply rules, and the paired key's signature verifies over a message
NapCat builds itself: from its own pairing, that offer's ID, a digest of the
text it received, the reply's time and a digest of what that offer showed.
NapCat hands the text to the link that offer was made for and to no other,
once, after that link has answered that it is ready, and reads the Replies
switch again right before. An offer takes one reply. NapCat deletes each
reply it has read, whatever became of it. Anything else delivers nothing.

Each offer gets at most one status, its outcome, as one more signed record.
It holds the outcome, a digest of the pairing, a digest of the reply where
one was taken, and the signature, each encrypted; and, not encrypted, its
time and the record format's version number. When Replies are switched off or
stopped on this Mac, NapCat starts no further write to a session. NapCat
starts no status write after an Unpair or a replaced pairing.

While a reply offer is open, the end of Claude's last message, as it was
written, and your reply are stored in your private iCloud database until
NapCat deletes them, normally when the offer ends. With Advanced Data
Protection off, Apple can read them; NapCat recommends turning it on. The
project label a session states is stored with its offer in the same way, can
be read by Apple on the same condition, and is deleted with it.

NapCat deletes these records by the names of its own offers alone. It stores
those names in its own preferences before it saves an offer, and forgets
them only once the last deletion of that offer's records is confirmed. An
offer and any reply to it are deleted normally when the offer ends, and all
of an offer's records once more ten minutes after the time it was to end. At
launch, whatever the switch says, NapCat deletes the records of every name a
past run left, and once more twenty minutes later or at the next launch.

## The paired iPhone key

Remote approvals (a preview, off by default) pair one iPhone with the Mac.
The Mac keeps the pairing as one generic-password item in the
data-protection keychain, in NapCat's own access group: service
`com.muratalkan.napcat`, account `paired-iphone-v2`, labelled **NapCat
paired iPhone key v2**. The item holds the phone's P-256 **public** key,
the Mac's own pairing key (its public half, and the encrypted block of its
private half that the Secure Enclave hands back, which only this Mac's
Secure Enclave can use), the short code both devices showed, and when
they were paired, as text. It is available once the Mac has been unlocked
after it starts, on this Mac only, and never synchronized: iCloud Keychain
never carries it off this Mac. That keychain needs NapCat's signed release
build; any other build cannot save a pairing.

The Mac's pairing key is made in the Secure Enclave as a pairing begins,
for signing alone, with no prompt, one key per pairing. Before the code is
shown, NapCat checks that the new key signs; a Mac that cannot make such a
key cannot pair. Besides that local check, the key signs only NapCat's reply
offers and their statuses, which NapCat writes to your private iCloud
database (see [Replies](#replies)). A pairing made by an earlier version is
not this item: after updating, pair the iPhone again.

A read of the paired iPhone's key waits at most two seconds for the
keychain, and one such read is made at a time. A read the keychain has not
answered by then counts as unreadable: the prompt stays on the Mac, an
answer signed by that key is not verified, and a reply offer or its status
is not signed. Its late answer is discarded; the next read asks the keychain
again. Settings › Claude and the menu read the key the same way.

The phone's key in it is not a secret, but it is what the Mac would trust a
signed answer by, so its integrity matters: NapCat writes the item only when
you confirm, on the Mac, that both devices show the same code, and a new
pairing replaces it in one write. **Unpair…** in Settings › Claude turns Replies and Remote approvals off
first, then removes the pairing's live marker, records the Unpair and asks
the keychain to delete the item. If
the keychain refuses, the item stays and NapCat logs
`pairing.unpairFailed`; Settings › Claude says the key could not be removed
and offers **Try Again**, and the menu shows a warning too, until a deletion
or a new pairing goes through. While the record names the stored item,
across relaunches too, NapCat counts no pairing and verifies no answer
signed by that key. The record is kept twice, each copy a digest of the
stored item and no secret: a file in
`~/Library/Application Support/NapCat/approvals/` and a value in NapCat's
own preferences. Either copy alone is enough. A copy the Mac refused to
write is tried again while NapCat runs and as it quits; the running NapCat
refuses the key from before the first write, and until the Mac accepts the
marker's removal or the write of the record's file, Settings › Claude says
the Unpair is not saved yet and NapCat logs `pairing.unpairUnrecorded`.
It fails closed: a copy NapCat
cannot read holds whatever key is stored. **Try Again** deletes only while
the record holds the stored item. A stored item
NapCat cannot read has its own warning in Settings › Claude, and
**Unpair…** removes it.
Unpair before you remove NapCat: **Unpair…** removes the item.
`scripts/uninstall.sh` removes an earlier version's item (account
`paired-iphone-key`, in your login keychain), as you and without printing
it. Treat the pairing as trustworthy as your user account, no more.

NapCat counts the stored key as a pairing only while a live marker names
it: a small file in `~/Library/Application Support/NapCat/approvals/` that
holds a digest of the stored item and no secret, written when you confirm
the codes, after the key is stored and read back. With no marker, a marker
NapCat cannot read, or one that names another item, NapCat counts no
pairing, sends no prompt and verifies no answer: it fails closed. A key
stored by an earlier version has no marker, so it counts as no pairing
until you pair again; Settings › Claude says so.

While a pairing is under way, the iPhone's reply travels as one record in
your iCloud private database, every field but the format version
encrypted, and the Mac asks iCloud to delete it when the pairing ends. A
deletion that did not go through is tried again at each later launch,
until it does or a new pairing starts; a reply the iPhone saves after the
Mac's pairing has ended can stay in your iCloud (a retry at a later launch
can remove it). The pairing code on the Mac's screen never leaves it: the
record is named after a hash of that code, which is how the Mac finds it,
and it carries only a proof that the phone saw the code. Pair in private
while the code is up.

## The channel server's answers

Remote approvals (a preview, off by default) use a small channel server
that Claude Code starts for each session you wire to NapCat. In this build
the server passes an answer back to a permission dialog only for a Bash
prompt whose whole command is one of a short list of build, test and
status commands, as the server itself reads the prompt Claude Code sent
it, and only once for each prompt. It marks such a prompt as it relays
it, from Claude Code's own text, never from anything it is sent back. A
prompt it cannot read, and every other prompt, is answered in the
terminal. A session keeps the server it started with until it ends:
ending the sessions you started with the channel flag stops their
servers, and removing the registration with
`./scripts/uninstall-channel.sh` keeps a later session from starting
one. The README's
[Remote approvals](README.md#remote-approvals-register-the-channel-server-preview)
section says who can reach the server and what it relays.

NapCat's bundle also holds a second small helper, `napcat-link`, for
replies. NapCat does not start it: a Claude Code session with the reply
plugin does, and NapCat never registers that plugin by itself. You do,
with `./scripts/install-claude-plugin.sh`, which accepts NapCat only at
`/Applications/NapCat.app`, signed with NapCat's Developer ID, and stops
before it registers anything if a check fails. Each end of the link
checks that the other runs as this user before it reads a line.
