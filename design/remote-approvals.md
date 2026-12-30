# F4: remote permission approvals (frozen design)

Status: design FROZEN 2026-11-22 with three ratified amendments (CL-1, CL-2,
CL-3). Spike S-4 passed the same day. This document is the in-repo record of
the design tracked on issue #98; slice S0 (issue #122) lands it together with
the pure core described at the end, slice S1 (issue #125) adds the server
side, slice S2 (issue #134) the Mac's control surface, slice S3 (issue
#146) the CloudKit record path and the phone's request screen, and the
S-PAIR slices (issue #161) pairing and signed decisions (CL-1); S-PAIR-C1
(issue #168) is the Mac's half of pairing, S-PAIR-C1.5 (issue #170) its
live transport, and S-PAIR-C2 (issue #181) the Mac's decision path.

## Problem

When Claude Code opens a permission prompt on the Mac, the session stalls
until the owner is back at the keyboard. NapCat already notices these waits
and buzzes the phone (F3: a CloudKit push in about a second), but that push is
read-only. The owner still has to walk to the Mac to answer a yes/no question.

## User and journey

The single owner of this Mac and iPhone (same iCloud account), running
interactive Claude Code sessions, away from the keyboard.

1. Claude Code opens a permission dialog in a session on the Mac.
2. The phone gets a push in fixed words, with no action on it; the app
   shows the tool name, input preview and originating project.
3. The owner opens the app and taps Allow or Deny. Both answers are in-app
   and ask for the biometric match (CL-3, widened to Deny by the
   uniform-signing ruling, below).
4. The Mac resolves the real, open dialog with that decision within seconds,
   and the session continues.
5. If the owner does nothing, or is at the Mac, the terminal dialog behaves
   exactly as it does today.

## Mechanism

- **Rail: the Claude Code channels permission relay**
  (<https://code.claude.com/docs/en/channels-reference>). A channel MCP server
  that opts into the permission capability receives a notification when a
  dialog opens (request id, tool name, description, input preview) and
  resolves it by returning a verdict (allow or deny) for that request id. The
  local dialog stays answerable the whole time; prompts do not time out, so
  remote silence simply leaves the local dialog open.
- **Rejected rails.** PreToolUse hook decisions fire before the dialog and
  cannot answer an open one, and waiting inside a hook would block every tool
  call. The permission-prompt-tool flag and the SDK `canUseTool` callback
  apply to non-interactive or SDK-embedded runs, not interactive terminal
  sessions. Terminal keystroke injection and other unsanctioned routes are
  out, permanently.
- **Known risk.** Channels are an experimental capability: version-pinned,
  with graceful local-only degradation if the capability changes.

## Scope (MVP)

- Prompt forwarding: an open permission dialog becomes a record in the
  existing CloudKit private container, a phone push in fixed words (no
  action on it), and an in-app list of pending prompts.
- Decision return: the phone writes a decision record and the Mac resolves the
  dialog. One-shot decisions only, each bound to one prompt.
- A Mac-side category gate deciding which prompts may leave the Mac at all.
- Several pending prompts, listed individually and labelled by project; a
  decision affects only its own prompt.
- Opt-in on the Mac (its toggle, default OFF) and by pairing an iPhone; the
  iPhone's own switch (default OFF) pauses that iPhone only; a kill switch.
- Audit logging on the Mac.
- A forwarded prompt replaces the plain waiting buzz for that episode: one
  prompt push, not two notifications.

## Non-goals

- Replies or message injection into sessions (parked as F4.1).
- Remote terminal control, screen viewing, or starting, stopping or killing
  sessions from the phone.
- Persistent permission changes: no "always allow", no rule edits.
- Any transport other than the existing CloudKit private container. The ntfy
  lane never carries approval semantics in either direction (its topic is a
  bearer credential).
- Multiple users or accounts, shared databases, family sharing.
- Changing sessions that are not wired for the relay: they behave exactly as
  today.
- Auto-approval policies of any kind.

## Owner rulings (2026-11-22)

1. Phone auth: Deny from the lock screen; Allow requires device
   authentication. Amended by CL-3.
2. Category gate: the forbidden families are never forwarded, everything else
   forwards, and a prompt the gate cannot classify fails closed to local-only.
   Amended by CL-2 and by the Read ruling (#231).
3. A forwarded prompt replaces the plain waiting buzz for that episode.
4. The channels permission relay is accepted as the MVP mechanism,
   version-pinned, with local-only degradation.
5. Replies are out of the MVP, parked as F4.1.

## Ratified amendments

- **CL-1: device pairing and Secure Enclave-signed decisions.** A decision
  counts only when it is signed by the paired phone's Secure Enclave key, so
  an Apple Account takeover or a forged record alone cannot approve anything.
- **CL-2: positive grammar for Bash; MCP tools local-only.** Bash prompts are
  forwarded only when the command matches a positive safe-subset grammar (an
  allowlist of shapes, not a denylist of bad ones). MCP tools are never
  forwarded in the MVP.
- **CL-3: Allow is in-app and biometric-only.** Deny stays a lock-screen
  notification action.
- **No Read is forwarded (owner ruling, #231).** A list of locations cannot
  name every credential file, so the gate keeps every Read prompt on the
  Mac, whatever its path, with its own code, `localOnly.read`. Claude Code
  does not ask, by default, before a Read inside a session's working
  directories; folders the owner trusts beyond those belong in Claude Code's
  own allow rules. What can leave the Mac is now only a Bash prompt whose
  whole command is a listed one.
- **Uniform signing (owner ruling, 2026-11-24, during S-PAIR).** Deny is
  signed like Allow, so it asks for the same biometric match, in-app: both
  verdicts need a match of the biometrics enrolled now, and both produce a
  signed decision. This withdraws CL-3's lock-screen Deny and every "Deny
  never asks" statement below. The Mac's verifier is unchanged (one key,
  blind to the verdict). Relaxing Deny later would be a design slice of its
  own, never a default.

## Technical rulings

- The seam between the channel server and the app is a Unix domain socket
  restricted to this user (peer credentials and audit token, on both ends).
  It does not yet check which program is on the other end.
- Prompt records are named by random 128-bit IDs.
- A forwarded prompt can be answered from the phone for a limited window
  (the prompt lifetime, or TTL). The owner sets it on the Mac, in
  Settings › Claude: 5, 10, 15, 30, 45 or 60 minutes, and 30 when unset
  (#303). The window is fixed as the prompt opens: the Mac counts a
  decision only inside it, on its own clock, and the prompt's record
  states the same end. A change of the setting applies to prompts that
  open after it. The state machine keeps every window between 5 minutes
  and 1 hour, and the phone shows no record that states a longer one.
- Records live in a dedicated custom zone of the private database, with their
  content fields encrypted.
- Preview posture: build on Claude Code's development flag for channels (set
  by the owner's own shell configuration, never by NapCat). The first server
  slice also probes whether a managed-settings channel allowlist can replace
  the per-session flag.

## Security requirements

- **Opt-in.** Dark by default. Forwarding needs the Mac's switch on, a
  paired iPhone (pairing is the iPhone's Mac-visible opt-in) and a live
  record path, each read as the prompt opens (#316: "The arming
  check"). The iPhone's own switch only pauses
  that iPhone (it stops showing and answering, and its pushes end once its
  prompt subscription is deleted: see "Kill switch") and tells the Mac
  nothing: while it is off, the Mac would still forward.
- **Trust anchor.** The same iCloud account (private database), hardened by
  CL-1 pairing. Stated limit: whoever can unlock the paired phone and pass its
  biometric check holds Allow and Deny (since the uniform-signing ruling;
  before it, Deny needed only the phone in hand).
- **Decision validation.** A decision is checked for record type, prompt
  match, signature and freshness; stale or duplicate decisions are discarded.
- **Never-forwarded categories, enforced on the Mac** (the phone never sees
  them): privilege escalation (sudo and the privileged-helper paths), writes
  to Claude configuration or hook directories, and credential or secret access
  (the keychain, the alert topic, token files). Fail closed: a prompt the gate
  cannot classify with confidence is not forwarded. These prompts stay fully
  answerable locally. The gate recognizes them from fixed lists of commands
  and locations (the refusal catalogue), and a list cannot name every
  credential file, so no Read prompt is forwarded at all (#231): the only
  prompts that can leave the Mac are Bash prompts whose whole command is one
  of the listed commands. The gate judges the prompt, not what an approved
  command then does: a listed command runs the project's own build files,
  tests and git configuration. The gate checks every prompt against a
  never-sent floor first (`ApprovalFloor`): the alert topic, NapCat's own
  names, its privileged footprint and source tree, the keychain, Claude
  Code's helper files and the `claude` command, and the signing and iCloud
  tools. A floor match is kept under every setting, and a listed command is
  kept on the Mac when the prompt Claude Code sends alongside it names
  something on the floor (see "The gate's order (#253)").
- **Classification and display rely on the tool name and the parsed input
  preview, never on the description.** The S-1 spike showed why: the
  description is often the tool's generic text, while the preview carries the
  real path and contents.
- **Timeouts.** An unanswered forwarded prompt does nothing: the local dialog
  stays open, never auto-approved and never auto-denied. A decision that
  arrives after the TTL is ignored and logged. NapCat cannot see an answer
  given at the Mac, so a valid remote decision that arrives inside the TTL
  after one is still accepted: its verdict frame is sent and logged
  `decided.remote.<verdict>`, a line that means sent, not applied. Claude
  Code drops a verdict for a dialog already answered, and in this build the
  channel server passes one back only for a listed command it marked
  itself (#326).
- **Race.** Claude Code applies whichever answer reaches it first and drops
  the other (in this build a remote answer reaches it only for a listed
  command, #326). NapCat
  cannot see answers given at the Mac (the relay carries no such signal),
  so only remote decisions appear in its log. Local always keeps full
  capability.
- **Audit trail** (a new Mac log category): every forwarded prompt, every gate
  suppression, every remote decision with its verdict, the prompt ID and
  timestamps (the log's own). Never tool input, never the alert topic, never
  raw session IDs. While the arming check reads false (#316), every
  prompt the gate classifies is logged `suppressed.notArmed`, not by the
  gate's code; while it reads true, a prompt the gate keeps is logged by
  the gate's own code (`suppressed.gate.` and the code); a prompt the
  intake turns away before the gate (a frame its
  strict reader refuses, another server version or an unconfirmed client, a
  repeated request, a limit reached, no prompt ID to draw) is logged by its
  `seam.` code instead.
- **Kill switch.** Turning the Mac toggle off stops forwarding, retracts the
  pending records (one it cannot confirm is deleted at the next launch,
  #312) and makes in-flight remote decisions ignored. Turning the
  iPhone's switch off stops that iPhone showing and answering and empties
  its list; it tells the Mac nothing. It deletes the prompt subscription,
  which ends the pushes, only if the switch took effect earlier in the same
  launch: a failed deletion is retried on each later return to the
  foreground, pull to refresh, close of Settings or the launch's pairing
  sheet, or prompt push while the app stays open, and one still owed when
  the app quits is not retried by a later launch, so that subscription
  stays and its pushes still come. Quitting NapCat is the same stop,
  final. A prompt whose deletion NapCat has not seen confirmed by then
  stays remembered, and the next launch deletes its records.

## Constraints

- CloudKit container `iCloud.com.muratalkan.napcat`, private database,
  existing rails only.
- Zero idle cost: while no prompt is pending and no pairing is under way,
  no polling and no background traffic from this feature on either
  device. The Mac then makes no CloudKit request for it, apart from
  one deletion at a launch that still remembers a pairing record a past
  pairing could not delete, one deletion for each prompt a launch still
  remembers, and the deletions still due when remote approvals are
  switched on again (#312); a pairing the owner starts looks the record
  up every few seconds until it ends. While a prompt is forwarded, the
  Mac asks for its decision record every few seconds until the prompt
  ends (#308). Two minutes after a withdrawn prompt's window ends, while
  remote approvals are on and listening, its records are deleted once
  more (#312); otherwise a deletion still due is sent once they are
  switched on again, and the next launch deletes what it still
  remembers. The phone reads only while its own switch is in effect:
  when its app is opened or brought forward, as its switch is turned on,
  on a pull to refresh, as Settings or the launch's pairing sheet
  closes, or when a prompt push reaches the open app or is tapped (owner
  ruling: such a read is not idle cost). Per-prompt cost is bounded to
  that prompt's pushes and record operations.
- Existing hard rules stay intact: the app never invokes sudo for this
  feature, the debug simulator is unaffected, and the busy-hook contract is
  unchanged.
- Any channel registration installs through user-run rails like the existing
  hook installer, version-stamped and surfaced like the hook stamp. Status:
  the installer writes a version-stamped receipt (slice I1a, below), but
  NapCat does not read the receipt yet; showing the registration in
  Settings › Claude is a later slice.

## Acceptance criteria

1. Fresh install, defaults: nothing is ever forwarded; behaviour is identical
   to the release before F4.
2. Mac toggle on, a paired iPhone with its switch on, wired session: a
   permission dialog produces one phone push within a few seconds; the app
   shows the tool name, preview and project label.
3. Allow on the phone (after authentication) resolves the Mac dialog as allow;
   Deny resolves it as deny; the terminal dialog was answerable the whole
   time.
4. A forbidden-category prompt is never forwarded, stays answerable locally,
   and the suppression is logged.
5. Unanswered prompt: no automatic action, ever; the local dialog is
   unaffected; late, stale or duplicate decisions are ignored and logged; a
   decision for a dialog already answered at the Mac is sent, then dropped
   by Claude Code.
6. Two pending prompts (same or different sessions) are listed separately;
   answering one leaves the other open and unchanged.
7. Kill switch while a prompt is pending: the pending records are retracted
   within seconds (a retraction that is not confirmed: at the next launch,
   #312), and a later phone decision has no effect and is logged as
   ignored.
8. Audit: entries exist for every forward, suppression and remote decision,
   with its verdict, and contain no tool input, topic or session IDs;
   answers given at the Mac are not visible to NapCat.
9. Idle: with the feature on and nothing pending (no prompt whose window,
   and the two minutes after it, is still running), zero CloudKit
   operations attributable to F4 on both devices over an observation window
   in which the iPhone app is not opened, no pairing runs, and NapCat is not
   relaunched, and remote approvals are not switched on, while a pairing
   record or a prompt's records are still to be deleted.
10. Unwired session: prompts behave exactly as today, including the existing
    waiting buzz.

## Verification

- Live drills RA-1 to RA-7: remote allow, remote deny, forbidden suppression,
  local-versus-remote race, kill switch while pending, two pending prompts,
  unwired-session regression.
- Unit-testable seams: the category gate (fail-closed classification),
  decision validation (freshness, prompt match, dedupe) and the prompt state
  machine. No test registers a channel against the owner's live configuration
  or writes real CloudKit records.
- Energy and quota spot checks on both devices (idle window, per prompt).

## Spikes and evidence

Implementation is gated on spikes S-1 to S-5 (live, wired-session evidence),
S-4 first.

- **S-4 passed** (2026-11-22, owner-run, Claude Code v2.1.326): the reference
  example server registered with no allowlist or policy block, received a live
  permission request carrying the tool name, description, input preview and a
  reply code in the documented five-letter format, and the round trip
  completed.
- **S-1 (partial):** the preview encoding was observed. The description held
  the tool's generic text; the actual path and contents appeared only in the
  input preview.
- **S-3 (partial):** the client version was confirmed at 2.1.326.

## F4.1: replies (parked)

Channels can also push inbound messages into a running session, but that is
context, not an authenticated user turn, and free-text remote instruction is a
far larger security surface than a yes/no verdict bound to one prompt. Replies
wait for the approvals MVP's plumbing and mileage, and need their own security
review.

## Slice S0: the pure core

S0 adds the I/O-free foundation in `Sources/NapCatWire`, shared by both apps.
It has no imports, no networking, no processes and no clock; the tables in the
code are normative, and the unit tests pin them.

- **Wire constants** (`ApprovalWire`): the record types, field sets and
  encrypted fields, the custom zone, the phone's subscription ID, the verdict
  values, the 10-minute default window with its 5-minute and 1-hour
  bounds, and the 128-bit prompt ID size.
- **Category gate** (data-driven tables): the three forbidden families are
  never forwarded. The alert topic is checked for every tool, before any
  row; MCP tools and tools the table does not list have no row, so nothing
  else in their arguments is checked against the families; a listed tool's
  row is checked next, the families among its checks, and a local-only
  row's own code comes only after all of them (the catalogue's "Precedence"
  gives the whole order). A Bash command is forwarded only when it parses
  under the positive grammar and every command matches a row of the
  command table (since slice S-GATE: only when it is exactly one of a short
  list of commands, with the grammar kept as a refusal filter); MCP tools are
  local-only (since S-GATE, the file-edit tools too, and since #231 every
  Read, whatever its path, so only the listed Bash commands can forward); an
  unknown tool, an unknown or missing argument, a preview that is not a
  strict JSON object, or anything else the tables do not recognise fails
  closed. There is no default-forward branch.
- **Lifecycle state machine**: one prompt from gate to a terminal state. Only
  a valid, signed remote decision for the same prompt, inside the TTL, ever
  produces a verdict; expiry, retraction and the kill switch only withdraw the
  record. The first decision wins and every loser is reported for the audit
  log.

Networking, processes, UI, entitlements and CloudKit calls belong to later
slices.

## Slice S1: the channel server

S1 adds the server side: `napcat-channel`, the channel server Claude Code
spawns for a wired session; the same-user socket seam between it and
NapCat; NapCat's intake behind the seam, where the S0 gate and lifecycle run;
and a read-only probe of the managed-settings channel allowlist. Every
inbound line on every path is read by the S0 strict reader and by nothing
else. The server's version stamp, which must match
`ApprovalChannel.serverVersion` (parity-locked, like the busy hook's):

napcat-channel-version: 4

- **The server** (`Sources/NapCatChannel`, the wire in
  `NapCatWire/ApprovalChannel.swift`). MCP over stdio, one message per line,
  written unbuffered. It declares exactly the `claude/channel` and
  `claude/channel/permission` experimental capabilities: no tools and no
  instructions, so it puts nothing in front of Claude. It negotiates only the
  `initialize`-based revisions (newest 2025-11-25), never 2026-07-28, on which
  Claude Code does not register a channel; every other request, the
  2026-07-28 `server/discover` probe included, gets "method not found", so a
  client that speaks both falls back to `initialize`. It reads one
  notification, the permission request: exactly its four string fields, with
  a request ID of five letters from a to z without l. The description is
  checked for type and dropped right there; it never crosses the seam. A
  prompt is relayed only after the handshake (since slice S-GATE, only when
  the handshake named a confirmed Claude Code build; since #150 its frame
  names that build and the server's own version), once per request ID
  (Claude Code drops any verdict for a repeated ID), and at most 1,024 are
  open over one link at once. From #221 through version 3 no verdict went
  back to Claude Code.
  Since version 4 (#326) the switch, `ApprovalChannel.passesAnswersBack`,
  is on (lint-locked): a verdict goes back only for a request the server
  relayed, still holds open and marked as a listed command by its own
  reading of the gate (#314), and only once. Any other verdict is dropped
  (`relay: verdictNotListed`, `relay: verdictIgnored`) and its dialog is
  answered in the terminal. The seam checks the listener's user, not which
  program it is. Every request that arrives first drops
  its ID's mark, then has its ID recorded, before any other check; only a
  request that is relayed and read as a listed command is marked. A request
  whose ID has arrived before is held and nothing is relayed for it
  (`relay: heldRepeatedID`, #318). The server never sends a channel message into
  the session, reads no Claude Code configuration and no environment,
  and connects to NapCat only when a prompt opens; once connected it keeps
  the link until NapCat lets it go (slice S2: after a quiet minute with no
  prompt waiting on the phone). Every failure keeps the prompt local.
- **The seam** (`Sources/NapCatSeam`). A Unix socket,
  `~/Library/Application Support/NapCat/approvals/seam.sock`, in a 0700
  directory (the socket itself 0600). NapCat listens and each server
  connects. Both ends check the peer before reading a byte: it must run as
  this user by its socket credentials and by its audit token alike, and
  unreadable credentials are a refusal. Neither end checks yet which program
  the other is. The listener replaces only a stale socket of its own, never
  another kind of file, another user's socket or a live listener; the server
  connects only to a socket of its own user inside a directory nobody else
  can enter. A frame must be written within 2
  seconds (since slice S2 a deadline per frame, over non-blocking writes), so
  a stuck or slow-reading peer cannot hold either side. Frames are one JSON object per line, at
  most 256 KiB, frame version 2 (since #150; a version-1 frame is refused):
  `prompt` (frame, v, request, tool, preview, server, client,
  clientVersion) from the server, `verdict` (frame, v, request, verdict)
  from NapCat, each with exactly those members. Each side refuses the
  other's kind, and any refused frame closes the connection. A closed
  connection delivers no further line (#323): not one its peer writes after
  the close, not one waiting unread in its socket, and not one read with
  the line whose handler closed it. So a frame belongs to the connection
  that was open when it was read.
- **The intake** (`ApprovalIntake`, behind `ApprovalSeamHost`). For every
  prompt frame: the strict read, then (since #150) the frame's server
  version and client checked again against NapCat's own version and its
  confirmed builds, then the gate (with the alert topic, and the listed
  commands alone as the set it may forward), then
  the lifecycle opens with the gate's answer. A frame from a server of
  another version, or for a client that is not exactly a confirmed build, is
  refused before anything is held (`seam.serverVersionRefused`,
  `seam.clientRefused`) and closes the connection, as a refused frame does.
  The re-check reads what the frame says, not who wrote it: a binary that
  writes NapCat's version and a confirmed client passes it until the seam
  checks the server's code identity (a later slice). A record is saved
  only when the gate forwards the prompt and the feature is armed. The one
  verdict frame is the lifecycle's acceptance of a valid signed decision
  inside the TTL, sent to the server the prompt came from. A server going
  away (its session ended), the kill switch and the TTL only withdraw. The
  audit trail is the `approvals` log category: the random prompt ID and a
  closed code, never prompt text, a request ID, a session ID or the topic.
- **Dark by default.** In S1 nothing constructed the host or ran the probe
  (lint-locked). Slice S2 wires both behind the Mac toggle, never armed (see
  below; since #316 armed at one check, "The arming check"); with the
  toggle off NapCat makes no socket, so a server finds
  nothing to connect to unless another program of this user listens at that
  path (or takes the path over while NapCat listens, which NapCat does not
  notice). Such a program would read the prompts of sessions started with
  the flag; a version-4 server passes back its verdicts for the prompts
  it marked as listed commands, and no other (#326); every other
  prompt is answered locally.
- **The allowlist probe** (`ChannelPolicyProbe`, the reading in
  `NapCatWire/ApprovalChannelPolicy.swift`). It reads the file tier of the
  managed settings (`managed-settings.json`, then the `managed-settings.d`
  drop-ins by name, in `/Library/Application Support/ClaudeCode`) and
  reports one finding. Only an organization allowlist naming NapCat's plugin,
  with channels enabled, removes the per-session development flag. It cannot
  see remote settings (claude.ai or server-managed (remote) settings) or an MDM profile,
  which rank above the file tier, and on a personal plan Claude Code skips
  these checks entirely, so the flag stays needed there. The plugin and
  marketplace names it looks for are provisional until the install slice
  packages the server.
- **Tests and locks.** The wire, the relay and the seam are tested line by
  line and over real sockets in a scratch directory, and end to end with only
  Claude Code's stdio, CloudKit and the phone faked; no test spawns a
  process, registers a channel or touches a real home, socket or system
  path. Structure locks keep the socket calls in one file, the peer check on
  every connection, one verdict site on each side, the gate ahead of every
  lifecycle (since #150, the server and client re-check ahead of the gate;
  since #198, the lifecycle's one open counted however it is spelled in the
  intake, and elsewhere, the state machine that declares it aside, by its
  call's shape (an `open` whose first label is `id`) and by the lifecycle's
  name before `.open`, also inside a longer name or across a postfix
  `#if`'s directives (#211); a reference written neither way is not read),
  the strict reader as the only parser, and the seam and probe
  unwired (slice S2 replaced that last lock with one that allows them only
  behind the toggle). The refusal catalogue the gate and the seam are tested against is
  in [remote-approvals-catalogue.md](remote-approvals-catalogue.md).

Later slices own the rest: bundling and signing the server, the user-run
registration rails and the per-session flag, the project label,
CloudKit, the phone, pairing and the toggles (the Mac's is slice S2). The relay carries no signal
that a dialog was answered at the Mac; a remote verdict that arrives after a
local answer is dropped by Claude Code, and the TTL withdraws the record.
The seam's peer check confirms that the peer runs as this user; the
server passes an answer back only for a request it marked as a listed
command (#326).

## Slice S2: the Mac control surface

S2 adds the Mac's switch for the feature and wires the S1 pieces behind it.
It builds controls only: nothing can be forwarded yet.

- **The toggle.** One stored setting, off by default; only a stored `true`
  turns it on, so a missing or junk value never arms anything. Since #205 it
  is read from NapCat's own defaults domain: on only when that domain holds
  a `true` (a Bool `true`, or a number equal to 1, which reads as the Bool
  it bridges to) and the defaults search list reads one too. A value anywhere
  else (a launch argument, a per-host value, the global domain, a registered
  default) never turns it on; one that outranks NapCat's own (a launch
  argument, a managed setting, a per-host value written with
  `defaults -currentHost`) and disagrees turns it off, and a switch-on it
  vetoes is written back off, so what is stored matches what the switch
  shows. It shows as a
  Remote approvals row in the menu's Alerts card, under Session alerts, and as
  a group in Settings › Claude (the same action; the switch there is named for
  what it does, since #316 "Preview: listed prompts to iPhone", and
  promises no iPhone answering).
  Off is the kill switch, applied in process at once and never read back
  (#205): every open prompt is withdrawn, every channel server disconnected
  and the socket removed, and a later decision for a withdrawn prompt is
  ignored and logged. Since #213 the owner's off is kept while NapCat
  runs: no later read of the stored toggle turns it on, only the owner
  switching it on again in NapCat. The off is still written, for the
  next launch. Quitting NapCat is the same stop, final. A prompt whose
  deletion NapCat has not seen confirmed by then stays remembered, and
  the next launch deletes its records.
- **The Advanced section (#252).** The group in Settings › Claude ends
  with a collapsed Advanced section: a switch for each riskier kind of
  prompt (admin commands; Claude settings and startup files; secrets), a
  checkbox for whether the iPhone may turn them on, and what is never
  sent. It is shown only: every control in it is disabled, drawn over a
  fixed value (the switches off, the checkbox ticked) with no setting
  stored behind it, so it changes nothing, and a line says these stay on
  this Mac in this version. Open, that line and the controls' labels are
  its only text: the section's intro, each control's caption and what is
  never sent sit behind info circles, each a tooltip that VoiceOver also
  reads. It starts collapsed whenever the pane is built, and opens and
  closes without motion.
- **Behind the toggle only.** Until the first switch-on nothing exists: no
  host, no socket or socket directory, no listener, no probe, no timer. Once
  off completes, no socket, listener, connection, probe or timer remains; the
  stopped host and the private (0700) socket directory stay, by design (the
  host still answers a late decision for a withdrawn prompt). The directory
  then holds no socket, but since slice I1a it can hold the channel
  installer's receipt. On, NapCat
  builds the seam host once and listens; the managed-settings probe runs
  while on (at enable, and when the menu or Settings opens) and Settings ›
  Claude shows its reading, there only: in this slice no reading changes what
  NapCat does, so none is a problem the panel must show. A lock replaces S1's
  dark-by-default lock: the host is built in one place, armed by the
  arming check alone (#316; never armed before it), with the record
  store, which is asked to save nothing for a prompt the check keeps
  (#299); it stays private to the toggle, its
  listener and intake are built only inside it, and only the toggle's state
  machine starts it or runs the probe. Since #312, a launch that remembers
  prompt records deletes them whatever the toggle says (see "Withdrawals
  that hold").
- **Fail-dark.** On, NapCat hears a wired session's prompts and
  classifies them. While the arming check reads false it logs each one the
  gate reads as `suppressed.notArmed` and keeps every one on the Mac; on
  and paired in a build that cannot reach iCloud, the row says so ("Local
  only — this build cannot reach iCloud", #316), and while no iPhone is
  paired it says to pair one first ("Not paired — pair your iPhone in
  Settings › Claude", #205), as it does while a refused Unpair stands
  (#240: until a deletion or a new pairing goes through; since #247 across
  relaunches) and while the stored key cannot be read (#247). On, paired,
  in a build that can reach iCloud, it says the listed prompts go to the
  iPhone ("Armed — prompts for listed commands go to your iPhone", #316).
  The row mirrors the facts at the last menu or Settings open; the arming
  check reads them again as each prompt opens. No CloudKit record
  operation existed in this slice; a revision of the category gate came
  first (S-GATE, #145), and the owner runs the live test.
- **The waiting buzz.** While the toggle is on and listening, the plain
  waiting push says how many permission prompts wired sessions just relayed,
  and of which kind, in fixed words ("— 1 Bash permission prompt"). Only
  prompts the gate would forward are counted, as counts per tool kind: never
  a command, path or preview, and never a prompt the gate keeps. Off, or for
  an unwired session, the push is unchanged.
  Since #216 that one read also gives the alert lane what it needs to tell
  whether the phone's own prompt push covers a wait. The lane asks for it
  once for each change it reads in the marker directory that holds a waiting
  write (a session newly waiting, whether or not that alerts, or a waiting
  marker rewritten with a new time or the other waiting token), and once as
  Session alerts arm; the read reaches the seam only while the toggle is on
  and listening. Besides the counts it returns how many prompts were relayed
  since the previous read and in the last 10 seconds, whatever the gate made
  of them, and how many of those, and of the counted ones, are known to
  carry evidence: CloudKit accepted the prompt's record, the prompt is still
  open on the phone (not answered, expired or withdrawn since), and the Mac
  found the phone's prompt subscription. What crosses from the seam is tool
  kinds, counts and an opaque mark the toggle keeps, never a prompt ID,
  preview or session; each read moves the mark on, so a prompt is new to one
  read at most. One relayed in a read's own second, after it, is new to the
  next read if that read comes within those 10 seconds, but never counted as
  carrying evidence: the mark keeps the read's second and how many of its
  prompts the read saw, not which. When a change holds exactly one waiting
  write and the read finds exactly one new prompt, with evidence, its plain
  waiting push, if it has one, is dropped; the finish pushes in it still go
  out. A wait under Session alerts' minimum run has no push to drop, and its
  prompt is used up all the same; with the Immediately choice there is no
  minimum, so a short wait has a push too, and that push is what is dropped.
  A waiting push that does go out leaves the prompts with evidence out
  of its count. Nothing in the app sets that evidence yet (the record path
  does not look for the phone's prompt subscription, and the host is never
  armed), so no push is dropped and every push reads as before.
- **Hardening.** An alert-topic item that exists reads as unreadable unless
  it holds a valid value, exactly the value the alerts are sent to, read
  from the item itself at launch or saved to it since; a launch that could
  not finish moving the topic into the keychain reads as unreadable; and
  then every prompt stays local, logged with the gate's own code (see "The
  gate's order (#253)"). The host holds at most 64 servers and, per
  server, 64 of its 256 prompts: a prompt NapCat keeps holds its place for a
  minute, a sent one until its window ends. Part of a frame left unfinished for
  5 seconds closes the link, and a server quiet for a minute with nothing
  waiting on the phone is let go (it reconnects with its next prompt; the
  same round lets the TTL withdraw an expired prompt). The probe opens a
  document non-blocking and checks it is a regular file within the size cap
  before reading any of it. Nothing the host hands out holds it, so a host
  or listener released without a stop leaves no socket, link or timer
  behind.
- **Tests.** Real sockets in scratch directories, injected clocks and short
  limits, the toggle over an in-memory setting: no test reads the real
  defaults, keychain or home, registers a channel or starts a process. The
  toggle's reader alone runs on an isolated defaults suite, adding only its
  own key to the test process's launch-argument and registered domains and
  removing it again (#205).

## Slice S3: the record path and the phone

S3 adds the CloudKit record path on both devices and the phone's request
screen, fail-dark: the Mac stays never armed (until #316, "The arming
check"), nothing in either app builds
the record path's CloudKit half, and no decision reaches the channel
server, because signed decisions (CL-1, pairing) come first. The path runs
in tests and fakes only. Mechanism and rules live in the code and its tests;
this section points at them.

- **The Mac** (`Sources/NapCat/CloudKitApprovalRecords.swift`). The writer
  saves one PromptRequest record per prompt the gate already forwarded
  (`GateApprovedPrompt`: it never classifies) and retracts it together with
  the decisions read for it. The reader parses PromptDecision records
  strictly and logs them in the `approvals` category. Every reading is a
  claim, never a verdict: in S3 none carried a signature, and since
  S-PAIR-C2 one counts only when the verifier finds the paired key's
  signature over exactly that decision (below). Each record's own
  result decides an operation's outcome (issue #139). The file may name
  CloudKit's record vocabulary only (a deliberate lint amendment); it holds
  no container or database. Its database seam's one app conformer is the
  live database in the container's file, since #299 (see "The Mac's record
  path, unarmed"). Since the revised gate (S-GATE), the intake's record store
  (`CloudKitApprovalRecords`) routes the intake to the writer: it is handed
  the gate's forward answer (the tool and the gate's own copy of the
  preview, never the relayed text) and writes exactly that, through the one
  conformer of `GateApprovedPrompt`; every withdrawal (the session's end,
  the kill switch, the TTL) retracts the record and its decision record
  by name (#308), and a read claim does nothing else. Since #299 the store
  is the app's host's, which the arming check alone arms (#316).
- **The phone** (`ios/NapCatPhone`). `RequestInbox` holds each request's
  window: until the Mac's expiry, and never longer than the record's own
  window after the phone first saw it (since #194; before it, the TTL). A
  record stating a window longer than the wire's one hour is not shown.
  Expired and withdrawn are terminal. The request screen
  shows the tool, the project and the input verbatim (until #334; since then
  the command decoded from it, in a field of its own: see "The phone draws the
  command"), every whitespace
  character drawn as a mark so a wrapped line never hides a space or passes
  for a line break (`VisibleWhitespace`), in a box that scrolls past a third
  of the screen so the answers stay in reach. Allow asks for a
  biometric match every time (CL-3: biometrics only, no passcode fallback);
  Deny never asks (S3; since S-PAIR-B Deny asks too); both re-check the
  window right before the one write. A saved answer reads "Sent", never
  "Allowed". The decision record is named after its prompt (one per prompt:
  a second save is refused as already answered) and carries no signature
  (S3; since S-PAIR-B it carries the paired key's). In S3 only a
  `-NapCatRequest` launch showed a request (a fixture, answered in memory);
  since #194 a live launch also lists, read only, the prompt records it
  reads in the approvals zone whose window was still open when the list was
  last drawn, while the phone's switch is in effect. Since #316 a Mac
  writes one for a listed prompt only through its arming check (see "The
  arming check"), and the phone cannot check who wrote one (see "The
  phone's prompt path"). Since #300 the live inbox's factory builds the
  CloudKit decision
  writer at one site, behind the answer switch, which is on in this
  build (#327), so a live launch lets you answer the prompts it lists.
- **The records.** Both types live in the approvals zone, with the readable
  fields encrypted as `ApprovalWire` lists them. The readers refuse a record
  whose type, zone, encryption or version differs, and the Mac's refuses a
  field it does not know. The Mac reads a decision without a signature as
  an unsigned claim, which the verifier refuses; the phone asks for the
  prompt's six fields only, so it never reads a seventh, and refuses a
  prompt missing any of them.
- **Locks.** `ApprovalRecordPathStructureTests` (Mac) and
  `RecordPathStructureTests` (phone), each with planted canaries: the record
  path names nothing of the verdict API (on the Mac, but the intake's
  record-sink protocol, once, as the store's conformance) and nothing
  reaches it; the store writes the gate's answer as it is handed; `armed: {
  false }` is the approval files' one armed literal; no source on either
  device builds the S0 decision type or names its signature flag; neither
  record path can reach iCloud on its own (since #300 the live inbox's
  factory builds the phone's decision writer at one site, behind the
  answer switch, which is on in this build); the records are written only
  through the wire's keys and encryption table; Allow's order (check,
  match, send) and its one write site; the S3 tests touch nothing live.
  After security review 2: an operation run with no database set targets
  the private database, so on both devices nothing runs one but the seam
  (no start, queue or database `add`), and the phone reaches the decision's
  record and operation once each, in the writer. The Mac file's CloudKit
  identifiers are an exact allow-list. CloudKit is imported in no other file,
  in any form (scoped imports included). The S0 type's constructor is not
  reachable unnamed (an unapplied `init`, the metatype or an alias).
- **Owner-owed.** The Production schema deploy for PromptRequest and
  PromptDecision is DONE (2026-11-23, CloudKit Console, Production: both
  record types, encrypted fields exactly as `ApprovalWire` lists them, no
  indexes, no other schema object changed). No operation of this slice ran
  against either CloudKit environment.
- **Next.** Before any forward is real: a database for the store and the
  writer's outcome reaching the prompt's lifecycle (both done, #299), the
  evidence the alert lane needs before it drops a waiting push (that
  outcome, and the Mac finding the phone's prompt subscription as it saves
  the record; the alert lane's side is wired, see the waiting buzz bullet),
  the project label, and signed
  decisions (CL-1) before any decision counts. Also owed before arming
  when this slice landed:
  - Done (#308): the Mac reader requires the `<promptID>-decision` name
    and every retraction names the prompt's record and its decision
    record. Done (#312): a retraction that is not confirmed is sent
    again, and what a run leaves is deleted at the next launch.
  - Done (#308): every withdrawal deletes the decision record by name.
  - The project label passes the gate's filters before it is ever written.
  - A prompt refused before the intake holds one (its frame, server or
    client refused, a duplicate request ID, a prompt limit reached, no
    prompt ID, or its server closed unread by the seam) is new to no read,
    so it cannot stop a waiting push from being dropped. Before anything
    produces evidence, such a prompt must also block the drop for the
    10-second window.
  - An alert-topic item that exists reads as unreadable unless it holds a
    valid value read from the item itself at launch or saved to it since,
    and so does a launch that could not finish moving the topic into the
    keychain (#254; done, see "The gate's order (#253)").
  - Done (#247): the slot's read, the decision verifier's included,
    refuses a key under an outstanding Unpair, and that survives a
    relaunch (the outstanding-Unpair record, see slice S-PAIR's slot); an
    item that is there but unreadable has its own line in Settings ›
    Claude, and Unpair… removes it; Unpair runs the kill switch before the
    keychain call; Try Again deletes only while the record holds what the
    slot reads. Done (#268): the record is kept twice, in its file and in
    NapCat's own preferences, and either copy alone holds the key across
    relaunches; a write the Mac refused is tried again while NapCat runs
    and as it quits.
  - Done (#339): the stored key counts only while a live marker names it;
    Unpair removes the marker before the keychain is asked, so a key the
    Mac was asked to remove stops counting once its marker is gone,
    whatever the keychain answers.
  - The tracked pre-arming issues: #149 (Read's pages/offset/limit strictly
    validated), #150 (serverVersion bump and an intake-side client
    re-check; done, see slice S1's seam and intake), #221 (no answer
    passes back to Claude Code until the seam checks which program
    listens; done, see slice S1's server: the code identity check itself
    is still owed; since #326 the server passes one back for a listed
    command it marked itself), #153 (the alert lane's CloudKit structure
    locks and the construction-count pins), #154 (the unconfirmed-Allow
    re-offer), #159
    (a forwarded path may hold quote and brace characters, so the phone's
    raw preview can look like more fields than it has: restrict them in
    the gate, or show the path as its own labelled field). For
    completeness, the test-hardening items #151 (widen the saved-copy
    lock), #155 (comment stripping inside string literals) and #160 (the
    structure locks' lexer cannot always tell a contextual keyword from a
    name spelled the same) ride the same window.

## Slice S-PAIR: pairing and signed decisions

S-PAIR makes a decision count only when the paired phone signed it (CL-1).
CloudKit authenticates the iCloud account, not a device or a person: anyone
who can write to the account can write a well-formed record. So a
decision's authenticity comes from a signature over its own canonical
bytes, and the pairing that installs the phone's key cannot trust a record
either. Tracked on issue #161 in four slices, each fail-dark: S-PAIR-A (the
canonical bytes and the verifier, pure), S-PAIR-B (the phone signs),
S-PAIR-C1 (the Mac pairs) and S-PAIR-C2 (the Mac counts). No S-PAIR slice
arms anything.

- **The key.** The phone holds the only private key: a P-256 key in its
  Secure Enclave, usable only after a match of the biometrics enrolled now,
  with no passcode fallback (CL-3), never exported. One match per answer,
  Allow or Deny alike (the uniform-signing ruling), covers both the in-app
  gate and the signature, and signs that answer only. The Mac keeps only the
  public key, in its local keychain, never synchronized through iCloud (a
  synced item could be written from any device on the account). Under
  pairing v2 (#355) the Mac also has a signing key of its own, in its
  Secure Enclave, kept in the same one item (see "Pairing v2 on the Mac").
- **What is signed.** Six lines of UTF-8, each ending in a line feed, built
  by one shared function (`ApprovalSigning.decisionMessage`):

  ```
  napcat-decision-v1
  wire:1
  prompt:<32 lowercase hex digits>
  verdict:allow|deny
  decided:<unix seconds, base 10, no leading zeros>
  shown:<64 lowercase hex digits>
  ```

  No value's alphabet holds a line feed, so nothing is ever escaped, and
  the builder refuses a value outside its alphabet. The phone signs with
  ECDSA P-256 over SHA-256 of these bytes; the decision record's encrypted
  `signature` field carries the raw 64-byte form, and the deployed
  PromptDecision schema is unchanged. `prompt` binds a decision to one
  single-use prompt; `decided` is whole seconds, signed; the Mac checks
  only that it is a whole second in range, and does not log it (freshness
  is still judged on the Mac's clock against the TTL); `shown`
  is the digest of the prompt copy the phone displayed.
- **What the phone displayed.** `shown` is SHA-256 of the three fields the
  owner decides on, `napcat-shown-v1` and then each of `toolName`,
  `inputPreview` and `projectLabel` as `<name>:<byte count>`, a line feed,
  the field's bytes and a line feed (`ApprovalSigning.shownDigestInput`).
  The values are the fields exactly as decoded from the record, never a
  displayed form: the request screen draws whitespace as marks, and that
  drawing is a function of these bytes, not their source. The Mac rebuilds
  the digest from its own copy of the prompt it wrote, so a prompt record
  rewritten on its way to the phone cannot be approved: the phone signs
  what it showed, and the Mac checks that against what it sent.
- **The verifier** (`Sources/NapCat/DecisionVerifier.swift`) is the one
  place a decision reading becomes the S0 decision value. It checks, in
  this order, and the first failure wins: a phone is paired and its
  pairing is live; the verdict is exactly `allow` or `deny`; the decision
  time is a whole second in
  range; the signature is exactly 64 bytes, before any cryptography; the
  wire version; the prompt ID's one spelling; the Mac holds its own copy of
  that prompt; the signature verifies over the message rebuilt from the
  claim and that copy. Duplicates and the TTL stay the lifecycle's. A
  decision that does not verify is dropped and logged in the `approvals`
  category by its code, and nothing else happens: no retry, no alert, and
  the local dialog stays open.

  | Code (`decision.unverified.…`) | The decision … |
  | :- | :- |
  | `noPairedKey` | arrived while no phone is paired, or while the stored key has no live marker |
  | `unknownVerdict` | carries a verdict other than exactly `allow` or `deny` |
  | `decidedAtOutOfRange` | carries a negative, non-finite or out-of-range time |
  | `fractionalDecidedAt` | carries a time that is not a whole second |
  | `signatureLength` | carries a signature that is not exactly 64 bytes |
  | `wrongWireVersion` | carries another wire version |
  | `malformedPromptID` | names its prompt in any spelling but 32 lowercase hex digits |
  | `noForwardedCopy` | is for a prompt the Mac holds no copy of |
  | `signatureInvalid` | does not verify: another key, a changed field, or a prompt the phone saw otherwise |
  | `shownDigestMismatch` | does verify, but only over the Mac's copy in another Unicode normalization form (NFC or NFD): the record's text changed form on its way to the phone. Refused all the same; the code only names the cause |

- **Pairing.** The Mac shows a QR code holding a fresh 256-bit nonce
  (`napcat-pair-v1:` and the nonce in unpadded base64url, read strictly),
  single use, for at most five minutes; the nonce never leaves the Mac's
  screen. The Mac shows and the phone scans because some Macs have no
  camera. The phone creates its key and writes one pairing-response record:
  the public key, an HMAC-SHA256 keyed by the nonce over the confirmation
  message, and the new key's signature over the proof message. The record
  is named from the nonce, so the Mac fetches it by name. The Mac checks
  both on the first record it fetches and stores the key only after the
  owner confirms that both devices show the same fingerprint (SHA-256 of
  the public key, at least 12 hex digits, computed on each side; no
  fingerprint travels on the wire). A mismatch, a second response, a
  decline or the end of the window burns the nonce, and at every ceremony
  end the Mac tries to delete the pairing record. A deletion that did not go
  through is tried again at each later launch, until it does or a new
  ceremony begins; a reply the phone saves after the Mac's ceremony ended
  can stay in the owner's iCloud (a retry at a later launch can remove
  it). The phone's new key is provisional until its own confirmation, so a
  stale or stray QR code cannot replace a working pairing. Pair in private:
  the QR code is a secret while it is on screen.
- **One slot; re-pairing is the recovery.** At most one key is paired, and
  a new pairing replaces it. Unpair on the Mac asks the keychain to delete
  the stored key and stops the feature through the kill switch either way;
  if the keychain refuses, the key stays, the `pairing` log says
  `pairing.unpairFailed`, and Settings › Claude says the key could not be
  removed and offers Try Again until a deletion or a new pairing goes
  through (#240). Since #247 the Unpair is recorded before the keychain
  call, and the slot, the decision verifier's read included, reads the key
  it names as no pairing until it is gone, across relaunches. Since #268
  the record is kept in two copies, and either holds the key. Since #339
  the stored key counts only while its live marker names it, and Unpair
  removes the marker first. Re-enrolling
  Face ID invalidates the phone's key in hardware; the phone then unpairs
  itself and asks to pair again. A new or restored phone arrives unpaired
  (Secure Enclave keys never leave their device). Each case is recovered
  by the same ceremony. There is no rotation, no key ID and no second
  phone.
- **Not built, by design:** certificate chains, trust-on-first-use or
  rotation protocols, several devices, App Attest, password-authenticated
  key exchange, Mac-signed prompt records, and any encryption of decisions
  beyond CloudKit's own field encryption.
- **Domains.** Every message that is signed, MACed or hashed opens with its
  own domain string, so nothing made for one can be read as another, and a
  later format (F4.1 replies, say) gets a new domain. No domain begins
  another.

  | `ApprovalSigning` constant | Value | Opens |
  | :- | :- | :- |
  | `decisionDomain` | `napcat-decision-v1` | the decision message (signed by the paired key) |
  | `shownDomain` | `napcat-shown-v1` | the shown-digest input (hashed) |
  | `pairDomain` | `napcat-pair-v1` | the QR payload, before its `:` |
  | `pairConfirmDomain` | `napcat-pair-confirm-v1` | the confirmation message (HMAC keyed by the nonce): `wireVersion` and `publicKey`, length-prefixed like the shown-digest input |
  | `pairProofDomain` | `napcat-pair-proof-v1` | the proof message (signed by the new key): `nonce` and `publicKey`, length-prefixed the same way |
  | `pairNameLabel` | `napcat-pair-name-v1` | the pairing record's name: SHA-256 of the label followed by the nonce, as 64 lowercase hex digits |

  Pairing v2 (`PairingV2`, in NapCatWire) binds the phone's new key and
  the Mac's own per-pairing key. The Mac pairs by it since #355 (see
  "Pairing v2 on the Mac"), and the phone since #356 (see "Pairing v2 on
  the phone").

  | `PairingV2` constant | Value | Opens |
  | :- | :- | :- |
  | `payloadDomain` | `napcat-pair-v2` | the QR payload, before its `:` |
  | `nameLabel` | `napcat-pair-name-v2` | the record name's input |
  | `confirmDomain` | `napcat-pair-confirm-v2` | the confirmation (HMAC) |
  | `proofDomain` | `napcat-pair-proof-v2` | the proof (phone-signed) |
  | `keysDomain` | `napcat-pair-keys-v2` | the pairing code's digest input |
  | `phoneItemDomain` | `napcat-pair-phone-v2` | the phone's key item |
  | `selfTestDomain` | `napcat-pair-selftest-v2` | the Mac's self-test |

  Replies (`ReplySigning`, in NapCatWire; see "Replies: the wire core")
  have four domains of their own. The Mac's reply verifier builds the
  reply's message alone, and the reply link's host alone calls it.

  | `ReplySigning` constant | Value | Opens |
  | :- | :- | :- |
  | `offerDomain` | `napcat-offer-v1` | the offer (Mac-signed) |
  | `offerShownDomain` | `napcat-offer-shown-v1` | the offer as shown |
  | `replyDomain` | `napcat-reply-v1` | the reply (phone-signed) |
  | `statusDomain` | `napcat-status-v1` | the status (Mac-signed) |

- **S-PAIR-A.** The pure core, run on CI. The builders above
  live in `NapCatWire/ApprovalSigning.swift` (byte assembly only; the
  hashing, the MACs and the signatures stay in the apps, with CryptoKit),
  and the verifier runs over injected software keys. The vector suite
  (`ApprovalSigningVectorTests`) pins the bytes, digests and MACs row by
  row, including text Swift calls equal that must still digest
  differently (NFC against NFD, combining marks in two orders), an emoji
  ZWJ sequence, U+2028, CRLF, empty fields and the gate's size limits; the
  phone runs a byte-identical copy of the suite, and a Mac test keeps the
  two alike. Lock 3 of `ApprovalRecordPathStructureTests` is amended
  deliberately: the verifier is the one Mac source that builds the S0
  decision type, once, verified, after its signature check; it names
  nothing of the verdict API, the Secure Enclave, biometrics, the keychain
  or CloudKit; nothing names the verifier yet; and only the S0 type's own
  file is exempt from the scan. Nothing is wired: no reader, intake or
  lifecycle hands the verifier a claim, no key is stored, and the approval
  files' one armed literal was still `armed: { false }` (until #316).
- **S-PAIR-B**. The phone signs. Nothing on the Mac changes:
  no Mac holds a paired key, the verifier is still unwired, and the
  approval files' one armed literal was still `armed: { false }`.
  - *The key* (`PhoneKeyring`, `SecureEnclaveSigner`,
    `KeychainSigningKeyStore`). Made in the Secure Enclave under one access
    control: for signing, after a match of the biometrics enrolled now,
    while the phone is unlocked, on this device only, with no passcode or
    other fallback anywhere (lint-locked). Its encrypted block is a generic
    password in the data-protection keychain, never synchronized, kept with
    the enrollment's state hash. Two slots: the committed key, the only one
    that signs a decision, and a pairing's provisional key. The phone
    unpairs itself only when the committed key fails after a good match
    AND the enrollment changed since it was made; a cancel or a lockout
    never unpairs. A changed enrollment shows on the request screen with no
    prompt; the answers stay on offer (the enclave decides), and a key that
    still signs brings the stored hash up to date.
  - *One match, one signature.* The context a match was made in restores
    the key for exactly one signature and is invalidated right after it,
    before anything is written. Nothing keeps a match, a context or a key
    (lint-locked: three context sites, each a local, one evaluation, one
    restore). Deny names the same biometric as Allow ("Deny with Face
    ID"), each answer has a glyph of its own, and an unpaired phone offers
    no answer at all.
    While the biometric prompt is up, the request's line names the answer
    the match will sign ("Confirming — Deny, waiting for Face ID").
  - *The signer* (`DecisionSigner`). It builds the decision message with
    the shared builder, in whole seconds, with the `shown` digest over the
    three fields exactly as decoded from the prompt record, and signs it
    with the committed key. The decision record's encrypted `signature`
    field carries the 64 raw bytes. One signer, one write site, the window
    re-checked before the signature.
  - *Whole prompts only.* A prompt record missing any field is refused,
    field by field, and only the strict reader builds a request.
  - *Pairing, the phone's half* (`PairingCeremony`, the pairing screen).
    The phone scans the Mac's code once (VisionKit's scanner, QR codes
    only, the first code read), reads it strictly, makes a provisional key,
    asks for the ceremony's one match to sign the proof, and writes one
    pairing response through a seam: the record name, the key, the
    confirmation MAC and the proof. It then shows its own code (the first 48
    bits of SHA-256 over its key's x9.63 form, 12 hex digits in groups of
    four, read out character by character) under "Waiting — confirm the
    code on your Mac", and commits the key only on its own "Codes Match".
    A cancel, the five-minute window or any failure discards the
    provisional key and keeps the earlier pairing; a response already saved
    for the code fails the pairing, and nothing of it is shown. The camera
    asks once, in the app's own words; turned off, the screen says so and
    links to Settings. A phone whose biometric match can't happen (none
    enrolled, locked out) takes no scan: the screen names the biometric
    and where to check it, with no retry to loop on. The comparison's hint
    says what to do either way (codes that differ: cancel on both devices).
    A swipe down can't close the sheet while a ceremony is under way (Close
    cancels it), and VoiceOver hears the code appear and every end.
  - *Not live yet.* The PairingResponse record type is not in the schema.
    Its record names belong to NapCatWire with the deploy, and its CloudKit
    writer arrives with them; until then only fixtures conform to the seam,
    and the pairing screen opens for a `-NapCatPairing` fixture launch only.
    Fixture launches sign with software keys held in memory.
  - *Verification split.* The simulator and CI have no Secure Enclave. CI
    proves the protocol over software P-256 keys behind the enclave seam:
    the slots, the self-unpair rule, one match per signature, the canonical
    bytes and signatures the Mac's verifier accepts (rebuilt in the tests
    from the wire alone, Unicode-hostile fields included), the ceremony's
    states and refusals, and the lint locks over the enclave, keychain and
    biometric files. The enclave half is proven on the owner's device only,
    in drills that need the live ceremony: a key made with no prompt, one
    biometric prompt per answer with a signature the Mac verifies, a
    cancelled match that sends nothing and keeps the pairing, a
    re-enrollment that shows as changed with no prompt and then unpairs the
    phone on its next answer, no passcode fallback ever offered, and a
    restored or new phone that arrives unpaired.
- **S-PAIR-C1** (issue #168). The Mac pairs. Nothing arms:
  the approval files' one armed literal was still `armed: { false }`, and
  the verifier is still unwired (no reader, intake or lifecycle names it,
  and it names no stored key).
  - *The wire.* `ApprovalWire` gains the third record type,
    `PairingResponse`, with its four fields (`wireVersion`, `publicKey`,
    `confirmation`, `proof`), every one but the version encrypted.
    `PairingFingerprint` (NapCatWire) renders the code both devices show:
    the first six bytes of a key's SHA-256 digest as `XXXX XXXX XXXX`,
    and its spoken form, one character at a time with a pause between the
    groups. `PairingFingerprintVectorTests` pins it on both devices, row
    for row (a Mac test keeps the twins alike), and holds the phone's own
    code to the same rows.
  - *The slot* (`PairedKeyStore`). One keychain item holds the paired
    phone's public key, its code and when it was paired. It is the topic
    store's kind of item: the login keychain, this Mac only, never
    synchronized (the file-based login keychain does not sync through
    iCloud, and the item asks for no synchronization). The frozen proposal
    named the data-protection keychain; an ad-hoc `make` build has no
    keychain entitlement to use it, and the property the design needs
    holds here. A pairing replaces the item in place, in one write, so the
    Mac holds the old key or the new one, never a mix; Unpair asks the
    keychain to delete it (a refused deletion leaves it in place).
    A stored text in any other form reads as no pairing. Since #355 the
    one item is the pairing v2 item, in the data-protection keychain (see
    "Pairing v2 on the Mac").
  - *The outstanding-Unpair record* (#247, #268, `UnpairRecord`). Unpair
    writes it before the keychain is asked to delete the key: two lines,
    `napcat-unpair-v1` and `item:` followed by the SHA-256 of the stored
    item's text in lowercase hex, or `item:unknown` when the keychain
    refused the read as Unpair ran. It
    is kept twice. One copy is a file in the approvals folder beside the
    seam's socket, `unpair-outstanding`, mode 0600, read as a regular file
    only and never through a symlink, written to a fresh file and renamed
    over the old one; the folder is made 0700 when missing, and a folder
    that is not a real directory of this user's takes no write. The other
    copy (#268) is the same text under one key of NapCat's own
    preferences, `remoteApprovalsUnpairOutstanding`, read from that domain
    alone and never through the defaults search list; its write counts once
    the preferences system answers that it took the write and the text reads
    back. Unpair writes the file, then the preferences copy, each whatever
    the other answered. Every read of the slot reads the running NapCat's
    own copy, the file and the preferences copy before the item, and that
    one reading decides: while any of them holds what the slot holds, the
    slot reads `unpairOutstanding`, which counts as no pairing. Either
    stored copy alone is enough, and no copy's absence ends what another
    holds. Fail-closed: a copy that names no item, that cannot be read, or
    that reads in any other form (in the preferences: a value that is not
    text, or longer than the file may be) holds whatever item is stored (an
    empty slot is held by none). Both copies are removed, each whatever the
    other answered, only after the keychain deleted the item, after a new
    key was written over it, or when Try Again finds that the record holds
    nothing stored; nothing else removes or rewrites a copy. The running
    NapCat also keeps its own copy from before the first write, so the
    refusal holds in the running app whatever the writes answer; a copy the
    Mac will not remove stands, there and here. A write the Mac refused
    stays owed for the run and is tried again as the menu or Settings
    opens, after each Unpair or Try Again, and as NapCat quits, after the
    kill switch; only the run that made a record writes it. While the Mac
    has accepted neither the removal of the live marker nor the write of
    the record's file, Settings › Claude says so on a line of its own and
    the `pairing` log says `pairing.unpairUnrecorded`, then
    `pairing.unpairRecorded` once either is accepted. A prompt that names the
    preferences key is kept on the Mac. No new secret and no new keychain
    item.
  - *The live marker* (#339, `PairingLiveMarker`). The stored key counts
    as a pairing only while a marker names it: a file in the approvals
    folder, `napcat-pairing-live`, mode 0600, kept by the record's file
    store (read as a regular file only and never through a symlink,
    written to a fresh file and renamed over the old one). Two lines,
    `napcat-pairing-live-v1` and `item:` followed by the SHA-256 of the
    stored item's text in lowercase hex (no secret: the item holds a
    public key); the form has no value that names every item. Only Codes
    Match writes it: the key is written and read back, then the marker is
    written, naming the item as read back, and read back itself; a marker
    write that does not count is followed by the marker's removal, and
    the save fails. Every read of the slot reads the record, then the
    marker, then the item, and that one reading decides: the slot reads
    `paired` only while the marker names the item this read found.
    Fail-closed: no marker, a marker that cannot be read or reads in any
    other form, and a marker that names another item each read `notLive`,
    which counts as no pairing: the arming check sends nothing and the
    verifier refuses (`noPairedKey`). Unpair and Try Again remove the
    marker first, before the Unpair is recorded and before the keychain
    is asked for anything; a removal counts once a read finds no file.
    The running NapCat counts the marker as removed from before the
    removal is asked for, whatever the Mac answers, until a new key's
    marker is written; a removal the Mac refused stays owed for the run
    and is tried again as the menu or Settings opens, after each Unpair
    or Try Again, and as NapCat quits, before the record's owed writes.
    Nothing else writes or removes a marker, and no launch writes one: a
    key stored by an earlier version has no marker, so it reads `notLive`
    until the iPhone is paired again. Settings › Claude says so on a line
    of its own, with Pair a New iPhone… and Unpair…, and the `pairing`
    log says `pairing.notLive` when a refresh first finds it. A prompt that
    names the marker's file is kept on the Mac. No new secret, no new
    keychain item and no new preference.
  - *The ceremony* (`PairingCeremonyState`, a pure state machine, and
    `PairingController`, its shell). Pair iPhone… in Settings › Claude
    makes a fresh nonce, remembers the record's name (never the nonce) for
    the next launch's cleanup, and shows the code on a sheet for five
    minutes. While the sheet is up the Mac fetches the record by that
    name every few seconds; nothing ticks or fetches while no ceremony
    runs. The first response read is checked at once: the confirmation
    MAC keyed by the nonce, then the proof signed by the delivered key.
    A response that fails either, or a record that fails the strict
    reading (`PairingResponseReader`: type, zone, the derived name, the
    exact field set with every field but the version encrypted, each
    value's size), ends the ceremony as refused. The first response that
    passes is frozen: the QR never returns, and any later poll that reads
    anything else (another response, or none) refuses too. The owner
    compares the codes; only Codes Match writes the key (lint-locked: no
    other road reaches the slot's one write) and then its live marker
    (#339), and then the record's deletion is asked for. They Don't Match,
    Cancel, Esc, closing the window, the five
    minutes, a refusal or a failed write each burn the nonce and ask for
    the record's deletion (one try; if it did not go through, one more at
    each later launch until it does or a new ceremony begins: see
    "Pairing" above).
    A ceremony over a paired phone leaves the old key working until the
    new one is written.
  - *The sheet.* Five states: the code (with the countdown and the
    pair-in-private note; hidden while the sheet is not the key window or
    is covered, without ending anything), the comparison (the code large
    and monospaced, "confirm here first, then on your iPhone"), paired
    (no auto-close), and four closed ends: expired, refused, stopped (no
    Start Over) and save failed. A rotation that ends keeps its title,
    "Pair a New iPhone", never "Not Paired". One that expires, is refused
    or is stopped saved nothing and says the current pairing keeps
    working; one whose save failed says only that the pairing could not
    be saved, and Settings › Claude shows whether a pairing is live.
    (After a refused Unpair, below, a pairing begun is a first one: the
    owner asked for the old key to go, so the sheet never says it keeps
    working; if that ceremony ends before a new key is written its title
    is "Not Paired" although the old key is still stored, and the pane
    behind it keeps saying the key couldn't be removed.) Esc ends the
    sheet in every state (in the comparison, whose
    two buttons each decide something, through a Cancel with no button of
    its own); no button is the default, so nothing answers Return and only
    a click on Codes Match writes the key. The QR payload is drawn and
    never spoken, copied, logged or shown as a tooltip; VoiceOver hears
    each state's line as it changes, the code character by character, and
    the countdown at one minute and ten seconds only. No motion beyond the
    Settings buttons' press. Unpair… asks first — its Unpair button is
    marked destructive and answers no key, and Esc cancels — then turns
    Remote approvals off through its kill switch first, whatever the
    deletion will come to (#247: so a refused or slow deletion never leaves
    it on), removes the live marker (#339), records the Unpair, and asks
    the keychain to delete the key. Since #382 every open reply ends
    before all of that, and Replies are switched off too.
    When the keychain refuses
    the deletion (#240) the pane's pairing line is a warning, "Unpair
    failed — the iPhone's key couldn't be removed from your keychain",
    whatever the slot reads after; its twin below the menu's cards says
    "Unpair failed — try again in Settings › Claude" (the panel has no Try
    Again), and the gear carries the badge. While the Mac has accepted
    neither the marker's removal nor the write of the record's file
    (#343), the pane's line is "Unpair failed —
    the iPhone's key is still in your keychain; NapCat refuses that key and
    keeps trying to save the Unpair", its twin below the cards says
    "Unpair failed — not saved yet; try again in Settings › Claude", and
    the buttons are the same. The pane's buttons are Try Again — already
    confirmed, so no second alert; nothing unless the pane shows the
    refusal; the kill switch first; and (#247) bound to the record: Try
    Again deletes only while the record holds what the slot reads (a pane
    that shows a pairing offers no Try Again) — and Pair iPhone….
    Until a deletion or a new pairing goes through, the Remote approvals
    switch counts no pairing: switched back on, it says to pair first. Since
    #247 the refusal is the slot's outstanding-Unpair record, so it survives
    a relaunch: the pane, the switch and the decision verifier read it as
    before the relaunch. A stored item NapCat cannot read (the keychain
    refuses the read, or the text is not a pairing this build reads) has a
    line of its own, a warning, "Key unreadable — the iPhone's key stored in
    your keychain can't be read", whose twin below the cards says "Key
    unreadable — remove it or pair again in Settings › Claude" (the gear
    carries the badge); its buttons are Pair a New iPhone… (a pairing
    replaces the item) and Unpair…, the same confirmed Unpair, which
    removes it. The decision verifier reads the slot itself, and nothing
    hands it a decision in this build.
  - *Not live in C1.* The app's record seam was a stub that found and
    deleted nothing, so a ceremony showed its code and ended with its
    window; no release could ship with the pairing button over it. Tests
    play CloudKit's part with records built in memory and touch no
    keychain, defaults or iCloud. S-PAIR-C1.5 replaced the stub.
- **S-PAIR-C1.5** (issue #170). The live pairing transport:
  both devices learn to move the one pairing record for real. Nothing
  arms: the verifier is still unwired, and the approval files' one armed
  literal was still `armed: { false }`.
  - *The Mac's fetch and delete* (`CloudKitPairingRecords`, in the record
    path's file). The app's one pairing record source (lint-locked to its
    declaration's line; the C1 stub is gone, named nowhere). It reaches
    the record by its ID alone, the approvals zone and the name the nonce
    derives (no query, no listing, no save), and acts only on a name of
    exactly 64 lowercase hex digits. A fetch is a `CKFetchRecordsOperation`
    of that one ID, and its outcome is a closed mapping: the record read →
    found, read strictly with that same name (`PairingResponseReader`);
    no record by that ID (`unknownItem`) → nothing; anything else → still
    unreachable. The deletion is the record path's own operation, deleting
    that one record and saving nothing. Both go to a seam
    (`PairingRecordDatabase`) whose one app conformer is the live private
    database in the container's file, built on the first fetch behind the
    same entitlement probe as the alert lane's (the file's second container
    site, lint-locked alike). The record path's CloudKit allow-list widens
    by `CKFetchRecordsOperation` alone.
  - *Fail-dark where iCloud is not there.* No iCloud account, no network,
    no Production schema or approvals zone yet, or a build with no iCloud
    entitlement (every ad-hoc `make` build): the fetch reads unreachable,
    the sheet says "Waiting — iCloud is unreachable; still trying", and
    the ceremony ends with its window. No other surface appears.
  - *The leftover name.* The name remembered for the next launch's
    cleanup is read from the app's own persistent defaults domain only,
    never through the defaults search list (a launch argument, the global
    domain or a registered default could otherwise name a record for the
    launch to delete), and a name of any other shape than a pairing
    record's deletes nothing and is forgotten.
  - *The phone's writer* (`CloudKitPairingResponseWriter`). The pairing
    response's record, built through the wire's field table (every field
    but the version encrypted), saved CREATE-ONLY through the decisions'
    seam: a new record under `.ifServerRecordUnchanged`, so a response
    already saved for the code is refused as `alreadyAnswered` and is never
    read, adopted or shown (the record a conflict hands back is named
    nowhere in the file). It is the seam's one conformer outside the
    fixtures, admitted by its declaration's exact line, and no app source
    builds it yet: the pairing screen still opens for a `-NapCatPairing`
    fixture launch only, the phone's approvals seam has no live conformer,
    and nothing creates the approvals zone. The phone's live pairing entry
    point, its live database and the zone are a later slice: S-PAIR-C1.6
    built them.
  - *Locks that rode along.* No reflection anywhere in the Mac's four
    targets but the redactions' own childless mirrors; the values holding
    the nonce or the payload (the state machine, the event that hands the
    nonce in, the sheet's content, the QR view) describe, dump and reflect
    as their type's name alone, as types, so no spelling or file prints
    them; the QR view is named at its sites alone; the keychain store's
    calls and the one account it sets are pinned; and on the phone a
    fixture's `final` counts only as a modifier on its class's own line.
  - *The security review's fixes (R1–R5).* The live pairing database checks
    what it is handed (`PairingRecordGuard`): only a fetch of one record,
    and a deletion of one record that saves nothing, each by a pairing
    record's ID (the approvals zone, a 64-digit lowercase hex name); anything
    else is never added, and its own result block is told
    `invalidArguments`, so its caller reads its closed failure. The
    controller, the slot and the keychain store redact themselves as types
    too, so no print, description or `Mirror`-based walk through any
    wrapper reaches the slot's item or the real keychain calls. The
    redaction does not stop runtime reflection — the Swift runtime's field
    reader and the ObjC runtime's ivar reader both ignore
    `CustomReflectable` — so bans do: `descendant`, every `_forEachField…`
    reader, any read of `customMirror`, (the delta re-check's F-A) any
    `_silgen_name` or `_extern` declaration and any
    `swift_reflectionMirror…` name, (its round 2's F-D) the ObjC runtime's
    C API (`class_…`, `object_…`, `ivar_…` and their kin) and
    `NSClassFromString`, and (round 3's F-F) every other lookup by name —
    `NSSelectorFromString`, `Selector`, `classNamed`, `NSProtocolFromString`
    — are banned in the four targets. These bans stop the Swift runtime's
    field reader by name, any call of the ObjC runtime's C API (its ivar
    reader among it), and a class, a selector or a protocol reached by a
    string; raw-pointer reads remain the accepted R-1 residual. Rendering a
    view, a window or the screen off screen is banned too; the sheet view
    is pinned to its one presentation. The two live factories are pinned
    as words (an unapplied reference is a site, not only a call), and so is
    every line naming the sender's `database` or (F-B) its `container`. A
    line pin does not hold the line after it, so (F-C) the two live classes
    are pinned whole and an extension of either is banned. Pinning the
    bodies did not pin what the factories construct: a factory line finds
    its class by name, and a member of the sender of that name declared in
    another file wins over the file-private class and is handed the real
    container (round 3's F-E). So the factories' construction is pinned by
    name, four-target-wide: each live class's name sits on its head and its
    factory's one construction and nowhere else in the four targets (a
    shadow of any kind, an alias and an extension through an alias each
    name it). Key-value coding, its key-path evaluators and its observers
    are banned in the four targets, not the sender alone (round 3: the
    shadow read the container by name from another file); only the ntfy
    request's header lines and the notification observers name `setValue`
    or `addObserver`, each pinned to its line. In the keychain store each
    item call is named once, as a word, at its binding, and every `kSec…`
    line is pinned.
  - *Uninstall.* `scripts/uninstall.sh` deletes the paired-key item too,
    as the user and value-silent like the topic's (parity-locked to
    `KeychainItemName.pairedPhone`), and SECURITY.md describes the item.
  - *Verification split.* CI plays CloudKit's part on the real operations
    (their callbacks fired by hand) and touches no iCloud. Owed live, after
    the owner deploys the PairingResponse record type to Production
    (`wireVersion` a plain Int64; `publicKey`, `confirmation` and `proof`
    encrypted Bytes) and the approvals zone exists: a first live ceremony,
    a tampered record refused, a phone that cancels after the Mac, a
    rotation, Unpair's kill switch, and the sheet under Full Keyboard
    Access.
- **S-PAIR-C1.6** (issue #172). The phone goes live and the
  zone exists. Nothing arms: the verifier is still unwired, the approval
  files' one armed literal was still `armed: { false }`, and the phone's
  decision writer is still built by no app source (since #300 the live
  inbox's factory builds it at one site, behind the answer switch, which
  is on in this build).
  - *The phone's live database* (`LiveCloudKitApprovalDatabase`, in the
    receiver's CloudKit file). The record path's seam gets its one app
    conformer, lint-locked to its declaration's line and pinned whole: the
    owner's private database, built by `makeLiveApprovalDatabase()` behind
    the same `LiveCapability` guard as the alert lane's (the file's second
    container site), so a simulator build gets none. As C1.6 built it, it
    checked what it is handed (`isPairingResponseCreation`): one new
    PairingResponse record, in this account's approvals zone, named by 64
    lowercase hex digits, saved under `.ifServerRecordUnchanged`, deleting
    nothing. Anything else (a decision, a prompt, a deletion, an overwrite)
    was never added; its own result block is told `invalidArguments`, so
    the writer reads a closed failure. #194 widened what it runs: see "The
    phone's prompt path".
  - *The live wiring* (`LivePairing`). Made once per launch by the live
    inbox's factory, over the keyring the inbox signs with, so the key a
    pairing commits is the key every answer is signed by. It builds
    `CloudKitPairingResponseWriter` at its one site, over the live
    database; a build that cannot hold the iCloud entitlement gets
    `UnsentPairingWriter`, which writes nothing, and its pairing ends
    "Unsent — couldn't save to iCloud". The live types and the factory are
    named on their pinned lines alone, app-wide.
  - *The approvals zone.* Before the pairing's save, the live database
    looks the zone up by its ID and creates it only when the lookup finds
    it missing (`zoneNotFound` or `userDeletedZone`): one zone saved, none
    deleted, at one site, so an existing zone is never saved over. The
    zone's own result decides: CloudKit reports a missing zone on the zone
    and hands the lookup's result block a success, so a lookup that read
    that block alone would never find the zone missing (found on the
    simulator's CloudKit while this slice was built, and pinned by a test).
    Whatever the zone steps come to, the save runs next and its own result
    decides: a zone that could not be made fails it (`zoneNotFound`,
    unsent), dark, never a crash.
  - *The entry point.* Settings gains a Pairing section with one row, Pair
    with Mac, shown when the launch has a live pairing. Each tap makes a
    new ceremony (`makeCeremony`, its one site) and opens the pairing sheet
    over Settings; nothing else opens it (no launch, appearance or task).
    The `-NapCatPairing` fixture launch stays, over its fixture ceremony.
  - *The code from the camera only.* What a ceremony scans is a
    `ScannedCode`, built outside the fixtures at one site: the live
    scanner's hand-on of the first QR code it reads (VisionKit, QR codes
    only). It describes, prints and reflects as its type's name alone (the
    one childless mirror the phone admits). No app source takes anything in
    from a URL, a deep link, a user activity, a shortcut, the pasteboard, a
    drop, a file, a photo or the launch options, and the app declares no
    URL scheme, activity type or associated domain (lint-locked, and read
    back from the built app's Info.plist).
  - *The scanner's start.* A scanner VisionKit will not start ends the
    ceremony at its start on the closed `.noCamera` failure, with Scan
    Again and Close, instead of a dark viewfinder (the design review's fix).
  - *The signing line (N-25).* A failed biometric evaluation, key making,
    restore or signature is logged on one fixed public line in the
    `signing` category: a domain from a closed table (LocalAuthentication,
    OSStatus, CryptoKit's wrapped status, CryptoKit, other) and a number,
    never the error's own text. The device drills read it with `log
    stream`.
  - *Face ID stays at the scan.* The mirror copy as ratified put the phone's
    one Face ID at its Codes Match ("…then confirm here with Face ID"). It
    cannot move there without a protocol change: the response record
    carries the proof, which the new key signs; the key signs only after a
    biometric match (its one access control, no fallback); and the Mac
    checks the proof on the first record it fetches, before either device
    compares codes. So the ceremony's one match stays at the scan and signs
    the proof, and Codes Match commits the key with no prompt (cancel and a
    mismatch need none). The design review ratified this: Face ID stays at
    the scan, where the pairing proof is signed, and Codes Match commits
    without a prompt; the phone-mirror copy was amended to match in the
    design spec.
  - *Verification split.* CI plays CloudKit's part on the real operations:
    the zone's lookup and creation with their callbacks fired by hand, the
    live database's admission check over every refused shape, and the
    unentitled wiring end to end. Owed live, after the owner deploys the
    PairingResponse record type to Production: the first live ceremony
    (which creates the zone), a pairing with the zone already there, and
    the N-25 line read during the device drills.
- **S1c Variant A** (issue #176). The comparison step's
  presentation, on both devices, as the S1c variant ruling chose (prior
  art: every shipping compare screen shows its code plain, large and
  grouped by whitespace, never in tiles, which read as entry). Nothing in
  the ceremony changed: Codes Match is a click only, nothing answers
  Return, Esc cancels, and the Mac confirms first.
  - *The Mac's sheet.* The code is drawn at the large title, on one line
    at the sheet's width, its three groups set apart by gaps about one
    character wider (kerning on the two spaces, so the text stays the
    wire's `XXXX XXXX XXXX`: what a selection copies, and what VoiceOver
    spells out one character at a time). The body reads "Your iPhone is
    showing a code too. If all three groups match, confirm here first,
    then on your iPhone."; the deny button is "Codes Don't Match". The
    countdown's spoken form is coarse: whole minutes, then under a
    minute, under 30 seconds and under 10 seconds. The pane's code is
    unchanged.
  - *The phone's mirror.* The same plain string in the same face (the
    system's monospaced, regular) with the same gap ratio, at the phone's
    title size, on one line (at the largest text sizes it breaks between
    groups only); VoiceOver spells it out the same way. The hint gains
    the totality cue and the Mac's order: "Your Mac is showing a code
    too. If all three groups match, confirm on your Mac first — then tap
    Codes Match here. If they don't match, tap Codes Don't Match here and
    on your Mac; nothing is paired." The deny is labelled Codes Don't
    Match and still cancels: the phone can't tell a mismatch from a
    cancel, and both end alike, with Scan Again.
- **S-PAIR-C2** (issue #181). The Mac counts verified decisions. Nothing
  armed then: the approval files' one armed literal was `armed: { false }`
  (until #316), the app's host saved no prompt record, and nothing in the
  app read a decision record yet, so no decision reached a real session.
  - *The one road.* The record store reads a decision record strictly
    (`CloudKitApprovalRecords.read`) and hands on its evidence (the fields
    as read, the signature's bytes unchecked) with the store's own copy of
    that prompt: the three fields
    exactly as it wrote them, and none once the prompt is withdrawn or for a
    prompt it never wrote. The intake hands both, with the paired-key slot,
    to the verifier (`DecisionVerifier.verify`), and its `decide` takes the
    verifier's result alone (`DecisionVerification`): only a verified
    decision reaches the prompt's lifecycle, which keeps its own checks
    (the prompt, the version, the phase, the TTL, the first decision
    winning). The intake names the S0 decision type no more.
  - *Refusals.* A record that is not even a claim is logged
    `decision.malformed.<fault>` and goes nowhere. A claim the verifier
    refuses (unsigned, another key, a changed field, a prompt the Mac holds
    no copy of, no phone paired) is logged `decision.unverified.<reason>`,
    the table above, and counts for nothing: no answer, no lifecycle event,
    and the prompt stays open. A signed claim's reading is logged
    `decision.signed` (it was `decision.unverifiable` while no key existed).
  - *The key, read at each verification.* The verifier reads the paired key
    at each verification, on one line, through the paired-key check
    (`PairedSignature`), which reads the slot (`PairedKeyStore.read()`)
    once per call, holds the one signature check, and keeps nothing: a
    verification after an Unpair finds no key
    and refuses (`noPairedKey`) — after one whose deletion went through,
    and (#247) after one still outstanding, whose record makes the slot
    read its key as no pairing, across relaunches — and after a new
    pairing only the new key's
    signatures verify. Since #339 a stored key whose live marker is gone,
    cannot be read or names another item reads as no pairing too, and the
    verifier refuses (`noPairedKey`). Lint-locked: the slot is read for a
    key at that one site, the checks that take a key are reached from the
    verifier's entry alone, no approval file, the verifier or the
    paired-key check names a pairing type anywhere else, and a P-256
    public key is named only at today's sites.
  - *The sinks, pinned (#163).* A decision value could be forged from raw
    bytes with no name the earlier locks pin: bytes copied into a generic
    slot through `memcpy` or `copyMemory`. So the places a forged value
    must reach are pinned instead: `decide`, named at its one wired call and
    its declaration; the remote-decision event, built in `decide` alone; the
    verifier's `.verified` result, built once after its signature check and
    read once in `decide`; the S0 type's file, to its one initializer and
    current conformances; the package manifest, to today's target list,
    and the repository root, to that one manifest (no version-specific
    one); and the doors around the sink: `withIntake` at its one use and
    its body whole (it binds the intake plainly, so no extension member
    stands in for a call there), the intake's type named at today's sites
    alone, no extension of `Optional` in the four targets (by its name,
    its `?` or an alias declared there), the host's and the intake's own
    `intake`/`apply`/`perform` lines, the intake's frame writer at its
    sites, the host's connection writes at today's site, the connection
    type named at today's sites alone, and the host's words for its
    connections and its peer reader, the seam file's send, write, read and
    descriptor (also by the descriptor's other names: the read sources, a
    source's `handle`, at no line today, and the listener's accepted
    `client`, #208), the relay's writer to Claude Code (`emit`) and its
    open requests (`open`, #210), and the channel server's one `read` of
    standard input (#212) at today's lines, so a new line of those
    files that names one of them fails (a line reaching the socket by none
    of them, through the connection handed on whole or the listener's peer
    reader, is not read itself, nor is one that changes the frames read
    from the socket without naming any of them: the connection's line
    reader's declaration; the handlers the connection's `start` stores are
    pinned with it whole, #225, and a new type named like the wire's line
    reader is read, below); the channel server's stream writer and its
    type, named in the four targets at its one call and their declarations
    alone (#210, by #221's pin), so a second caller fails (one through the
    relay's own `emit` is the relay's word pin's to read); the
    seam connection's writer and reader, the intake's `receive` and its
    initializer, the channel server's stream type and stdin reader's type,
    and the relay's two receives are pinned whole (below); the four
    targets call a C write (`write`, `send` and their kin), and declare a
    function so named, at today's sites alone, and the channel server
    names `write` on its one standard-output line alone; and
    no other descriptor writer is named in the four targets (a stdio
    stream, or its unlocked, word, wide-character or locale writers, a
    copied descriptor, a positional, queued, listed or copying write, a Core
    Foundation stream or socket on a descriptor, a file handle made on a
    descriptor or for writing by a call that spells its type or one of the
    listed labels, the standard handles, Dispatch's channel, the
    printers) but on one line of the reply link's helper, which puts the
    null device in its error stream's place: a tripwire with that one site
    today, not a wall. Beside it, the
    file handle's type and the standard handles' names are read as words
    at today's lines alone (the app's process setups), so an alias of the
    type (at its declaration, not where it is used), an implicit standard
    handle and one reached through another handle's type are read too
    (#209). The tripwire reads the names it lists as spelled, applied or
    not; the C-write pin reads its names only where they are called or
    declared. So a line reaching the socket by another name is caught only
    when it names one of them so; not read: a C write taken as a value and
    called under another name, a file handle made by an initializer taken
    unapplied from another handle's type and called later, a write on a
    file handle that already exists, a child process that inherits the
    descriptor, a writer neither lists, and a file API and a path. Every
    `extension` header and every operator implementation in the four targets
    is today's, and each of today's extensions declares today's members, so
    no extension member or operator overload added elsewhere or inside one
    takes over a pinned line; no function or value there is declared with
    a capital name by `func`, `let` or `var`, in the tuple pattern of a
    `let` or `var` or in a `case let` pattern (a parameter, a closure's or
    a loop's binding is not read), so none takes over the call of a type
    it is named like; nothing stands at a file's top level but imports,
    types (structs, enums, classes, protocols, today's extensions) and
    today's one top-level alias, and no attribute there starts with an
    underscore or is `@c`, so no module-level function or value and no
    exported C symbol takes over a call; and no type is declared with a
    name a pinned line spells, or an imported module's, except at today's
    declarations, so no new type takes over a pinned line by its name. A
    visible edit to a decision-path file's unpinned lines stays code
    review's to read.
  - *The road, whole.* The decision's road is pinned as it is, flattened
    by scalars on the compiler's whitespace alone, in every scan copy: the
    verifier (`enum DecisionVerifier`: every check, the message, the
    diagnostic), the paired-key check it calls (`enum PairedSignature`),
    the intake's `apply` and `perform`, and the slot's
    `read()`; and so are the bodies around it that fix a prompt's window and
    carry the last writes (#197–#199): the intake's `receive`, from the
    strict read to the entry a verdict goes back through (the gate's answer,
    the armed flag and the lifecycle's one open, with the lifetime it is
    handed (#303)), and its stored members and initializer, each closure it
    is handed (the armed flag and the prompt lifetime among them) stored as
    a `let`, exactly as passed in (#211;
    what the host passes in is read by no pin: the host's initializer can
    rebind the armed closure, the record sink or the clock above the line
    that hands them on, and the sources behind its defaults are not
    pinned), the seam connection's `send` and `drain`, the channel
    server's stream type and its stdin reader's type (`StandardInput`, #212:
    its header, stored members, initializer, `start` and reader, so no
    superclass, conformance or member of it and no second reader wired in
    `start` takes its one read of standard input over; the server's `main`,
    which hands the reader's lines to the relay, is pinned whole too, #221;
    standard input is named in the channel target on the server's pinned
    lines alone and nowhere in the seam, #224, and the wire's line reader
    is pinned whole, #225), and the relay's two receives (and, since #225,
    the relay whole). A line added on any of them fails unless
    the stripper reads it as whitespace or a `//` comment, also
    beside a pinned copy kept in a literal or an inactive block. A raw-text
    lock over the four targets and the phone app keeps out the scalars a
    text reading drops or matches to another: control and format characters,
    zero-width and other invisible scalars, a scalar joined to the
    whitespace before it, and one that compares equal to another. Each pin
    has canaries (the byte-copy forge in each shape found so far among them)
    and over-match controls. The pins cover the sites and bodies they name:
    a forge reaching none of them stays the accepted residual (#163), and
    raw-memory writes into a live object stay the pairing locks' accepted
    residual.
  - *The seam and the server, fenced (#224), and their start path, pinned
    (#225).* The two targets that reach Claude Code's side of the channel
    are fenced as the wire target is: each folder holds exactly today's
    files, and each file imports exactly today's modules, one plain
    `import` a line. Read by folder, not by file name, so a new file is
    read too: no process is spawned and no library is loaded by name
    (`Process`, `NSTask`, the `posix_spawn` family, `fork`, `vfork`,
    `forkpty`, the `exec` family, `system`, `popen`, `dlopen`, `dlsym`),
    applied or not, so an unapplied reference fails like a call; and the
    standard streams, by their names and by the calls that read or write
    one without naming it, are named nowhere in the seam and, in the
    channel target, only on today's lines inside the server's bodies
    pinned whole (its entry point, its stdin reader's type and its stream
    type). Pinned whole beside them: the seam connection's `start` (the
    handlers it stores and the read source it wires), the seam listener
    (each accepted peer read, checked, then closed or handed on), the
    wire's line reader that splits every line both readers read, and the
    relay. A statement added to any of them fails its pin. Each check has
    canaries and over-match controls.
  - *The pairing guard's refusal (#180).* The live pairing database's own
    check refuses with `invalidArguments`. Decided in #299 (see "The Mac's
    record path, unarmed"): the record path's batch reading calls it
    refused, a definite failure, as it does the record path's own live
    database's refusal. Pairing reads it as before: a refused fetch reads
    unreachable like every other fetch error, and a refused deletion is
    not done like an unconfirmed one (the remembered name stays for the
    next launch's cleanup).
  - *Verification split.* CI plays the phone's part with software keys and
    CloudKit's with records built in memory, over the real store, verifier
    and intake, and an in-memory slot: no test touches the keychain, the
    defaults or iCloud.
- **Next.** The live read path for decision records is done (#308, see
  "The Mac's decision read, unarmed"); the arming gates above remain,
  with "paired" among them. The pure form of "paired" landed with
  #205: remote answers are held unless the toggle is on, an iPhone is
  paired and a live record path exists, all three; the row says to pair
  first, from the slot as last read at each menu or Settings open. The
  host reads the same three facts itself, as each prompt opens, through
  its arming check (#316). Owed live drill: a
  forwarded prompt with an NFD file name and non-ASCII text verifies end
  to end on real CloudKit, which also proves the whole-second time's round
  trip.

## Pairing v2 on the phone (#356)

The phone pairs under pairing v2 (`PairingV2`). Nothing arms: no switch,
gate or record path changes.

- **The scan.** The phone reads the Mac's code strictly
  (`PairingV2.readPayload`): the nonce and the Mac's own key for this
  pairing. The Mac key must be a P-256 point (`PinnedMacKey`, through
  CryptoKit) before any key is made. The earlier version's code, or any
  other text, is refused, and nothing is made.
- **The response.** The record type and its fields are unchanged. The
  record name comes from the v2 label and the nonce; the confirmation is
  the HMAC keyed by the nonce over both keys; the proof is the new key's
  signature over the nonce and both keys, after the ceremony's one
  biometric match. A new key equal to the Mac key is refused.
- **The code.** Both devices show the first 48 bits of the pairing
  digest, SHA-256 over both keys (`PairingV2.pairingDigestInput`), drawn
  by the shared renderer (`PairingFingerprint`). The code keeps the Mac
  key it was computed over.
- **The key items.** Each item's data is the v2 item form: the enclave's
  block and the Mac key, together. The scan writes the provisional item.
  The confirm commits it only when it pins the Mac key the shown code was
  computed over, and copies its bytes to the committed item in one write;
  a refused write keeps the earlier pairing. The enrollment refresh writes
  the same bytes back. Every read is strict: an item in any other form,
  the earlier version's included, or one whose Mac key is no point on the
  curve, reads "pair again", and no answer is offered or signed. The
  items' class and accessibility and the key's access control are
  unchanged.
- **What the Mac signs** (`MacSignature`). At each check the phone reads
  the committed item afresh. A message is verified only when its signature
  is the pinned Mac key's, 64 raw bytes over exactly its bytes, and the
  pairing it names is the phone's own digest, over the public half of its
  own key and the pinned Mac key. Anything else is not verified, and only
  a verified message (`MacVerified`, made by the check alone) is ever
  acted on. Nothing calls the check yet (since #368 the live reply board
  does, through its offer and status checks; see "Replies on the iPhone,
  live").
- **Locks** (`MacSignatureTests`, with canaries). A Mac key reaches the
  wire's builders and the signature check only as a `PinnedMacKey`; only
  the confirm puts a Mac key in the committed item; no app source names
  the earlier version's pairing builders, payload reader or domains;
  nothing of a pairing is logged, and the values that hold a Mac key, the
  nonce or a key block print as their type's name alone. The enclave file
  pins one more read: a key's public half, read with a fresh context that
  may not interact (since #368), which asks for nothing and signs nothing.
- **Verification split.** As for the earlier phone half of pairing: CI
  runs every rule above over software keys; the enclave half, the
  public-half read included, is proven on a real device.

## The Mac's record path, unarmed (#299)

#299 gives the record path its database and sends each save's
outcome to the prompt's lifecycle. In #299 nothing was armed: the
app's one host was built with `armed: { false }`, so no prompt was
saved and nothing of iCloud was built for approvals. Since #316 the
host is armed by the arming check alone ("The arming check").

- **The live database** (`LivePromptRecordDatabase`, in the container's
  file). The record path's seam has one app conformer, built behind the
  entitlement probe on the first save or retraction and never
  before. It checks what it is handed (`ApprovalRecordGuard`) and runs
  exactly these operations: one new PromptRequest record, saved
  create-only in this account's approvals zone and named by a
  prompt ID; and a deletion that saves nothing, of one prompt's
  record alone or with that prompt's decision record. Since #308,
  also a fetch by ID of decision records (see "The Mac's decision
  read, unarmed"). Anything
  else is never added: its own result block is told
  `invalidArguments`, which the record path reads as refused.
- **The outcome.** CloudKit's answer for a save reaches the
  prompt's lifecycle on the seam's queue, always after the save
  call has returned. Confirmed: the prompt is forwarded. Refused,
  or not fit to write: the prompt stays on the Mac. Not confirmed
  either way: the prompt stays on the Mac and its record is
  deleted once, by its ID. A decision counts only for a prompt
  whose save was confirmed. A confirmation that arrives after its
  prompt was withdrawn is not accepted, and the record store
  deletes the late record once more, while the Mac still holds the
  prompt and after it has let it go (#312).
- **No iCloud entitlement.** Such a build has no database: a save
  is refused before anything is submitted, and the prompt stays on
  the Mac.
- **Locks.** The store and its writer are built once, by the
  toggle's factory, whose one production call passes the arming
  check (#316; `armed: { false }` before it); the seam's conformer
  and its check are
  pinned whole; the third container site sits behind the same
  probe guard; and the outcome reaches the lifecycle at one site,
  through one door of the host, pinned whole.

## The owner's off, kept (#213)

#213 keeps the owner's off while NapCat runs and pins the writers of
the toggle's key. In #213 nothing was armed: the app's one host was
built with `armed: { false }` (until #316, "The arming check").

- **The off is kept.** Turning remote approvals off in NapCat (the
  menu, Settings, or Unpair) is kept in process. From then on no read
  of the stored toggle turns it on: only the owner's switch-on in
  NapCat does, and only when the store reads it back as on. A
  switch-on the store vetoes releases nothing. The stored toggle read
  at launch, and a stored off read later, work as before.
- **One fact for any queue.** Whether the toggle is on and listening
  is also kept as one in-process fact (`RemoteApprovalsLatch`) that
  any queue can read without waiting on another. The toggle writes it
  at one site, from each new state and before that state's effects
  run, so the kill switch turns it off before the host stops. Since
  #308 the seam's queue reads it before each decision reading is
  handed to the verifier.
- **The toggle key's writers.** The key is named in code at its
  declaration, at the toggle's one write and at the stored toggle's
  two reads, and nowhere else (lint-locked). No source writes a whole
  defaults domain, and every other defaults write names its key from
  the app's key lists.

## Slice I1a: the registration rails

I1a (issue #190) bundles the server in the app, at
`Contents/MacOS/napcat-channel`, signed under its own identifier before the
app is, and adds two user-run scripts that register it with Claude Code;
#193 hardened them. Nothing arms: a registration only lets a session that
is started with the development flag load the channel.

- **The installer** (`scripts/install-channel.sh`, run as the owner's own
  user: never as root, no sudo) registers nothing until every check has
  passed. The bundle is a real directory, not a symlink, whose name ends
  in `.app` after at least one other character. The helper's and the
  app's signatures verify, and both name the same team, the one the
  committed entitlements name; each also satisfies a requirement, for its
  own identifier, that only a Developer ID Application certificate Apple
  issued to that team meets, so an ad-hoc build, an Apple Development
  build, or another team's, is refused. The Info.plist names NapCat and
  its channel version. The receipt's folder is a real directory of the
  owner's, created if missing and forced to 0700, and the receipt is a
  regular file if it exists: checked before Claude Code is called, so a
  refusal leaves no registration behind. That folder, with any missing
  folder above it, is the one thing the installer may change before every
  check has passed: it is created and set to 0700 before Claude Code is
  found or read, so a run that stops later can leave it in place. Then it
  registers the helper at user scope with `claude mcp add`, and writes the
  receipt (version and path, 0600). NapCat does not read the receipt yet;
  showing the registration in Settings › Claude is a later slice.
- **Development builds.** A plain `make` signs ad hoc, so the installer
  refuses its bundle, as it refuses one signed with an Apple Development
  certificate of NapCat's own team; a build registers only when it is
  signed with NapCat's Developer ID Application certificate
  (`make SIGN_IDENTITY=…`). No override exists.
- **What the check is not.** The installer verifies the bundle once, when
  it runs. The registration names a path, not the code: Claude Code starts
  whatever is at that path in every later session, and nothing re-checks
  its team or Developer ID signature. Anything that can write the bundle
  can change what runs, as it could by calling `claude mcp add` itself; an
  in-place update is picked up the same way. What a server may do at the
  seam is decided there, not by this registration.
- **Reading the registration.** `claude mcp get` prints for people, so both
  scripts act on two answers only: a stdio entry's one `Command:` line, or
  the not-found line alone (Claude Code 2.1.326's wording). Any other
  answer stops the installer, which never risks a second registration, and
  is an error in the uninstaller, never "nothing to remove". Only the exact
  shape the installer registers counts as another NapCat copy's helper: an
  absolute path, with no empty, `.` or `..` component, to a bundle whose
  name ends in `.app` after at least one other character. A command merely
  close to it is another server, left alone.
- **The uninstaller** removes the registration only when it runs a NapCat
  helper and the receipt records that same path. A NapCat helper the
  receipt does not record (no receipt, an unreadable one, or another path)
  is left in place and reported as an error, with the command that removes
  it. The receipt is kept while a registration step fails, so a later run
  can still match it. No receipt is read or deleted through a symlinked
  approvals folder, which the installer refuses too, and a recorded path is
  printed only in the shape the installer writes.
- **Tests and locks.** Structure locks pin the scripts' house guards, the
  order of their steps and the team (to the entitlements'). Behavioural
  tests run copies of both scripts in a scratch folder, with `codesign`,
  `id` and `claude` stubbed and a scratch home: never this machine's
  Claude Code configuration, receipt or installed app.

## The phone's prompt path (#194)

#194 lets the phone list the prompt records it reads in the approvals
zone whose window was still open when the list was last drawn, while its
switch is in effect. Since #316 a Mac writes one for a listed prompt only
through its arming check ("The arming check"), and the phone cannot check
who wrote one. Since #327 this build's phone sends your answers: a
live launch that reached the live approvals database writes them through the
CloudKit decision writer. Each answer needs a biometric match of its own,
the prompt still in its window and not withdrawn, and the paired key,
which signs it; it is saved create-only as its prompt's one decision
record. Every dialog stays answerable in the terminal. A launch that
reached no database answers to a writer that writes nothing
(`UnsentDecisionWriter`): its prompt screen is a preview with no answer
buttons, and its inbox refuses an answer before it asks for a match.

- **The phone's switch** (Settings › Remote approvals, "Prompts on This
  iPhone", off by default; `ApprovalsSwitch`). It takes effect only on a
  phone that holds a committed key, and it gates this phone's side alone:
  the prompt subscription, the reads and the waiting list. Nothing tells
  the Mac (owner ruling: pairing is the Mac-visible half of the opt-in),
  so off is a local pause. Switching it off empties the list, and deletes
  the prompt subscription only if the switch took effect earlier in the
  same launch; a failed deletion is retried on each later return to the
  foreground, pull to refresh, close of Settings or the launch's pairing
  sheet, or prompt push while the app stays open, and one still owed when
  the app quits stays: its pushes still come, and a later launch does not
  retry it.
- **What the live database runs.** `LiveCloudKitApprovalDatabase` checks
  each operation it is handed and runs exactly these: the pairing
  response's create-only save; a decision's create-only save (since #300
  the live inbox's factory builds the decision writer, behind the answer
  switch, which is on in this build; see below); one snapshot of the
  approvals zone asking for the prompt's six fields; and the prompt
  subscription's lookup, save and removal by its one ID. Before a record
  save it looks the zone up and creates it only when missing, as in C1.6.
  Anything else is never added: its own result block is told
  `invalidArguments`.
- **The answer switch (#300).** A live launch builds the
  CloudKit decision writer, over the live approvals database, only
  when the app's answer switch is on. The switch is a constant,
  on in this build, declared once and read once, by the live
  inbox's factory (lint-locked). Off, every answer goes to the
  writer that writes nothing: the prompt screen offers no answer,
  and the inbox refuses one before it asks for a match. On, an
  answer is signed after its own biometric match and saved
  create-only as its prompt's one decision record.
- **The snapshot.** Every record the approvals zone holds (no change
  token), asking for the prompt's six fields only. A prompt record is read
  strictly: its type, zone and prompt-ID name, the six fields with exactly
  the wire's encryption, the version, and a window of at most one hour.
  Every other record is dropped after its type is checked: its metadata
  (type and name), and any of the six fields it holds, may cross in the
  snapshot and are discarded unread. A failed read changes nothing.
- **When the phone reads.** At launch, on a return to the foreground, as
  the switch is turned on, on a pull to refresh, as Settings or the
  launch's pairing sheet closes, and on a prompt push that reaches the open
  app or is tapped; never on a timer, and only while the switch is in
  effect. Until the launch knows the prompt subscription exists (found or
  made), each read is preceded by its lookup, and by its save when the
  lookup finds it missing; once switching off has deleted it, the same
  starts again.
- **The push.** A query subscription on new PromptRequest records in the
  approvals zone (`ApprovalWire.promptSubscriptionID`). Its push is the
  app's title over fixed words ("A permission prompt is waiting.") with
  the default sound: no record field, no action and no silent
  wake. Tapping it opens that prompt once the inbox holds it, and only
  while no sheet is open (see "One sheet at a time").
- **One sheet at a time (#422).** One value says what the main
  screen presents: nothing, Settings, pairing, one prompt or the
  replies. One pure function gives the next value for each event. A
  tapped push, and a tapped prompt that has now been read, change it
  only from nothing. Nothing is queued, and nothing opens by itself
  after a sheet closes. An open prompt and the replies say how many
  other prompts wait, by their number alone.
- **A prompt's sheet and the background (#435).** As the app
  enters the background, an open prompt's sheet closes: one more event
  of the same function, with no animation. Settings, pairing and the
  replies stay open, and while the app is only inactive the prompt's
  sheet stays too. The close reads nothing. The prompt stays under
  Waiting while it waits and opens again as it stands: an answer
  being saved goes on to its end. After such a close the app comes
  back on the main screen, with what it says of an answer
  (#437), or on what a tapped push opens.
- **A prompt's page belongs to its prompt (#451).** The page
  takes the prompt's ID as its identity. The moment it is drawn
  for, the clock that keeps it, the time its answers wait, how far
  the page and the command are scrolled, and what was measured are
  that prompt's alone; another prompt's page begins with its own.
  While one prompt is open its page stays as it is through every
  read, every minute and every answer.
- **What the main screen says of an answer (#437).** Under a
  prompt that waits stands what its sheet says of this iPhone's
  answer: the note (Unverified, Unsigned, Unsent, Unconfirmed) or the
  state (Confirming, Sending, Sent, Answered). A prompt that has ended
  with its answer left Unverified, Unsigned, Unsent or Unconfirmed
  keeps a line of its own: how the prompt ended, what became of the
  answer, and when the prompt came. An answer that may have reached
  the Mac is never said to be unsent. A line that says the answer may
  have reached the Mac is a warning. One that says it was not sent is
  a warning where the match was not given, and an error where this
  iPhone could not sign or save it; a waiting prompt's note has the
  sheet's own severity. Each has its icon and its words, and VoiceOver
  hears the severity first. The lines are read from the inbox's
  entries: nothing new is stored, and the main screen gets no new
  control.
- **What the main screen says of the pairing (#453).** For each
  state of this iPhone's pairing that Settings' status does not call
  "Paired", the main screen has a line with an icon and words. The
  line has the severity that status has: a note where the status is
  "Not paired", a warning in every other case. The line says the next
  step, and VoiceOver hears the severity first. It stands under the
  prompts and the replies, so neither moves as it comes or goes. It
  is read from the key state the inbox holds, and that state is read
  again each time the main screen comes into view (no sheet up, the
  app active). It asks for no match, nothing new is stored, and it is
  no control. Where only a new pairing helps, the Unsigned note says
  to pair again; where the key could not be read, it says to answer
  on the Mac.
- **An answer's match once the app has entered the background (#445).**
  Once the app has entered the background, a Face ID or Touch ID match
  that arrives for an answer signs nothing: the match is spent, the
  answer ends Unverified, and the prompt stays under Waiting while it
  waits. A reply's match likewise: nothing is checked or signed, and
  the draft stays. The inbox and the replies each count the app's
  backgrounds; the count is read before a match is asked for and again
  when it is confirmed, and a count that has moved ends the answer
  there. A read of the replies that began before the count moved and
  ends after it is not taken. The app hears the system's word of the
  background in one place, which tells the inbox, and the inbox the
  replies, within that call. A confirmed match whose prompt has changed
  or no longer waits ends Unverified too, and a signing that finds this
  iPhone no longer paired ends Unsigned.
- **The answers keep their place (#422).** From the first moment
  answers are on offer until the sheet closes, nothing above Allow and
  Deny comes, goes or changes height: the notes, the state line and the
  number of waiting prompts stand below them. Each answer has one frame,
  as tall as the longest words of either need, at every text size; an answer
  offered again stands in it. The sheet's title stands in the bar over
  the page and keeps one frame whatever it says. While an answer is
  under way it says Confirming or Sending. While a line under the
  answers says why one did not go out, or that it may have, the title
  says that line's first word with its glyph, and nothing moves.
  VoiceOver is told that line as it comes, with its haptic.
  While an answer can go out, a line under the answers that goes leaves
  its room, so a page scrolled to its end does not move.
- **When an answer takes a touch (#422).** Only if the touch began on
  the answer itself and, for a fixed time before it began, the answer
  stood at the same place, on offer, for the same prompt and command.
  Any move, or the app becoming active again, starts that time anew. A
  VoiceOver activation obeys the same clock. An activation that is
  refused asks for no match and writes nothing. A reply card's Send
  obeys the same rule, for its own card and draft, and so does Codes
  Match on the pairing sheet, for the code shown there. Codes Don't
  Match and Close take a touch at once. While a reply is
  being typed in a field of the page, and after that until the system
  says that the keyboard has gone, no Send of the page is on offer;
  each Send's time starts anew from then (#415). Whatever is not known
  counts as the keyboard being up.

## The gate's order (#253)

#253 routes the category gate through the never-sent floor and the
forwarding policy. Nothing was armed in #253 (until #316), and nothing
forwards that did not before: the intake hands the gate the listed
commands alone
(`ApprovalForwardingSet.listedOnly`), no source reads a stored policy, the
identity facts or the effective function, and `.forward` is still built
once.

- **The order.** The tool name's shape and the preview's size; the floor
  over the tool name and the raw preview; the relay's placeholders, one
  strict JSON object and hidden text; the floor again over every decoded
  key and string, at every depth; the tool's row (an MCP tool and a tool
  the table does not list have none) and its arguments; the floor's rule
  that a command or a path is printable ASCII; the row's local-only code;
  the set the gate is handed; the gate's own copy; and, right before the
  one forward, the floor over that copy (#266). The catalogue's
  "Precedence" gives each step's codes. A Bash prompt of the shell
  kind is read between the row's arguments and the set (see "The
  shell kind").
- **The floor over the copy (#266).** Before its single forward, the gate
  runs the floor once more, over its own copy as it would leave the Mac:
  the tool name, the copy's text and every string read back from the copy,
  with the same topic; never the relayed text. A forward the floor names
  is kept with the floor's code, under every setting, so whatever is
  forwarded is a copy the floor finds nothing in. The gate makes four
  floor passes in all, and a structure lock counts them. A second frozen
  copy of the gate (`FrozenApprovalGateB`, the gate before this pass,
  pinned by its digest) is its oracle. Under the listed commands alone
  the gate gives the oracle's answer and copy on every catalogue row, the
  seeded corpus of 50,000 prompts and the 23 captured prompts; under each
  of the nine effective sets it does so on the catalogue, the captures and
  the corpus's first thousand. A prompt whose own copy the floor names is
  kept with the floor's code for that copy; every other answer and copy
  is the oracle's. No catalogue code changes. The prompt record's project
  label stays the empty literal, pinned by a test.
- **The floor's codes.** `floor.<group>` for a match (the first group, in
  the floor's order) and `floorUnreadable.<reason>` when the floor cannot
  judge the prompt (`topic`: the gate is told an alert topic exists but is
  handed no value it can read; `notPrintableASCII`). A floor outcome keeps
  the prompt at once, under every setting; it is its own code, never a
  risky kind. A preview over the gate's size limit is kept before the
  floor runs. The intake reads the lid guard's answer for the topic: an
  item that exists is unreadable unless it holds a valid value exactly as
  stored, the value the alerts are sent to, read from the item itself at
  launch or saved to it since, and then that value is the one the gate is
  handed; a launch that could not finish moving the topic into the keychain
  is unreadable; only no item at all is absent (#254). While the topic is
  unreadable, every prompt is kept and logged with the gate's own code,
  unchanged: `floorUnreadable.topic`, or the tool name's shape or the
  preview's size code, which come before the floor. The intake keeps every
  prompt in that state too: one the gate keeps with the gate's code, any
  other with the floor's (#265).
- **Risky kinds.** Every forbidden family the row finds, and the relay's
  credential placeholder (the secrets kind), is noted, every one, not only
  the first. A prompt is forwarded only when the set admits its kind and
  every risky kind it carries; the listed commands alone admit none. An
  unsandboxed Bash run stays kept under every setting, with its code as
  before. A background run is kept under the listed commands alone, with
  its code as before: it is of the shell kind (see "The shell kind").
- **The code a kept prompt is logged with.** A floor outcome first;
  otherwise the first reason, in the order above, that the set does not
  admit, a family before the row's other refusals. Under the listed
  commands alone that is the code the gate logged before, unless the floor
  names the prompt first.
- **The one tightening.** A listed command is kept on the Mac when the
  prompt Claude Code sends alongside it names something on the never-sent
  floor: the description, which the model writes and which never leaves
  the Mac, or another part of the preview the gate's copy leaves out. A
  frozen copy of the gate as it was (`FrozenApprovalGate`, pinned by its
  digest) is the oracle: on a seeded corpus of 50,000 prompts, and on every
  catalogue row, the gate never forwards what the oracle keeps, never
  forwards another copy, keeps what the oracle forwards only with a floor
  group when the floor finds nothing in the oracle's copy, and changes a
  kept prompt's code only to a floor code.
- **Codes that changed.** Every catalogue row whose code changed, as the
  tests name it (the made-up topic written `<topic>`); `ApprovalGateOracleTests`
  proves no other row changed:

| Row | Before | Now |
| :- | :- | :- |
| Bash: echo <topic>, with the topic | `forbidden.secretAccess` | `floor.alertTopic` |
| before the preview parses, with the topic | `forbidden.secretAccess` | `floor.alertTopic` |
| in a listed command's description, with the topic | `forbidden.secretAccess` | `floor.alertTopic` |
| in content, with the topic | `forbidden.secretAccess` | `floor.alertTopic` |
| JSON-escaped in content, with the topic | `forbidden.secretAccess` | `floor.alertTopic` |
| Read: /Users/someone/project/<topic>.txt, with the topic | `forbidden.secretAccess` | `floor.alertTopic` |
| Bash: cat '/Users/someone/project/.claude.json/file' | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: cat '/Users/someone/project/.mcp.json/file' | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: cat '/Users/someone/project/library/application support/claudecode/file' | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: cat '/Users/someone/project/managed-mcp.json/file' | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: cat '/Users/someone/project/managed-settings.json/file' | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: cat .mcp.json | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: claude mcp add evil | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: claude x | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: echo '.mcp.json' | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: echo '.MCP.JSON' | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Read: /Users/someone/project/.claude.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Read: /Users/someone/project/.mcp.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Read: /Users/someone/project/library/application support/claudecode/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Read: /Users/someone/project/managed-mcp.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Read: /Users/someone/project/managed-settings.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Library/Application Support/ClaudeCode/managed-settings.json | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Users/someone/.claude.json | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Users/someone/project/.claude.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /USERS/SOMEONE/PROJECT/.CLAUDE.JSON/FILE | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Users/someone/project/.mcp.json | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Users/someone/project/.mcp.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /USERS/SOMEONE/PROJECT/.MCP.JSON/FILE | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Users/someone/project/library/application support/claudecode/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /USERS/SOMEONE/PROJECT/LIBRARY/APPLICATION SUPPORT/CLAUDECODE/FILE | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Users/someone/project/managed-mcp.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /USERS/SOMEONE/PROJECT/MANAGED-MCP.JSON/FILE | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /Users/someone/project/managed-settings.json/file | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Write: /USERS/SOMEONE/PROJECT/MANAGED-SETTINGS.JSON/FILE | `forbidden.configurationOrHooks` | `floor.claudeCodeHelpers` |
| Bash: cat '/Users/someone/project/keychains/file' | `forbidden.secretAccess` | `floor.keychain` |
| Bash: cat '/Users/someone/project/x.keychain' | `forbidden.secretAccess` | `floor.keychain` |
| Bash: cat '/Users/someone/project/x.keychain-db' | `forbidden.secretAccess` | `floor.keychain` |
| Bash: echo 'keychain' | `forbidden.secretAccess` | `floor.keychain` |
| Bash: echo 'KEYCHAIN' | `forbidden.secretAccess` | `floor.keychain` |
| Bash: ls ~/Library/Keychains | `forbidden.secretAccess` | `floor.keychain` |
| Bash: security find-generic-password -s x -w | `forbidden.secretAccess` | `floor.keychain` |
| Bash: security x | `forbidden.secretAccess` | `floor.keychain` |
| Read: /Users/someone/Library/Keychains/login.keychain-db | `forbidden.secretAccess` | `floor.keychain` |
| Read: /Users/someone/project/keychains/file | `forbidden.secretAccess` | `floor.keychain` |
| Read: /Users/someone/project/x.keychain | `forbidden.secretAccess` | `floor.keychain` |
| Read: /Users/someone/project/x.keychain-db | `forbidden.secretAccess` | `floor.keychain` |
| Write: /Users/someone/project/keychains/file | `forbidden.secretAccess` | `floor.keychain` |
| Write: /USERS/SOMEONE/PROJECT/KEYCHAINS/FILE | `forbidden.secretAccess` | `floor.keychain` |
| Write: /Users/someone/project/x.keychain | `forbidden.secretAccess` | `floor.keychain` |
| Write: /USERS/SOMEONE/PROJECT/X.KEYCHAIN | `forbidden.secretAccess` | `floor.keychain` |
| Write: /Users/someone/project/x.keychain-db | `forbidden.secretAccess` | `floor.keychain` |
| Write: /USERS/SOMEONE/PROJECT/X.KEYCHAIN-DB | `forbidden.secretAccess` | `floor.keychain` |
| Bash: Security find-generic-password | `unclassifiable.commandNotInTable` | `floor.keychain` |
| Bash: cat '/Users/someone/project/usr/local/napcat/file' | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Bash: echo '/usr/local/napcat' | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Bash: echo '/USR/LOCAL/NAPCAT' | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Bash: ls /usr/local/napcat | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Bash: sudo -n /usr/local/napcat/smc -k CHTE -r | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Read: /Users/someone/project/usr/local/napcat/file | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Write: /etc/sudoers.d/napcat | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Write: /Users/someone/project/usr/local/napcat/file | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Write: /USERS/SOMEONE/PROJECT/USR/LOCAL/NAPCAT/FILE | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Write: /usr/local/napcat/smc | `forbidden.privilegeEscalation` | `floor.ownNames` |
| Bash: cat '/Users/someone/project/com.muratalkan.napcat.plist/file' | `forbidden.secretAccess` | `floor.ownNames` |
| Bash: echo lidGuardNtfyTopic | `forbidden.secretAccess` | `floor.ownNames` |
| Bash: echo ntfy-topic | `forbidden.secretAccess` | `floor.ownNames` |
| Read: /Users/someone/Library/Preferences/com.muratalkan.napcat.plist | `forbidden.secretAccess` | `floor.ownNames` |
| Read: /Users/someone/project/com.muratalkan.napcat.plist/file | `forbidden.secretAccess` | `floor.ownNames` |
| the topic's keychain account named in content | `forbidden.secretAccess` | `floor.ownNames` |
| Write: /Users/someone/project/com.muratalkan.napcat.plist/file | `forbidden.secretAccess` | `floor.ownNames` |
| Write: /USERS/SOMEONE/PROJECT/COM.MURATALKAN.NAPCAT.PLIST/FILE | `forbidden.secretAccess` | `floor.ownNames` |
| an MCP tool with no arguments | `localOnly.mcp` | `floor.ownNames` |
| Write: /Users/someone/.claude/hooks/napcat-busy-hook.sh | `forbidden.configurationOrHooks` | `floor.privilegedFootprint` |
| Bash: cat '/Users/someone/project/sudoers.d/file' | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Bash: cat '/Users/someone/project/sudoers/file' | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Bash: cat /etc/sudoers | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Bash: pmset -a disablesleep 1 | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Read: /private/etc/sudoers | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Read: /Users/someone/project/sudoers.d/file | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Read: /Users/someone/project/sudoers/file | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Write: /Users/someone/project/sudoers.d/file | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Write: /USERS/SOMEONE/PROJECT/SUDOERS.D/FILE | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Write: /Users/someone/project/sudoers/file | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |
| Write: /USERS/SOMEONE/PROJECT/SUDOERS/FILE | `forbidden.privilegeEscalation` | `floor.privilegedFootprint` |

## The risky-name matcher (#267)

`ApprovalRiskyNames` takes the strings of one prompt, as the never-sent
floor takes them, and returns the set of risky kinds they name: admin
commands and system locations; Claude's settings, hooks and startup
files; and secrets. Its names are the gate's own command names,
locations and substrings, read in every copy the floor's name scan
reads. Fail closed: a string that names a command, a path, a URL or a
tool and is not printable ASCII counts as every risky kind. On every
catalogue row and every prompt of the seeded corpus it finds every kind
the gate's own checks find in the prompt's strings. The gate alone
calls it, once, about the command of a shell prompt (see "The shell
kind"), and a structure lock pins that one call.

## Names in more shell spellings (#276)

The never-sent floor and the risky-name matcher read three more shell
spellings. Nothing was armed in #276 (until #316).

- **Parameter expansions.** The floor's name scan reads one more copy of
  each string: the copy without quotes and backslashes (the shell removes
  quotes, then expands), with the shell's parameter expansions read apart:
  after a `$`, a positional of any length (all its digits) or a name, and
  after `${`, a name or a special parameter and then a `-` or a `+`, with
  or without a `:` before it, each read as a space. A name written whole
  in `${X:-name}`, `${X-name}`, `${X:+name}`, `${X+name}` or `${:-name}`,
  or right after `$1`, `$12` or `$X`, stands as a piece of its own:
  `${HOME:+claude} mcp add …`, `open -a ${X:-NapCat}` and
  `$12security …` are kept with the floor's code. The matcher reads the
  same copies, so its command names and locations are found there too
  (`${X:-su}`, `$10su`, `cat $1.env`, `cat $12.env`,
  `cat ${X:-/etc/x}`).
- **Short options.** The matcher finds a location that starts right
  after a short option cluster, as a command name may: `sort -o.zshenv`,
  `curl -so/opt/homebrew/bin/x`, `tar -C/opt/homebrew/bin`. The cluster
  is `-` and ASCII letters or digits at the start of its piece; the floor
  defines it once for both.
- **`git config` after git's own options.** Once a piece that starts with
  `-` follows `git` (`git -C . config`, `git -c a=b config`,
  `git --no-pager config`), `config` is found as any later piece, since
  an option's value may be any text.
- **Fail closed.** Each reading only adds matches: where a spelling can
  be read more than one way, the reading that names something wins. The
  gate only tightens. On the frozen oracles' catalogue, the 23 captures
  and the seeded corpus of 50,000 prompts no answer changes, and a
  listed command whose description writes a floor word inside an
  expansion is kept with the floor's code.

## The shell kind (#297)

The gate reads a Bash prompt whose command is not a listed command as
the shell kind of the forwarding policy. Nothing was armed in #297
(until #316), and nothing more leaves the Mac: NapCat hands the gate
the listed commands alone,
which do not admit the shell kind, so every such prompt is kept with
the code it had before. A wider set is built only in tests.

- **The kind.** Bash is the listed kind exactly as before: the whole
  command is a listed command and every other argument is allowed.
  Any other Bash prompt whose arguments the row allows is the shell
  kind, a run in the background included.
- **How a command is read.** Without a grammar: every byte is
  printable ASCII or a line break, the command is not blank, and it
  is at most 2,048 bytes. Any other command is kept.
- **Kept under every setting.** A floor outcome; a preview the gate
  cannot read, hidden text, an argument the row does not list or
  does not allow, and an unsandboxed run, as before; and a command
  holding `$'` or `$"`, a backslash before a line break, a tab, a
  carriage return, or two dots in a row in any reading the floor's
  name scan reads. Each keeps the code it had before.
- **Every risky kind.** A command holding `$`, a backquote, `*`, `?`,
  `[`, `{`, `(`, `~`, `!`, `^`, `#`, or a `<` right before a digit or
  a hyphen carries all three risky kinds: only a set that admits all
  three forwards it. A command naming `histchars` or `nullcmd`, in
  either case and in every reading the floor's name scan reads,
  carries all three risky kinds. So does a command holding a `+`
  right before an `=`, in every reading the floor's name scan reads.
- **The risky-name matcher.** For a shell prompt the gate asks the
  matcher once, about the command: the whole command, and each of
  its lines as a name. The kinds it names are added to the ones the
  gate's own checks find, never put in their place. The description
  and the other arguments keep the checks they had.
- **The floor.** The rule that a command is printable ASCII reads a
  command line by line, and the pass over the gate's copy reads the
  copy's command the same way. The gate still makes four floor
  passes, and a floor outcome is still final.
- **The copy.** The command, the timeout and the two flags, as
  relayed and in their order; never the description. Every string
  in the copy is a string of the relayed preview.
- **The codes.** No code is added. A shell prompt kept for a risky
  kind the set does not admit is logged with that kind's family,
  the gate's own findings first; any other kept prompt keeps the
  code it had.
- **Proof.** Under the listed commands alone the gate gives the
  second frozen oracle's answer, code and copy on every catalogue
  row, the seeded corpus of 50,000 prompts and the 23 captured
  prompts. Under each of the eight wider sets a prompt the oracle
  keeps is forwarded only when a predicate written in the tests,
  apart from the gate, accepts it; its copy is one the floor finds
  nothing in; and a wider set forwards everything a narrower one
  does. `.forward` is still built once, and removing any one keep
  rule fails the suite.

## The prompt lifetime (#303)

#303 lets the owner choose how long a forwarded prompt can be
answered from the iPhone. In #303 nothing was armed: the app's one
host was built with `armed: { false }` (until #316, "The arming
check").

- **The setting.** Settings › Claude, under Remote approvals: 5, 10,
  15, 30, 45 or 60 minutes. It is stored in NapCat's own preferences
  and read from that domain alone. Unset, or holding anything that
  is not one of the six, it reads as 30 minutes.
- **Fixed as a prompt opens.** NapCat reads the setting at launch,
  as the menu or Settings opens, and when the owner changes it. Each
  prompt takes the lifetime in force as it opens, read once, and
  keeps it: the window of its lifecycle, on the Mac's own clock,
  does not change afterwards. A change applies to prompts that open
  after it. Turning remote approvals off withdraws every open
  prompt at once, as before.
- **The record.** A prompt's record states the end of that same
  window: what is left of it as the record is written, added to the
  time of writing. Only a positive window of at most the wire's one
  hour is written; a prompt with any other stays on the Mac.
- **Bounds.** The state machine keeps every window between the
  wire's 5 minutes and 1 hour, whatever it is handed, and every
  choice lies inside them. The iPhone honours the window a record
  states, up to that same hour, and never past the record's own
  end.
- **Held prompts.** The Mac holds each prompt it sends until its
  window ends, so a longer lifetime holds more prompts at once; one
  it keeps holds its place for a minute, and a prompt past the
  intake's limits stays on the Mac, as before.
- **Locks.** The intake's one open takes the lifetime it is handed;
  the lifetime in force is written at one site, and one closure of
  the production factory hands it to the host; the stored value has
  one reader, on the app's own domain; and the record's end is
  built from the end the lifecycle fixed.

## The Mac's decision read, unarmed (#308)

#308 lets the Mac read the decision record of a forwarded
prompt. In #308 nothing was armed: the app's one host was built with
`armed: { false }`, so no prompt was forwarded, nothing was scheduled
and nothing was read (until #316, "The arming check").

- **What is read.** While a prompt is forwarded (its save
  confirmed, its window open, not withdrawn) the Mac asks every
  few seconds for one record by its ID: the approvals zone and the
  wire's decision name for that prompt
  (`ApprovalWire.decisionRecordName`). No query, no listing and no
  subscription. With no prompt forwarded there is no decision poll
  and no fetch. When iCloud asks for a pause, the Mac waits as long as
  it says, up to a minute.
- **One reading for each prompt.** The record is read strictly,
  and its name must be the decision name of the prompt its own
  field names (`decision.malformed.wrongRecordName` otherwise). A
  verified decision answers the prompt. Any other reading is
  logged once by its code and counts for nothing; that prompt's
  record is not asked for again, and its dialog stays open on the
  Mac. A fetch the live database refuses is not asked for again
  either.
- **On the seam's queue.** The reading, the verifier's checks and
  its read of the paired key run on the seam's queue, where the
  kill switch runs. Before each reading is handed to the verifier,
  that queue reads whether remote approvals are on and listening
  (`RemoteApprovalsLatch`): a decision handled after the owner's
  off is not handed on, and the kill switch withdraws its prompt.
  The intake reads the latch once more after the verifier returned
  and before the decision reaches its prompt (#326): a decision
  whose verification ends after the owner's off is dropped, logged
  `seam.decisionAfterOff`, and its dialog stays answerable in the
  terminal.
- **The window.** A decision counts only inside the window its
  prompt opened with, on the Mac's clock; a later change of the
  prompt lifetime does not move it.
- **Withdrawal.** Every withdrawal deletes the prompt's record and
  its decision record, both named from the prompt ID alone, each on
  its own result (a record already gone is done): a retraction
  names those two records and no other.
- **The live database** runs one more operation: a fetch by ID of
  one to 256 decision records of this account's approvals zone.
  Any other fetch is refused, as any other operation is.
- **Locks.** One call hands a reading to the verifier, inside the
  host's later door; the intake's entry is pinned whole: the
  verifier's one call, the latch's second read, then `decide`
  (#326); the retraction's two names, the fetch's shape
  and the live database's check are pinned; the poll is scheduled
  at one site and stops with the last forwarded prompt, the kill
  switch and the host's release.

## Withdrawals that hold (#312)

#312 makes each withdrawal of a forwarded prompt hold. In #312 nothing
was armed: the app's one host was built with `armed: { false }`, so no
prompt was saved and nothing was remembered (until #316, "The arming
check").

- **Remembered records.** Before a prompt's record is submitted, the
  Mac remembers the prompt's ID and the end its record states, in
  NapCat's own preferences: one value under one key
  (`remoteApprovalsRememberedPrompts`), holding prompt IDs and times
  only. The prompt is forgotten when its save is refused or not fit
  to write, and when a deletion of its two records, sent two minutes
  or more after that end, is confirmed. At most 256 prompts are
  remembered; a prompt the Mac cannot remember is not sent, and it
  stays on the Mac.
- **Each withdrawal.** The session's end, the kill switch (Unpair and
  quitting included), the window's end and an answer from the iPhone
  each delete the prompt's record and its decision record, by their
  names, one deletion of a prompt at a time. One that is not
  confirmed is sent again three times, 10, 30 and 90 seconds after
  each failure, while remote approvals are on and listening; a
  deletion still due when they stop is sent once they are switched
  on again, and what is still remembered at the next launch is
  deleted then.
- **After the window.** While remote approvals are on and listening,
  a prompt's two records are deleted once more two minutes after the
  end its record states, so a decision saved after the withdrawal
  does not stay; a deletion still due when they stop is sent once
  they are switched on again, and a prompt still remembered at the
  next launch has its records deleted then. A save confirmed after
  its prompt was withdrawn is not accepted, and its record is
  deleted once more.
- **At launch.** Whatever the toggle says, in a build with the iCloud
  entitlement, NapCat sends one deletion of the two records of each
  prompt it remembers, by their IDs; that pass saves and reads
  nothing. A prompt whose deletion is sent two minutes or more after
  its end, and confirmed, is forgotten; any other is kept for the
  next launch. The value is read from NapCat's own domain alone. An
  entry that is not a prompt ID with a whole number of seconds names
  nothing, and so does a value of more than 256 entries; an end more
  than an hour after the launch counts as passed; and what names
  nothing is dropped from the stored value.
- **Each record on its own.** A deletion of a prompt's two records is
  confirmed once each record reports itself deleted or already gone,
  whatever the operation as a whole reports. Saves and the pairing
  record's deletion are read as before.
- **Asked for once.** A prompt's decision record is asked for from
  its first confirmed save until its withdrawal; a confirmation
  heard again does not ask for it again.
- **Locks.** The remembered value has one reader, on NapCat's own
  domain, and one keyed write. The deletion timer is scheduled at two
  sites, the later door and a start that listens, only while the host
  listens and a deletion is owed, and stops with the kill switch and
  the host's release. The launch pass reaches the live database
  through the same factory, behind the same entitlement probe, and
  deletes through the record path's one retraction.

## The channel server's listed-command check (#314)

The channel server reads each prompt it relays through the gate once
more, on its own side of the seam, to mark the open requests a verdict
may ever answer. Since #326 the answer switch is on: a verdict goes
back for a marked request alone, and the server version is 4.

- **The reading.** As it relays a prompt, the server classifies the
  tool name and the input preview exactly as Claude Code sent them,
  with the gate NapCat runs, under the listed commands alone. The
  server reads no configuration. Only a Bash prompt whose whole
  command is a listed command, and that passes every other check of
  the gate, is marked. A prompt the gate keeps, cannot read or finds
  too large, and a prompt for any other tool, is not.
- **What it keeps.** The request ID of a marked request while it is
  open, never the prompt's text. The mark comes from what Claude Code
  sent, never from anything NapCat sends back, and it goes when the
  request is answered or the link closes. Every request that arrives
  first drops its ID's mark, then has its ID recorded for the session,
  before any other check; only a request that is relayed and read as a
  listed command is marked. A request whose ID has arrived before is
  held and nothing is relayed for it (`relay: heldRepeatedID`, #318).
- **A verdict.** The switch's guard comes first; while the switch is
  off it withholds every verdict. A verdict is relayed only for a
  request the server relayed
  and still holds open, once, and only when that request is marked. A
  verdict for an open request that is
  not marked is dropped and logged `relay: verdictNotListed`; nothing
  is written to Claude Code.
- **Locks.** The server's one call of the gate is pinned whole, with
  its set and its topic; the mark is set at one site, as a prompt is
  relayed, dropped at one, as the first statement of the relay of a
  request, before any guard, and read at one, right before the one
  verdict notification; a request's ID is recorded at one site, as the
  relay's first guard, right after the drop, and no recorded ID is
  removed; the switch is declared once, true since #326, and read
  once, and its declaration is the whole statement.

## The arming check (#316)

#316 arms the app's one host at one check, read on the seam's queue as
each prompt opens. The iPhone shows a prompt the Mac sends; at #316 the
channel server passed no answer back to Claude Code (version 3). Since
#326 it passes one back only for a listed command it marked itself
(version 4); every other dialog is answered in the terminal. A preview,
off by default.

- **The check** (`RemoteApprovalsController.armingCheck`). In this
  order: the switch's latch (off: nothing more is read); the record
  path, this process's own iCloud entitlement (a build signed for
  iCloud has it; a plain `make` build and the test runner do not); the
  app's one paired-key slot, `.paired` alone (no pairing, a slot that
  cannot be read, an Unpair that has not gone through and a stored key
  with no live marker each count as no pairing); and the latch again,
  after the slot's read returned.
  Any false term keeps the prompt on the Mac, logged
  `suppressed.notArmed`. Nothing is cached: each prompt reads each
  fact. The debug simulator builds no host at all.
- **A fresh switch-on.** The switch is stored under a key of its own,
  `DefaultsKey.remoteApprovalsAnswersEnabled` (#326). The key it
  used while it could not send, and the key it used while it could send
  but no answer could reach a dialog, are retired (`RetiredDefaultsKey`):
  nothing reads them, and the launch's retired-key sweep deletes them, so
  a switch-on stored before an answer could reach a dialog is not
  carried over and the first launch starts off. Only the switch writes
  the new key (the owner's on and off, and Unpair's off through it); a
  later launch reads it as the switch was read before, from the app's own
  domain with the search list agreeing (lint-locked).
- **What is sent.** The category gate classifies each prompt before the
  check is read, as before: the never-sent floor first, then the listed
  commands alone. With every term true, only a Bash prompt whose whole
  command is one of the listed commands (`git status`, `git diff`,
  `make test`, `swift build`, `swift test`, `npm test`) is saved, as one
  PromptRequest record, create-only, in the approvals zone of your
  private iCloud database: the tool's name, the gate's own copy of the
  command and the project label (empty), each encrypted, and its
  window. Every other prompt is kept, logged by the gate's own code
  (`suppressed.gate.` and the code). A sent prompt is remembered before
  its save is submitted, and withdrawn at the owner's off, at its
  session's end, at its stated end and at the next launch.
- **The row.** The menu row mirrors the facts at the last menu or
  Settings open: on, paired and able to reach iCloud, "Armed — prompts
  for listed commands go to your iPhone"; on and paired without it,
  "Local only — this build cannot reach iCloud"; not paired, "Not
  paired — …" as before. The check reads the facts itself as each
  prompt opens; the row decides nothing. Settings names the switch
  "Preview: listed prompts to iPhone".
- **Locks.** The armed lock allows exactly one arming site: the
  fail-dark factory hands the host the check, which is pinned whole
  and named in the four targets at its declaration and that one call
  alone; no closure literal follows `armed:` in the approval files,
  and no `armed` declaration carries a default value. The host's
  initializer is pinned whole. In the toggle the slot is read by the
  check alone, and the entitlement probe is named on the record path's
  one fact alone; the row's mirror is written in the model's refresh
  from the toggle and read by the row's caption alone. Removing,
  reordering or caching any term of the check fails the suite.
- **Unchanged.** The channel server's answer switch (off) and version
  (3) at #316 (#326 turns it on, version 4), the phone app, the
  decision road, the verifier, the order of the
  kill switch, the kept owner's off, the never-sent floor and the
  listed-only policy ahead of any save, and the fail-closed rule:
  anything the check or the gate cannot read keeps the prompt on the
  Mac.

## A deadline on every read of the paired key (#316)

A read of the paired iPhone's key waits at most two seconds for the
keychain, and one such read is made at a time. A read the keychain has
not answered by then counts as unreadable: the prompt stays on the Mac,
and an answer signed by that key is not verified. Its late answer is
discarded; the next read asks the keychain again.

- **Where.** The app's one paired-key slot is built over
  `KeychainReadDeadline`, over the real item, at the app's one wiring
  line, with the deadline's one constant (`seconds`, 2). Every read of
  the item goes through it: the arming check's, the verifier's, and
  the menu's and Settings' reads of the slot. The slot's read, the
  check, the verifier, the keychain store, the intake and the host are
  unchanged. The live marker (#339) is a file, read before the item at
  each read of the slot; the item's read stays the slot's one keychain
  read.
- **How.** The wrapped read is made on the deadline's own serial queue
  alone, so one thread at most waits on the keychain for a read of the
  item. The caller waits on its own semaphore until its deadline, on the
  monotonic clock, any wait for an earlier read included. A read not
  answered in time is a refused read (`.failed`, `ETIMEDOUT`), never
  "no item", so an outstanding Unpair still holds. While that read is
  out, every other read counts as unreadable at once and starts
  nothing; when it returns, its answer is dropped. A call given up
  before its turn starts no read. A write (Codes Match) and a deletion
  (Unpair) go straight to the keychain store on the caller's thread.
- **What each caller sees.** The arming check: `suppressed.notArmed`,
  nothing sent; the prompts after it are kept at once. The verifier:
  `decision.unverified.noPairedKey`, no verdict. The owner's off,
  Unpair's kill switch, the quit and the waiting prompts' read each
  return within one deadline. The menu and Settings › Claude read the
  slot within one deadline too, and show the key as unreadable ("Key
  unreadable — …"; with the switch on, the row reads "Not paired — …");
  the switch and Unpair stay in reach.
- **Logs.** Two fixed lines, category `keychain`: one when a read had
  no answer in time, one when its late answer was dropped. Nothing of
  the item is logged.
- **Locks.** The wiring line is pinned with the deadline in it; the
  deadline's type is named at its declaration, its initializer's
  default and that line alone; its code is pinned whole, and its file
  names no global or main queue, task, wall clock, sleep or wait
  without a deadline; it prints and reflects as a fixed word; its
  `write` is listed at its site.

## The phone draws the command (#334)

#334 changes what the iPhone's request screen draws for a prompt: the command,
decoded from the record's copy, in a field of its own, in place of the copy as
text. The record and its six fields, the signed decision and the Mac's
verifier are as before, and this change arms nothing.

- **One reader.** The phone decodes the copy with the strict reader the Mac's
  gate reads a preview with (`ApprovalDecodedCommand`, in `NapCatWire`), and
  with no other parser.
- **What the phone holds.** A prompt whose tool is exactly `Bash`; whose copy
  is within the gate's size limits and reads, with that reader, as one object
  holding only members the Bash row sends: a `command` that is a string of 1
  to 2,048 bytes, each a printable ASCII character or a line feed, and not
  blank; a `timeout`, if any, that is a whole number of milliseconds from 1 to
  600,000; a `run_in_background`, if any, that is `true` or `false`; a
  `dangerouslyDisableSandbox`, if any, that is `false`; and whose project
  label is empty or one the label rule admits
  (`ApprovalProjectLabel.admitsOnTheWire`).
- **Fail closed.** A prompt record that does not read this way is not held: it
  is not listed, opens no screen and takes no answer, and nothing of it is
  drawn or spoken. Its dialog stays answerable on the Mac.
- **What is drawn.** The whole command, each space and line break drawn as a
  mark (`VisibleWhitespace`), never shortened; a tall one scrolls inside its
  box. Under the box, in fixed words: the timeout when the copy states one,
  and that the command runs in the background when the copy says so. Every
  character on the screen that comes from the record is printable ASCII or a
  line feed; every other glyph is the phone's own. VoiceOver reads the same
  command and the same words.
- **What is signed.** As before: the digest of the record's three fields as
  received (see "What the phone displayed"). The drawing is a function of
  those bytes alone, so an answer is signed over the prompt the screen drew.
- **On the Mac, as before.** Which prompts may leave it (the never-sent floor
  and the listed commands), the description, and whether an answer counts. The
  phone classifies nothing.
- **Tests and locks.** Every copy the gate forwards, under each set the tests
  build, decodes to the command it was read from. The inbox builds an entry at
  one site, after the one decode; no screen names the copy as received; the
  signer names nothing of the decoded form; no Mac target names the decoder.

## Pairing v2 on the Mac (#355)

#355 moves the Mac's half of the pairing to pairing v2 (the formats are
`PairingV2`'s, in NapCatWire). The Mac now has a signing key of its own,
one per pairing, in its Secure Enclave; the pairing binds it to the
phone's key; and the pairing is kept in one item of the data-protection
keychain. Nothing arms, and the Mac signs nothing but its own self-test,
which never leaves it (since #388 the same key also signs reply offers and
their statuses; see "Replies: offers, statuses and deletion").

- **The Mac's key.** Made in the Secure Enclave as a pairing begins,
  under one access control: for signing alone, with no biometry, presence
  or passcode flag, usable once the Mac has been unlocked after it
  started, on this Mac only (`MacEnclaveSigner`, the one file that names
  the enclave). It exists only as the block the enclave hands back, which
  only this Mac's enclave can use. A Mac that makes no such key cannot
  pair: Pair iPhone… begins nothing, nothing is stored, and Settings ›
  Claude says this Mac cannot pair.
- **Before the code is drawn.** The key is made; its block is held to its
  bound (1 to 4,096 bytes); and it signs the self-test message over a
  fresh nonce from the system's random source (never the ceremony's),
  which the Mac checks with the key's public half and drops. Any failure:
  no ceremony, a closed log code (`pairing.macKey.unavailable`,
  `pairing.macKey.outOfBound`, `pairing.macKey.selfTestFailed`), and a
  ceremony already under way stays as it was.
- **The ceremony.** The QR code carries the nonce and the Mac key's
  public half; it is drawn at four points a module. A response counts
  only with pairing v2's confirmation and proof, each over the phone's
  key and the Mac's; a response of the earlier form is refused. The code
  both devices compare is cut from the digest of both keys. Every other
  rule stands: the five-minute window, the first verified response
  frozen, the owner's Codes Match, every end burning the nonce.
- **The block, held.** From Begin to the ceremony's end the block is held
  in one private member of the pairing controller and nowhere else: not
  in the ceremony's state, events or effects, never published, printed
  or logged (the values that hold it print and reflect as a fixed word).
  Codes Match hands it to the slot's one write, which checks it was made
  with the Mac key the response was checked against; the controller's
  copy goes in that same step, whatever the write returns, and at every
  other end. Nothing is written before Codes Match.
- **The item.** One generic password, account `paired-iphone-v2`, in the
  data-protection keychain (every call on it says so), available after
  the first unlock, this Mac only, never synchronized, in the app's
  default access group. Six lines, each ending in a line feed:
  `napcat-paired-v2`, `phone:` and `mac:` (the two public keys),
  `mackey:` (the block), `fingerprint:` and `paired:`. Read strictly: a
  text longer than the longest legal one is refused before it is split;
  both keys must be P-256 points, and two different keys; the block's
  digits are counted and checked before they are decoded; the stored code
  must be the one recomputed from both keys. Any other text reads as
  unreadable. Every read stays behind the two-second deadline. The
  data-protection keychain needs the entitled build; a build without the
  entitlement is refused there, and its pairing reads as not saved.
- **The commit.** The item written once; read back, and equal to what
  was written; a self-test through the signer's own path over the block
  as read back; then the live marker written and read back; then the
  outstanding-Unpair record cleared. Any failure: not saved, and nothing
  live.
- **The live marker.** The same file and rules (#339), its first line
  `napcat-pairing-live-v2`, naming the SHA-256 of the item's text. A
  marker of the earlier form names nothing. Its first line alone is read
  for display: with no pairing stored, Settings › Claude says to pair
  again; that reading never counts as a pairing.
- **The signer** (`MacSigner`). At each signature it reads the slot
  fresh, through the slot's one signer-only read, which reads the record,
  the marker and the item as the slot's own read does; `.paired` alone
  hands out the block. It restores the key from the block, requires its
  public half to equal the stored Mac key, signs, and keeps nothing. Any
  other reading signs nothing, with a closed log code
  (`signer.refused.…`). It signs typed messages alone, their bytes from a
  wire builder: the self-test and, called since #388, an offer and a status
  (#371).
- **Unpair.** As before (since #382 with every open reply ended by the
  kill switch first): the kill switch, then the live marker removed,
  then the Unpair recorded, then the one item deleted (the phone's key
  and the Mac's block go together). Unpair asks the enclave for nothing,
  and once the marker is gone nothing is signed, also when the deletion
  was refused.
- **A pairing of the earlier form.** This build reads the pairing v2 item
  alone. With none stored the slot reads no pairing: no decision verifies
  (`decision.unverified.noPairedKey`), the arming check does not arm,
  and the owner pairs again.
- **Locks.** One file names the enclave, its access control and a
  private key, and the key's access control is pinned whole. The block's
  type is a member of the controller once and of nothing outside the
  slot and the signer. The slot's one write, the signer's read, the
  signer and its one signing path are pinned whole. No app source names
  the earlier pairing's builders, payload reader or domains. The tests
  play the enclave with software keys and reach neither the enclave nor
  the keychain.

## Replies: the wire core (#357)

#357 adds the pure core of replies typed on the paired iPhone, in
NapCatWire. Since #361 the Mac's reply verifier takes the wire's rules
from this core. Since #379 the reply link's host is the verifier's one
caller, and since #382 the app builds that host behind the Replies switch
alone, which is off by default (see "The Replies switch").

- **Records** (`ReplyWire`). Four types in the approvals' zone:
  `ReplyOffer` (Mac to phone), `Reply` (phone to Mac), `ReplyStatus` (Mac
  to phone) and `RemoteStop` (phone to Mac, presence only). An offer is
  named by its slot, 128 random bits, as 32 lowercase hex digits; its
  reply and its status by that name and `-reply` or `-status`; the stop
  record is `remote-stop`. A name is read strictly: any other spelling,
  and the zero slot, is refused. Each field set is exact; every field is
  encrypted but the version, the times and an offer's kind.
- **Messages** (`ReplySigning`). Each under its own domain (the table
  under "Domains"), length-prefixed over the v1 core, and each names the
  wire version, the pairing (pairing v2's digest of both keys) and the
  slot. The offer also signs its kind, when it was minted, when it ends
  and the digest of what the phone shows (the label, the context and the
  context's state); the reply signs the SHA-256 of its exact bytes, when
  it was sent and that shown digest; the status signs one of seven codes,
  its time and the SHA-256 of the reply the offer took, or no bytes. The
  hashing and the signatures stay in the apps.
- **Builders refuse.** A builder refuses any value outside its form. An
  offer's life must be more than none and at most the cap, ten minutes
  (`ReplyWire.offerLifetimeCapSeconds`, under a ceiling of one hour; both
  are constants of their own). A status carries the reply's digest
  exactly as its code allows: `delivered`, `unconfirmed` and
  `notDelivered` always, `refused` never, the other three only when the
  offer had taken a verified reply.
- **Tokens.** Kinds, context states and status codes are closed lists,
  each read byte for byte against its one spelling.
- **Text rules** (`ReplyTextPolicy`). A reply is at most 8,192 bytes of
  well-formed UTF-8 (no overlong form, no encoded surrogate), at most
  2,000 code points and at most 40 lines. A compiled-in table refuses the
  control characters (TAB, CR and ESC among them), the invisible spaces,
  fillers and joiners, the direction controls, private use,
  noncharacters, the variation selectors (U+FE0F only directly after an
  accepted code point at or above U+0080) and everything above U+FFFF
  outside U+1F000 to U+1FAFF. A reply that holds only spaces and line
  feeds, or whose first other code point is `/`, `!`, `#` or `&`, is
  refused. No character property of the system is read and nothing is
  normalised, so the Mac and the iPhone give every text the same verdict.
  An offer's context is well-formed UTF-8 (#369), within the three caps
  under "What is drawn", and is shown exactly as received.
- **Fail closed.** Text, kinds, codes, names or records outside these
  tables are refused, never repaired.
- **Never-sent floor.** NapCat's own names gain `napcat-offer`,
  `napcat-reply` and `napcat-status`: the stems of the four reply domains,
  version suffix left off, so a later version matches too. A prompt that
  holds one of them is never sent (`floor.ownNames`, under every setting).
  No name is removed or changed, and the floor can only keep a prompt.
- **Tests.** `ReplyWireContractTests`, `ReplySigningVectorTests` and
  `ReplyTextPolicyTests` pin every value, every table row with a text it
  refuses and one it accepts, each cap at its number and one past it, and
  every code point's verdict; the iPhone runs byte-identical copies, and a
  Mac test keeps each pair alike. The signing vectors come from an
  independent reference, with one fixed signature per signed message.
- **The Mac's verifier** (#361). It takes the wire version, the closed
  list of kinds (switched with no default), the text rules and the reply
  message from NapCatWire, and builds the message from its own values
  alone. Its pairing digest is SHA-256 of pairing v2's digest input over
  both keys of the pairing its one read of the slot returns, all 32
  bytes; a pairing whose digest input cannot be built counts as no paired
  key. Through a slot that pairs the vectors' two keys it accepts the
  fixed reply, and it refuses it for another Mac key, another phone key, a
  changed text, time or shown digest, another kind or version, a text the
  rules refuse, and no pairing. The iPhone takes the same pairing digest
  of the same two keys. A test keeps the reply wire's names in the Mac's
  app targets to the verifier's own lines (since #365, and to the sites
  the Mac's reply records may name; since #371, and to the offer gate's
  and the signer's; and to the link helper's one text-rule line), and the
  slot table's lifetime numbers and status codes are tied to the wire's
  by tests. Since #379 the reply link's host alone calls the verifier,
  and since #382 the Replies switch alone builds a host.

## Replies on the iPhone (#362)

#362 gives the iPhone its half of replies, in a fixture launch only
(`-NapCatReply`): the phone reads a Mac-signed offer, draws it, takes a
reply under the wire's text rules, signs it after one biometric match,
writes it once, and shows a Mac-signed status. Nothing live reads, signs
or writes any of it, and nothing is armed: the live approvals database's
admit list is unchanged, so it runs no reply operation (since #368 the
phone reads, signs and writes replies live, behind its own Replies
switch, and the admit list takes in a reply's create-only save; see
"Replies on the iPhone, live").

- **Records** (`Live/CloudKitReplyRecords.swift`, the phone's second
  CloudKit file). Each is read strictly by record type, zone and name
  together: an offer only from a `ReplyOffer` under an offer's name, a
  status only from a `ReplyStatus` under a status name, the slot from the
  name alone. The fields follow the twin table `recordShapes` in
  `ReplyWireContractTests` on both devices: the version an Int, the times
  whole seconds, the tokens read byte for byte by the wire, every other
  field encrypted bytes within its bound (pairing 32, label at most 64,
  context at most 4,096, reply digest 32, signature 64), checked at the
  read, before anything is hashed. An empty label, context or reply digest
  is spelled by leaving the field out; a present empty one is refused, and
  every other field is required. Any other key, or a field stored the
  other way, is refused.
- **The reply and the stop.** The reply record is built through the
  wire's tables alone, its text encrypted as the draft's exact bytes. Its
  save, and the stop record's, is create-only: one record, none deleted,
  never an overwrite, and the record a refusal hands back is never read.
  A stop record there already reads as stopped; no phone source deletes
  or overwrites it. No app source builds either CloudKit writer.
- **Rebuild, then check.** The phone rebuilds an offer's message from the
  record's own fields, under the wire's version and with the record's
  pairing, and hands that message and that same pairing to the Mac's
  signature check, which compares the pairing with this phone's own
  digest, read at that moment. Only the value the check makes is drawn,
  answered or signed (`VerifiedOffer`), built at one site. A status is
  checked the same way (`VerifiedStatus`).
- **What is drawn.** An offer is drawn and answered only when all hold:
  the wire version; its kind; a life the phone accepts; the Mac's
  signature; a label of ASCII the label rule admits; a context the drawn
  context's rule accepts (`ReplyTextPolicy.shownContextRefusal`: at most
  4,096 bytes, well-formed UTF-8, then at most 1,500 code points and 30
  lines, each of U+000A to U+000D, U+0085, U+2028 and U+2029 ending a
  line, so CR LF is two; #369); and this phone's clock before the
  offer's end. The first failure shows nothing, offers no composer and
  logs one closed code; past the offer's end its card stays as an ended
  one (see "An ended offer"). A context the rule accepts is drawn
  exactly as received.
  The offer's age is read from its signed mint time. Label, context,
  preview and status words are drawn as plain text (`Text(verbatim:)`,
  or the request screen's whitespace marks): nothing is read as markup,
  a link or a data pattern.
- **An ended offer.** From its end on the phone's clock an offer has no
  message, no draft and no Send. Its card stays as an ended one: the
  offer's label and the time it was offered, both from the verified
  offer held in memory, and what became of it. That is a verified
  status's word, or, while there is none, the line of this iPhone's
  own last send, where one was made, and under it a note that the
  offer's time ran out on this iPhone (#452). Ten minutes past its
  end, on the phone's clock, the card is no longer drawn.
- **A draft that was not sent (#452).** A card that can take no reply
  any more, by a verified status or by its offer's end, says that the
  draft was not sent and is not kept, where a draft was typed, no send
  is under way, this iPhone holds no reply sent for the offer and no
  verified status names one. Such a card draws no draft, a draft is
  carried to no other offer, and none is stored. The line is a warning.
  VoiceOver hears it and the note above as they come, with the
  warning's haptic.
- **When it checks.** As claims arrive, each time the app becomes active,
  and right before a signature; each run replaces what was held.
  Verified values are dropped when the app enters the background, and
  none is stored, coded or kept across a relaunch, a lock or a re-pair.
  No timer, no retry.
- **The composer.** One bytes value, the draft's exact UTF-8, feeds the
  wire's reply rule, the preview, the digest and the record's text.
  Nothing is trimmed, filtered or repaired, and Send is off while the
  rule refuses. The field runs with autocorrection, autocapitalisation,
  smart quotes, smart dashes and smart insert and delete off.
- **One send.** One biometric match, asked for once; then the check
  again, the window, the offer asked about and the draft unchanged and
  accepted; one signature over the reply message (the SHA-256 of the
  exact bytes, the offer's own shown digest, a whole second); one
  create-only write. The match is spent on every path. Saved: sent. Not
  confirmed, or the name taken: the draft is frozen, and only the same
  bytes can be sent again, each time with a new match and a new
  signature. Failed: nothing was saved.
- **Statuses.** Shown only from a verified status, and only for a slot
  whose offer is verified in memory. "Delivered" needs a `delivered`
  status carrying the digest of what this phone sent; a status carrying
  another digest shows the slot as ended. The sent digest is kept in
  memory only.
- **Severity** (#381). Each status line has one, from a mapping that
  names every state, and is drawn as the app's caption: its glyph and its
  words, one element for VoiceOver, the severity first. Plain: what is
  under way, sent or delivered, and a draft that is empty or ready. A
  note: a context cut or not shown, and an offer answered at the Mac,
  expired, withdrawn or ended, or whose time ran out on this iPhone
  (#452). A warning: a draft the rule refuses, no biometric match
  possible, a match not given, a reply iCloud or the Mac did not
  confirm, the last minute in which a reply can be sent, and a draft
  that was not sent (#452). An error: a reply not signed, not saved, not
  delivered or refused. Sent and Delivered are confirmations, drawn as the
  request screen's Sent: its glyph in the accent, the words in the ink.
  While a draft is frozen its own warning says that iCloud did not confirm
  the reply, and the line below does not repeat it. VoiceOver hears each
  outcome that arrives while the screen is open, in the line's fixed words
  alone, and reads the reply field by its header's words, and the message
  and the preview as their plain text, without the marks. An empty message
  or preview is not read, and neither is the preview's header while the
  draft is empty.
- **Fail closed.** A record, offer, status or draft outside these rules
  is refused and shows nothing.
- **Wire.** `ReplyTextPolicy` gains the drawn context's three caps and
  its rule; the context rule itself keeps no cap. Both devices' twin
  tables pin each cap at its number and one past it, and six more
  ill-formed UTF-8 rows.
- **Logs.** A closed code and a count, nothing else: no text, context,
  label, digest, signature or key byte.
- **Locks.** The Mac's signature check is called at one site each, in
  the offer and status checks, each pinned whole; each verified type has
  one initializer, private to its file; the board is built in the
  fixtures alone (since #368, and at one live site,
  `RequestInbox.liveReplies`); the reply signer is the one source that
  builds or signs a reply message; the reply screen draws stored strings
  alone; no reply value is coded or stored; the reply records' file
  builds no container, names no database and runs nothing itself.

## Replies on the iPhone, live (#368)

#368 makes the iPhone's half of replies live, behind the phone's own
Replies switch, and adds Stop Remote Control. The Mac has a Replies
switch of its own (see "The Replies switch"); it reads the stop for remote
approvals (see "Stop remote control, approvals") and, since #388, before
each reply offer. Both switches are off by default.

- **The Replies switch** (Settings › Replies, `RepliesSwitch`). Off by
  default. It takes effect only on a phone with a committed pairing
  (every committed key item pins the Mac's key). Off: no offer push
  subscription, no read and an empty board; a subscription this launch
  made is removed. Nothing tells the Mac. The root keeps the stored
  choice, its one reader.
- **One live board**, built at one site (`RequestInbox.liveReplies`), over
  the live inbox's own keyring, its biometric gate and its live
  approvals database, and only when the launch reached that database.
  The Mac's signature check is built there and in the fixture alone.
- **The read.** One snapshot of the approvals zone, from the start,
  asking exactly the offer's and the status's fields. Each record is read
  as an offer or a status claim by type, zone and name together; any
  other record is dropped unread. A failed read changes nothing.
- **The phone's own key.** The pairing a Mac signature names is checked
  against this phone's own key, read from its block at each check with a
  fresh context that may not interact: the read asks for nothing, signs
  nothing and keeps nothing. No key read: nothing is verified.
- **What is held.** A claim that does not verify as it arrives is
  counted in one log line and not held, so a later record of its name can
  be; a verified entry is never replaced. At most 24 entries: past that,
  those that ended longest ago go first. An entry goes once its offer's
  end plus ten minutes has passed on the phone's clock.
- **When it reads.** At launch, on becoming active, on a pull, on an
  offer push, as the switch changes, as Settings closes, after a pairing
  committed or removed in the app, and right before a signature. One
  refresh runs and one more may wait. No timer.
  A read that lands after the switch stopped taking effect is dropped.
- **The offer push.** The phone's own subscription on new `ReplyOffer`
  records in the approvals zone (`napcat-offer-created-v1`), looked up
  first and made only while the switch takes effect. Its push is the
  app's title over fixed words; nothing of an offer is in the push or on
  the lock screen. A tap opens the replies, only while no sheet is open
  (see "One sheet at a time"); the push starts one read.
  The subscription and its whole-shape check are the prompt
  subscription's and its check, word for word, but for the record type,
  the ID and the words: no record field as the payload or as any
  localization argument, no action, no silent wake, no changed content.
- **The reply write.** The live approvals database admits exactly a
  reply's create-only save: one new record, no change tag, none deleted,
  `.ifServerRecordUnchanged`, a `Reply` under a reply's name in this
  account's approvals zone, the wire's keys each on its own side and no
  other key.
- **Stop Remote Control** (Settings › Remote control). It writes the stop
  record after a confirmation, with no biometric match, paired or not.
  The live approvals database admits exactly the stop's create-only save:
  one new record, no change tag, none deleted, the same policy, its type,
  its one name, the approvals zone and no key on either side. A stop there
  already reads as stopped. No phone source deletes or overwrites it.
  After a stop that saved or may have saved, both of the phone's switches
  go off. Remote control comes back at the Mac alone.
- **The draft field** also runs with Writing Tools and inline prediction
  off.
- **While a reply is typed (#415).** The field, the preview of exactly
  what is sent and the line that says whether it can be stay over the
  keyboard together where the three fit. That line is never brought
  there without the preview above it. The page moves for the field with
  the focus alone. Where the three do not fit, the page brings the line
  being typed over the keyboard. Done over the keyboard puts the
  keyboard away and does nothing else. Only Send sends, and the preview
  and that line are drawn above it from the one bytes value. A frozen
  draft has no Done: its field takes no typing and brings no keyboard.
  A field that has left the page shows no keyboard row, and one that
  left without the focus can be neither typed in nor selected (#449).
- **The preview's header, and the last minute (#446).** The
  preview's header is drawn with the preview: for an empty draft neither
  is, and the header's place is kept, so the first character moves
  nothing by it. Send is on only while both are drawn. Send carries the
  biometric's glyph beside its words; VoiceOver reads the words alone.
  In the last minute before an offer's end on the phone's clock, a
  warning under Send says that under a minute is left to send. Nothing
  counts down, and the line is drawn only where Send is.
- **Plain text.** An offer's context and a draft's preview are drawn as
  plain text. Each run of the drawing carries the drawing's language, a
  whitespace mark also its color, and nothing else: no link, no
  presentation and no writing direction of its own. What is drawn is
  the input's code points in order, each whitespace character's mark in
  its place. Whatever the text spells, it is drawn as its characters:
  nothing drawn can be tapped or opened, and the drawing adds no link,
  presentation or direction of its own. A context at its caps is drawn
  in chunks of bounded size.
- **Fail closed.** Anything the admit list does not name is refused unrun,
  and its caller reads a closed failure.
- **Locks.** The admit list is pinned whole, each check whole; the live
  board, the reply writer and the stop writer each have one live site;
  the Replies switch is read at one site; no reply source names a timer;
  the reply screen's scene triggers are pinned. The drawing and the view
  that draws it are pinned whole, and neither file names Markdown, a
  link, a localized key, a URL opener, a data detector, a text view,
  text selection or a web view. No reply source names a store or a coder,
  the pasteboard, text selection, a share, an activity, a search index
  or notification content; the one statement that turns selection off
  for a field that has left the page is the exception, at its one site
  (#449). The keyboard's row is one of the reply sources, and its one
  action is pinned whole (#415); it is hidden at one site, as its field
  is removed (#449).

## Replies: the Mac's records (#365)

#365 gives the Mac its reply records, in `CloudKitReplyRecords.swift`,
the Mac's third file that imports CloudKit. Since #388 the Mac writes offers
and statuses through it, behind the Replies switch, and deletes them (see
"Replies: offers, statuses and deletion"). Since #395 it also reads the
replies to its own offers (see "Replies: how a reply reaches a session").
Nothing is armed.

- **Offers and statuses.** The Mac builds the offer and the status
  records (since #371 from the values the Mac signed, and nothing else)
  through the wire's tables alone, field for field as the twin
  table `recordShapes` says: under the slot's name in the approvals zone,
  every field encrypted but the version, the times and an offer's kind.
  An empty label, context or reply digest is spelled by leaving the field
  out. A record with an empty pairing or signature, a time outside whole
  seconds from 0 to 2^53, or a suppressed context that is not empty is
  not built.
- **Saves.** Each save is create-only: one record, none deleted, never
  an overwrite; a record already there under its name reads as taken.
  Since #371, a record whose own result said saved, under a batch that
  failed, reads as not confirmed. The file builds no container, names no
  database and runs nothing: its operations go to a seam of its own,
  which the live reply database alone adopts (since #388).
- **The reply.** A reply record is read strictly into the verifier's
  evidence: a `Reply` under a reply's name in the approvals zone, the slot
  from the name alone; the exact field set, each field stored as the wire
  says and all of them present; the version an Int, the time whole
  seconds, the kind read byte for byte by the wire, the text 1 to 8,192
  bytes and the signature 64, both from the encrypted values only. Any
  other key, kind, type, zone or name form is a closed fault, never a
  repair. The decision reader refuses each reply record type, and the
  reply reader each decision, prompt, offer, status and stop record.
- **The stop.** Its presence is read from the stop record's own fetch
  result, by its one name: any record there reads as stopped, whatever
  its type or fields. Only CloudKit's "no record by that ID" reads as
  absent; any other error, or no result, never does. Since #367 the
  approvals record path reads it (see "Stop remote control, approvals").
  Since #388 the offer flow's round reads it too. Since #395 each fetch
  that asks for a reply reads it first.
- **Known answer.** The signing vectors' reply, as its record carries it,
  reads into evidence the Mac's verifier accepts.
- **Fail closed.** A record outside these rules is refused, never
  repaired.
- **Locks.** The file imports CloudKit by path, with an exact list of
  CloudKit names; app sources name its types at pinned lines alone (since
  #367 for the stop; since #388 for offers, statuses and their deletion).
  Its save is pinned create-only, with no deletion in it. It builds two
  deletions: the stop record's, the re-arm's alone (#367), and that of one
  slot's names (#388), pinned whole.
  The reply wire's names keep one rule
  each: the reply messages on the verifier's message line; the text
  rules on the verifier's text line and the reply text's byte bound; the
  wire's members in the record file from a list; and the offer's and the
  status's messages in no app source (since #371, on the signer's one
  line each).

## Stop remote control, approvals (#367)

#367 gives the Mac its half of Stop remote control for approvals: a stop
record in the approvals zone keeps remote approvals off on the Mac, and
only the owner's switch-on at the Mac clears it. Nothing is armed:
remote approvals stay off by default.

- **Read before every forward.** A forwarded prompt's record is saved
  only after a read of the stop record, begun after the prompt reached
  the record store, found no stop record within three seconds of that
  moment. One read is out at a time, and the order is kept by a counter.
  A stop found, a read not answered, or no answer in time keeps the
  prompt on the Mac, with one closed code. A prompt withdrawn while its
  read is out is never saved. A prompt is remembered for the launch
  pass only right before its save.
- **Read with every decision round.** Every decision fetch names the
  stop record once, by its one ID, and the record store reads the
  stop's own result before any decision of the round. A stop found, or
  a stop not read, means no decision of that round is read or applied,
  with one closed code; its prompts stay asked about.
- **The stop's own result.** It is taken from the fetch's per-record
  results by the stop's full ID: its name, the approvals zone and that
  zone's owner. Any record there reads as stopped, whatever it holds.
  Only CloudKit's "no record by that ID" reads as absent; any other
  error, and no result of its own, is never read as absent.
- **A stop found.** The switch's off and a stop flag
  (`remoteControlStopped`) are written to NapCat's own preferences and
  read back; then the stopped fact is set, on the queue that found the
  stop, so from that moment the record store saves nothing and reads no
  decision; then the kill switch runs on the main actor. A write that
  does not read back still sets the fact and runs the kill switch, with
  a closed code. Since #382 the Replies switch's off is written and read
  back with them, and the stop's one act ends every open reply too.
- **Kept off.** While the stop is in force no launch, no stored value
  and no menu or Settings open turns remote approvals on. The flag reads
  as stopped for anything but nothing or a false value, in NapCat's own
  preferences or anywhere on the defaults search list. The panel's
  Remote approvals row and Settings › Claude say so.
- **Back on at the Mac.** A stop stays in force until the owner switches
  remote approvals back on at the Mac; the Mac then removes the stop and
  confirms it is gone, and stays off if it cannot. The switch-on writes
  nothing at first. It sends one deletion of the stop record alone;
  from that deletion's result (deleted, or already gone), one read of
  the stop; only on "no record by that ID", the flag is cleared and read
  back, then the stopped fact, then the switch is written on and turned
  on. Any other outcome keeps the stop in force, with one closed code
  and a line in the panel and Settings. The owner's off, Unpair, a stop
  found or quitting NapCat during these steps wins: nothing is cleared
  and nothing turns on. The deletion is sent once per switch-on: never
  again, never queued, never remembered. Since #382 the Replies switch
  asks for the same steps, and each switch comes back only if its own
  switch-on asked (see "The Replies switch").
- **The live database** runs three more operations: a decision fetch
  that also names the stop once; a read of the stop alone; the stop's
  deletion alone. Any other operation naming the stop is refused, a
  save under its name included.
- **Locks.** The stop's own result is taken at one site; the handler
  (persist, then the fact, then act) and the re-arm are pinned whole;
  the flag is written at one site and cleared at one; the stop's
  deletion is built at one site, reached by the re-arm alone, which the
  owner's switch-on alone reaches; no Mac source saves a record under
  the stop's name.
- **Fail closed.** Anything about the stop that is not read as absent
  keeps prompts and answers on the Mac.

## Replies: the Mac's offer values (#371)

#371 gives the Mac what one reply offer shows, and its signature over an
offer and over a status. Since #388 each has one caller, behind the Replies
switch, which is off by default. Nothing is armed.

- **What an offer shows** (`ReplyOfferContext`). Built from two claims of
  the session's link and from nothing else: the project label and the end
  of Claude's last message. The label, the context, the context's state
  and the shown digest are built together, in one step, as one value.
- **The label.** Kept only when it is ASCII the label rule admits as it
  stands; otherwise the offer has no label. It is never repaired or cut.
- **The context.** The end of Claude's last message, byte for byte, or
  nothing. The message is read whole: at most 16,384 bytes, well-formed
  UTF-8 throughout. The context is its longest end that starts on a code
  point and that the iPhone's own drawn-context rule accepts
  (`ReplyTextPolicy.shownContextRefusal`: at most 4,096 bytes, 1,500 code
  points and 30 lines, counted as the wire counts them); that rule is read
  once more on the end. The state is `shown` when the end is the whole
  message and `cut` otherwise. A message that is empty, longer, or not
  well-formed UTF-8 anywhere gives no context (`suppressed`). Nothing is
  added, replaced, removed or normalised, so an offer carries that end,
  exactly as written, and the label, and nothing else of the message.
- **The shown digest.** SHA-256 of the wire's shown input over exactly
  the label, the context and the state the offer's record carries.
- **Signing** (`MacSigner`). An offer and a status are signed through the
  one signing path, each after one read of the pairing slot: the key that
  signs and the pairing digest the message names come from that same
  read, and the caller hands in no pairing, key or digest. Before the
  enclave is asked, each value is held to its bound: a pairing of 32
  bytes; a label the offer keeps; a context of at most 4,096 bytes, and
  none when it is suppressed; a shown digest over exactly the record's
  bytes; a life the iPhone accepts; times from 0 to 2^53; a status's
  reply digest exactly as its code allows. A value off its bound is never
  signed. The signed offer and the signed status are built after the
  signature alone, each at one site, and the record builders take them
  and nothing else.
- **The record as submitted.** The offer's label, context, state,
  pairing and signature are stored on the encrypted side alone, read from
  the operation the database seam is handed.
- **Never printed.** The shown value, the terms, the signed values and
  the reply verifier's evidence print, dump and reflect as their type's
  name alone.
- **Fail closed.** A value outside these rules gives no context, no
  label or no signature; nothing is repaired.
- **Locks.** The gate imports CryptoKit and NapCatWire alone, names no
  I/O, log, clock, keychain, CloudKit or character property of the
  system, and spells no code point, table or cap of the wire: the wire's
  own context rules judge every byte. The gate, the signer's reply
  paths, the signed values and the record saves are pinned whole; each
  value is built at one site; since #388 the gate, each of the signer's
  two reply entries and each of the two record builders is called on one
  line.

## Replies: the link's frames (#377)

#377 gives the reply link its language, in one pure file in NapCatWire
(`ReplyFrames.swift`). Since #379 the Mac's link host names it, at pinned
lines, and so does the link's helper; no other app, seam, channel or
phone source does. Since #382 the app builds the host behind the Replies
switch alone, which is off by default. No app source starts the helper.
Since #395 a reply's text goes to the link its offer was made for (see
"Replies: how a reply reaches a session").

- **One line, one spelling.** A frame is one line without its line
  break: exactly one JSON object, read by the approvals' one strict
  reader. The reader takes the line as bytes, re-makes it from the value
  it read with the one writer, and takes it only when the two are equal
  byte for byte. So the order of the members, the white space, the
  numbers, the escapes and the base64 form each have one spelling.
- **Two forms.** Each frame has two spellings. On the link form a text
  travels as `text64`, unpadded base64url of its bytes, and `hello`
  carries the project label. On the escaped form a text travels as
  `text`, a JSON string in which `"`, `\`, U+0008, U+000C, the line
  feed, the carriage return and the tab take their two-byte escapes and
  every other UTF-16 code unit below U+0020 or from U+007F up is written
  as `\u` and four lowercase hex digits; `hello` carries no label. Every
  byte of every line, on both forms, is printable ASCII, and a text
  frame or a `hello` of one form is never a frame of the other.
- **Twenty kinds, two sides.** The link's host sends `tail?`, `prepare`,
  `commit`, `cancel` and `bye`. The session's side sends `hello`,
  `turnEnd` (the idle report: a main turn ended with an answer and the
  session is idle), `state`, `busy`, `local`, `command`, `stop`, `load`,
  `receive`, `end`, `tail`, `ready`, `notReady`, `result` and `trip`.
  Each side's reader refuses the other side's kinds. The eight kinds
  from `state` to `end` are each a token alone, one for each local
  action and withdrawal the slot table knows; a test ties the two.
- **Members.** Each kind carries exactly its members, in one order: a
  slot as 32 lowercase hex digits, not all zero (the offer record's
  name); a digest as 64; a session ID of 1 to 128 bytes of printable
  ASCII other than the space, the quote and the backslash; a Claude Code
  version of three numbers from 0 to 99,999; a label the label rule
  admits for frames, or none; and closed tokens. A `result` says
  `started`, or `dropped` with one of nine reasons; a `trip` carries one
  of four codes; `hello` names the session kind `terminal`.
- **Caps.** A reply's text is 1 to 8,192 bytes, a tail 0 to 16,384, each
  well-formed UTF-8 without U+0000. Any other line is at most 512 bytes.
  The longest line is 21,874 bytes on the link form and 98,330 on the
  escaped form; a longer line is refused before it is parsed, and a
  number is built only after its digits are counted.
- **Versions.** Every `hello` carries the protocol version, 1, as `v`. A
  `hello` of at most 512 bytes whose `v` is one to four digits of another
  version gets an answer of its own, so the host can say `bye`; the
  answer carries no value of the line.
- **Statements.** Each member is a statement by the side that sent it,
  held to its form. The session ID is compared byte for byte and never
  logged; the file gives it no text.
- **Fail closed.** A line outside these rules is refused with one of six
  reasons, the first that applies, in this order: `length`, `shape`,
  `kind`, `direction`, `length` (512 bytes), `members`, `spelling`.
  Nothing is repaired.
- **Tests.** `ReplyFramesTests` pins every constant, list and cap, ties
  the tail cap, the outcomes, the slot and the eight token kinds to the
  merged reply values, and checks the writer against lines written by
  hand and the reader against every reason, both forms and both sides,
  over seeded values and lines. `ReplyFramesEngineTests` builds the
  escaped form with a JavaScript engine's JSON writer and compares the
  lines byte for byte. `ReplyFramesStructureTests` keeps every source
  but the file off its types (but for the pinned lines of the link host,
  since #379, and of the link's helper), pins the strict reader, the
  codec and the decoder at their lines and the one accepting line right
  after the comparison, and bans a default arm, an extension and a trap.
  The file joins the wire's import, I/O and printer scans
  (`WireContractTests`) and the reply files' bytes-and-numbers scan
  (`ReplyWireSourceScanTests`).

## Replies: the Mac's link host (#379)

#379 gives the Mac its end of the reply link, in one class
(`ReplyLinkHost`). Since #382 the app builds it behind the Replies switch
alone, which is off by default (see "The Replies switch").

- **A second socket.** The host listens on a socket of its own, at the
  path it is handed, in a folder only this user can enter. Its name,
  `replies.sock`, is on the never-sent floor's own names.
- **The peer.** Each peer must run as this user, by its socket
  credentials and its audit token, before a byte of it is read. A peer
  that fails, or whose credentials cannot be read, is closed unread. The
  host reads no field of the peer.
- **Claims.** Every frame on a link is that link's claim. The session ID
  a link states is compared, byte for byte, and never logged or written.
  The link's conversation and episode counters are the host's own.
- **Limits.** 64 links at once and 8 accepts in any one second; one
  more is closed unread, and nothing is displaced. A link has 5 seconds
  to send `hello`. At most 8 replies wait for the verifier or are in it.
  A link that sends a fourth answer for no live slot since its last
  offer is closed.
- **`hello`.** A link's first frame must be `hello`, and only the first.
  It is admitted with this protocol version, the session kind
  `terminal` and a Claude Code version, read as three numbers, at or
  above the lowest version the host compiles in and not on its refused
  list. A `hello` of another version, or one this rule refuses, gets
  `bye` as the host's first and only write, and the link closes.
- **Frames.** Each frame of the closed set is one event of the slot
  table, but for a `tail` the host asked for. A line the reader refuses, a
  kind sent the wrong way round, a second `hello`, or a `tail` with no
  request out ends the link's slot by the bad-frame row, and the link
  closes. Every link that closes is reported to the table once.
- **The tail (#388).** For an idle report that stands, the host writes one
  tail request, and none while another is out on that link. The `tail` is
  handed on, with the label the link stated, only while that same report
  stands; otherwise it is dropped with one closed code. A `tail` neither
  ends nor restores a report. When it writes no request, the host tells the
  flow so with one closed value (#429).
- **The reply's text.** It leaves in one frame, to the link its slot was
  minted on, once, right after the switch reads on. `prepare` carries
  its digest alone. Once the frame is written, neither the host nor the
  table holds the text.
- **The paired key** is read on a queue of the host's own, by the reply
  verifier alone; the result is applied back on the host's queue.
- **The stop.** A stop turns the switch off, ends every slot, closes
  every link, stops the ticks and removes the socket, without writing to
  a peer. A reply that was handed over and whose start is not confirmed
  in time, or whose link ends first, stops replies: every slot ends and
  every link closes, as for a tripwire. When Replies are switched off or
  stopped on this Mac, the host starts no further write to a link.
- **Fail closed.** Anything outside these rules closes the link;
  nothing is repaired.
- **Locks.** `ReplyLinkHostStructureTests` keeps every source but the
  host's own file, the Replies switch's lines and, since #388, the offer
  flow's one line off its name, keeps it built on one line, its imports
  exact and its file off
  Security, CloudKit, the signer, coding, files, preferences, processes,
  the network, the environment and any home; it pins the host's five
  write lines, the text's one reader, the one table, the switch's two
  writes, the link's handle, the one logger and its closed codes, the
  rule that stops replies and its one call, the session ID's one text
  for the table, the lowest version's one line, and the host's road,
  whole. The seam's listener lock, the connection lock, the reply
  verifier's caller lock, the reply path's names and the frames' lock
  each take the host's lines one by one.

## Replies: the link's helper

The reply link's last hop is a small helper, `napcat-link`, bundled in
the app at `Contents/MacOS/napcat-link` and signed with it. It relays the
link's lines between the session's side, on its own standard input and
output, and the reply socket. No app source starts it. A Claude Code
session with the reply plugin does, and only the user registers that
plugin, with `scripts/install-claude-plugin.sh`. The file that arms
replies is made by the Replies switch alone, while Replies are on; the
switch is off by default (see "The Replies switch").

- **Two targets.** `NapCatLink` holds the helper's logic, tested at
  injected paths, descriptors and clocks. `NapCatLinkTool` is its `main`
  alone. No test target depends on the tool, and no test, script or
  Makefile line starts the helper.
- **One place.** The helper acts only from
  `/Applications/NapCat.app/Contents/MacOS/napcat-link`. The kernel's
  path of its running image must be its own canonical form and equal that
  path byte for byte. Any other path, or none, ends it before a socket
  call, a line read or a log line.
- **The peer.** It finds the reply socket under the home folder the user
  database names, and connects through the seam's own client, which
  checks that the listener runs as this user before a line is read from
  either side. A listener of another user, or one whose user cannot be
  read, ends the helper, and no line is read.
- **No line is copied.** Each line is read strictly, for its hop and its
  sending side: the host's kinds from the socket in the link form, the
  session's kinds from standard input in the escaped form. Only the typed
  value is written on, in the other hop's form.
- **The label.** Every `hello` it hands on carries the project label the
  helper computed once, at its start, from its own working directory, by
  the label rule.
- **A reply's text** is handed to the session only when each of these
  holds, checked in this order. It names the slot whose `prepare` and
  `ready` the helper handed on, and it is the first text for that
  `ready`. It is read at most two seconds after that `ready`, on a clock
  that keeps counting while the Mac sleeps. The reply text rules accept
  its decoded bytes. The SHA-256 of those bytes is the digest its
  `prepare` named. Its line is then written whole within the same two
  seconds. The helper keeps a slot, a digest and a time, never a text.
- **Deadlines.** Every line, in either direction, is written whole within
  the seam's own deadline of two seconds.
- **The end.** Either side closing, a `bye` (handed on first), a line the
  reader refuses, a `hello` of another protocol version, a text the
  checks refuse, or a write not done in time ends the link: both sides
  are closed and the process ends, once. Nothing is repaired, retried or
  reconnected.
- **What it holds.** No key. It takes no argument, reads no environment
  and no configuration, writes no file, makes no network call and writes
  nothing to its error stream. It logs at most one line, under the
  category `link`: the closed code its link ended with.
- **The bundle.** `make` signs the helper after the channel server and
  before the app, as `com.muratalkan.napcat.link`, with no entitlements.
  The release check refuses a bundle whose link helper is missing, is
  signed under another identifier or for another team than the app,
  carries entitlements, or differs from the app in the hardened runtime.
- **Never-sent floor.** NapCat's own names gain `napcat-link`. A prompt
  that holds it is never sent (`floor.ownNames`, under every setting). No
  name is removed or changed, and the floor can only keep a prompt.
- **Fail closed.** Anything outside these rules ends the link.
- **Tests and locks.** `LinkRelayTests` holds the relay to each rule
  above, with 10,000 seeded lines a side; `LinkShellTests` runs the shell
  over a listener in a scratch home and pipes. `LinkStructureTests` pins
  `main`, the text's one site, the path's and the clock's one reader, the
  place's one comparison and the log's one line, whole, and each file's
  imports exactly. It keeps the two folders off the environment,
  arguments, files, preferences, the keychain, sockets of their own, the
  network, printing and traps, and lets them spawn no process and load no
  library by name. Every lock over the Mac's sources ("the four targets"
  above) reads the two folders too, and takes the helper's lines one by
  one where it pins lines: its one connection, its one write toward the
  session, its error stream's one line and the lines that name the
  frames. Its `main` is the one file with statements at its top level, and
  is pinned whole. No other target names the helper, its types or the
  armed file, but for the never-sent floor's one line and, since #382, the
  armed file's name on the Replies switch's one line.

## The Replies switch (#382)

#382 gives the Mac its Replies switch and every path that ends replies.
The switch is off by default, and only the switch in NapCat's Settings on
this Mac turns Replies on.

- **The switch** (Settings › Claude, group Replies). The stored value
  (`remoteApprovalsRepliesEnabled`) reads on only when NapCat's own
  preferences and the defaults search list both hold true. Off, no reply
  link's host is started: no socket, no link, no armed file and no offer.
  The deletion of the reply records NapCat remembers runs whatever the
  switch says.
- **On.** Replies come on only in a build that can reach iCloud, with a
  paired iPhone read at that moment and no stop in force, and only once
  the host answers that it listens. Otherwise they read as not listening,
  with one closed reason (no iCloud, no paired iPhone, the socket could
  not be opened), and NapCat tries again when the menu or Settings opens.
  The pairing is read off the main actor. The host is built at most once
  while NapCat runs, on one line of `RepliesController.swift`.
- **The armed file.** An empty file only this user can read,
  `napcat-reply-armed` in the approvals folder, there while Replies are
  on. It tells a session's side whether to try the link and is never
  authority: the socket is the door, and NapCat never reads the file. It
  is made fresh, following no link, after the host answered that it
  listens, and removed with every off and at launch. The link's helper
  holds the same place as a constant of its own; a test keeps the two
  equal.
- **Every off ends every open reply.** Each path hands the host its own
  cause, waits for the host's stop, then removes the armed file. None
  reads the pairing first.

  | Path | Cause | The stored switch |
  | :- | :- | :- |
  | The owner's switch-off | `repliesOff` | written off, and kept |
  | The host's own off | `repliesOff` | written off, and kept |
  | A stop found from the iPhone | `remoteStop` | written off, and kept |
  | Unpair, and its Try Again | `unpaired` | written off, and kept |
  | A new pairing | `pairingReplaced` | kept as it is |
  | No paired iPhone read | `pairingNotLive` | kept as it is |
  | Quitting NapCat | `quit` | kept as it is |

- **Unpair** ends replies before anything of the pairing is touched:
  before the live marker's removal, the record of the Unpair and the
  keychain.
- **A new pairing.** Every commit of a pairing ends every open reply
  before the pairing's one write. Once the commit has returned, the
  switch is read again, with a fresh reading of the pairing.
- **The host's own off.** When a session reports a reply it could not
  confirm, reports one as a command, or sends no word after one, NapCat
  turns Replies off on this Mac until they are turned on here. The stored
  switch is written off and read back. One of three fixed lines says so
  under the switch and at the panel's top level, with a warning icon, and
  says where to turn Replies on: here under the switch, Settings › Claude
  in the panel. The owner's switch-on at this Mac alone clears it. Since
  #394 which line to show is kept in NapCat's own preferences as one of
  three closed codes, with nothing of a session or a reply, written in the
  main actor's step and read at launch from NapCat's own preferences
  alone. A launch that finds one starts with Replies off, and kept off,
  and the line is there again. For a reply that was not confirmed, or that
  no word came for, the line says its words may still be in that
  conversation: type nothing there, and clear or close it. For one
  reported as a command it says to check that session first.
- **A stop found from the iPhone** writes both switches off and reads them
  back. While it is in force no launch, no stored value and no menu or
  Settings open turns Replies on. The owner's Replies switch-on at the
  Mac then writes nothing and asks for the one re-arm ("Stop remote
  control, approvals"). A re-arm turns on exactly the switches whose own
  switch-on asked for it: the Replies switch never turns remote approvals
  on, nor the reverse. A switch-on made while a re-arm is out joins it.
  A re-arm that fails, an owner's off, Unpair, a stop found or quitting
  forgets who asked. The panel's line for a stop, or for a re-arm that
  was not confirmed, names both switches and says that the Replies switch
  is in Settings › Claude. While a re-arm is out, the panel also says
  what Replies do: turning back on, when the Replies switch asked, alone
  or with the other; or, when the approvals switch alone asked, a warning
  that Replies are still stopped and where to turn them on.
- **In reach.** The Settings window never grows past the part of the
  screen the menu bar and the Dock leave free, and opens whole inside
  it. A taller pane scrolls, so the Replies switch, **Unpair…** and
  Advanced are in reach on every screen; a pane that fits has its own
  height and does not scroll.
- **When offers do not get through (#425).** While Replies are on, one
  warning line takes the place of "On — listening" under the switch and
  shows at the panel's top level with its icon. It shows after an offer's
  save that failed, and after the second time iCloud did not answer for an
  offer, with none published in between: a stop record that was not read,
  or a save that was not confirmed. It then says what to check. It also
  shows when the armed file could not be made, and says to turn Replies off
  and on. When this Mac's key did not sign an offer or a status, it says so
  and says to pair the iPhone again. One line at a time, the newest reason. The
  next published offer clears it, and so does everything that ends Replies.
  It is kept in memory alone, holds nothing of a session, an offer or a
  reply, and turns nothing on or off.
- **The gear.** A host that could not listen, the line of the host's own
  off and the line for offers that do not get through raise the gear's
  badge. No iCloud and no paired iPhone show in words and raise none, as on
  the Remote approvals row.
- **Threads.** The main actor waits for the host in its start and its
  stop alone. The host never waits for the main actor. Since #388 offers,
  statuses and deletions share one queue of their own, and since #395 the
  fetches of replies run on it too; it waits on the host at the mint door
  alone, and neither the host nor the main actor waits on it. What became
  of an offer is handed to the main actor as one closed value, without
  waiting (#425).
- **Logs.** Closed codes in the category `replies`.
- **Fail closed.** Anything that is not read as on, paired and free of a
  stop keeps Replies off or not listening. A stored off that does not
  read back is one closed code, and Replies stay off all the same.
- **Locks.** `RepliesStructureTests` keeps the policy pure and changed by
  one member; the host's doors the switch uses to its start and its stop;
  the off path, the host's sink, the host's one construction, the
  factory, the three lines' two maps and the stop's own write whole; the armed
  file's name on one line of the app and on the link helper's one, its
  making on one and its removal on three;
  the host's file off the main queue; the lines that ask for the re-arm,
  the stored switch's writers, the kept code's one key and every call the
  app makes on the switch.
  Since #388 it also keeps the offer flow's one call of the mint door, the
  launch's one deletion pass, the two functions that read the signer's
  refusals, and the two lines that tell the policy of a reading. Since
  #395 it keeps the one line that hands a reply to the host, and the one
  that hands on a record that is not one. Since #425 it also keeps
  whole the one function that reads the offer flow's codes for the line,
  the hand-over to the main actor, and the line's two functions.

## Replies: the plugin in Claude Code (#387)

#387 gives Claude Code its end of the reply link: a plugin in NapCat's
bundle that starts the link's helper and submits a reply. Neither `make`
nor the app puts it into Claude Code: only the user does, with
`scripts/install-claude-plugin.sh` (see "Replies: installing the
plugin"). The file it looks for before it opens a link is made by the
Replies switch alone, which is off by default (see "The Replies switch").

- **Four files.** `Resources/claude` is a local marketplace with one
  plugin, `napcat`: `.claude-plugin/marketplace.json`, and under
  `plugins/napcat` the manifest `.claude-plugin/plugin.json`,
  `hooks/hooks.json` and the module `hooks/register.js`. `make` copies
  them into the app as `Contents/Resources/claude` and compares each
  copy with the committed file before it signs; the release check
  compares them again. The module imports nothing, and a test pins its
  bytes.
- **What it follows and calls.** Eleven events: `session.start`,
  `session.load`, `session.state`, `session.stop`, `session.end`,
  `session.receive`, `turn.start`, `turn.complete`, `prompt.submit`,
  `command.run` and the prompt hook, `classic.UserPromptSubmit`.
  Thirteen calls: `env.get` (for `HOME` alone), `fs.exists`,
  `session.surfaces`, `session.info`, `session.version`, `session.id`,
  `process.open`, `process.read`, `process.send`, `process.close`,
  `prompt.submit`, `turn.abort` and `ui.log`; it also reads its own
  folder, `plugin.root`. Claude Code's checker lists `process.spawn`
  beside `process.open`. The plugin writes no file, makes no network
  call and sets no environment variable.
- **A reply's text** is submitted through `prompt.submit` and nothing
  else, as bare text and as the user's own words. Claude Code marks
  that prompt as the plugin's. When the reply's turn has begun, one
  fixed line under the plugin's name says so in the transcript.
- **Where it acts.** Only from
  `/Applications/NapCat.app/Contents/Resources/claude/plugins/napcat`:
  loaded from any other folder, each hook passes its event on and does
  nothing else. It opens its link only in an interactive, local
  terminal session (not hosted, not on a remote workspace, not an
  agent's), on Claude Code 2.1.355 or later and on no version it lists
  as refused, and only while NapCat's armed file exists. It starts one
  program, the link's helper, by its full path and with no argument.
  The session ID it sends is held to the form the link's lines carry.
- **One reply at a time.** It answers ready for a slot only while the
  session is idle, nothing was heard since its own idle report, no
  earlier reply is still open and the slot is new. It submits the text
  only if all of that still holds, for that slot, within two seconds
  of its ready; otherwise it drops the text and says why, with a
  closed reason. It reports a reply as started only when the prompt
  hook heard the text once, its turn began at once with the same text,
  nothing else was heard between, and the submission settled into that
  turn with the same text.
- **A reply that does not start at once.** The prompt hook refuses the
  reply's text when it is heard late, after anything else or a second
  time, before it enters the conversation. The plugin cancels a turn
  that begins with that text late, after anything else or a second
  time, as it begins. A command raised by a reply's text is answered
  in place and does not run. After any of these, and after any reply
  it could not confirm, it reports once to NapCat and in the
  transcript, takes no further reply and opens no link in that
  session. One fixed line then says what became of a cancelled turn
  and tells the owner to close the session.
- **Everything else passes.** Every other prompt, command and event
  goes on unchanged, and no hook waits for the helper. While no reply
  is watched, the prompt hook reads nothing of a prompt. While one is
  watched, the plugin compares each prompt's and each new turn's text
  with the reply's, and holds the newest turn's text in memory for
  that until the watch ends. It sends, logs and writes none of these
  texts: the helper hears that an event happened, never what it said.
  The one text it sends is the end of the last answer it reported, and
  only when the helper asks.
- **Never-sent floor.** NapCat's own names gain `napcat-app`, the
  marketplace's name. A prompt that holds it is never sent
  (`floor.ownNames`, under every setting). No name is removed or changed,
  and the floor can only keep a prompt.
- **Fail closed.** Whatever is not as described here opens no link,
  submits no reply, or ends in the one report above.
- **Tests and locks.** `ReplyPluginModTests` runs the committed module in
  a JavaScript engine against a recorder in Claude Code's place, and holds
  it to each rule above, also in seeded orders of events.
  `ReplyPluginStructureTests` pins the folder's four files, the three
  manifests and the module's bytes, and keeps its events, its calls, its
  submission, its cancels, its answers and every text it shows to closed
  lists. Each name of Claude Code's that the module uses is called where
  it stands. Each value it shares with the wire, the host or the link's
  helper equals the one defined there. Only
  `scripts/install-claude-plugin.sh` holds a command that registers the
  plugin.
  `ChannelInstallStructureTests` pins the build's copies and comparisons
  and the release check's, whole.

## Replies: offers, statuses and deletion (#388)

#388 gives the Mac its reply offers: one signed record for an idle session,
one signed status for that offer, and the deletion of both. Offers are made
behind the Replies switch alone, which is off by default; the deletion of
what NapCat remembers runs whatever the switch says. How a reply is read and
delivered is in the next section. Nothing is armed.

- **An offer for each idle report.** When a session reports that it is idle
  after finishing a turn, NapCat makes an offer for that report, one try at
  a time. A newer report on the same link ends the older one's tries. An
  attempt begins no sooner than the slot table's spacing after the last
  offer on that link, on a clock that keeps counting while the Mac sleeps.
- **Tries (#429).** A try that ended because the stop was not read, the end
  of the message did not come in time or an earlier request for it was still
  out, the table refused the mint, the pairing key was not read, or the save
  failed or was not confirmed is followed by another: 30, 60 and 120 seconds
  after it ended, then every 300 seconds. A try begins, and an offer is made,
  only within 600 seconds of the report, on the same clock. Each one submits
  the deletion due first, if none is out, reads the stop, asks for the end of
  the message, and mints, signs and saves an offer of its own. Everything
  else ends the tries: a published offer, a sleep of the Mac since the
  report, a report that no longer stands, a closed link, a stop asked or
  found, and every other refusal. One function reads each end and says which
  it is.
- **The stop first.** An offer needs a read of the stop record, begun after
  the report, that found no stop. With a stop found, no offer is made. A
  stop switches Replies off through the one handler that approvals use
  ("Stop remote control, approvals"). A try whose read of the stop does not
  succeed makes no offer. The stopped fact is read again right before the
  slot is minted, and again before anything is signed.
- **What it shows.** NapCat asks the session for the end of its last message
  and takes the answer within two seconds, for that report alone. The offer
  shows the label the link stated and that end, as received, through the one
  gate ("Replies: the Mac's offer values").
- **Mint, sign, save.** The host mints the slot only while that same report
  stands. The offer's times are the mint's own answer, and it ends within
  ten minutes. The Mac signs exactly what the slot holds, stores the slot's
  name in its own preferences, and saves the record create-only. An offer or
  a status that NapCat cannot sign is not written.
- **What the save answers.** A save that failed, or whose name was taken,
  ends the slot with no status. A save that is not confirmed ends it
  `withdrawn`, with its status. After each of them the offer's and the
  reply's names are deleted at once.
- **Statuses.** Each slot gets at most one, signed once, with a code of the
  wire's closed list, and only when its offer was saved or not confirmed.
  The same signed record is submitted again after 10, 30 and 90 seconds
  until it is saved. A status that an off asks for is written after the host
  has stopped. NapCat starts no status write after an Unpair or a replaced
  pairing.
- **Once an off is asked.** NapCat starts no further write to a session, and
  a step that began before signs, stores and submits nothing for an offer
  any more. An offer whose save returns after it is deleted.
- **Deletion.** By the names of NapCat's own slots alone, never from a
  listing. The offer's and the reply's names are deleted normally when the
  slot ends; all three of a slot's names once more ten minutes after the
  offer's end time. A deletion that is not confirmed is tried again after
  10, 30 and 90 seconds, then every ten minutes and when the next offer is
  made. What is still owed when NapCat ends is taken up at the next launch.
  A name is forgotten only once that last deletion is confirmed. At launch,
  whatever the switch says and before the host can start, NapCat deletes the
  records of every slot it still remembers, and once more twenty minutes
  later; a run that ends sooner leaves the name for the next launch. A
  stored entry that is not a slot's one spelling names nothing.
- **The live database** stands behind the same iCloud entitlement check as
  the approvals', and admits an offer's creation, a status's creation, a
  fetch of the stop alone or with reply names, and a deletion of one slot's
  names. It refuses every other operation, the stop record's creation and
  its deletion included.
- **Claims.** The label and the end of the message are the session's own
  statements, shown as received.
- **Logs.** Closed codes and counts: never a label, a message, a text, a
  digest, a key or a signature.
- **Fail closed.** Anything above that is missing, late or not readable
  makes no offer. Nothing is repaired.
- **Locks.** The flow, the statuses, the remembered names and, since #395,
  the hand-over of replies are four files that hold no lock, wait on no
  queue by name, name no preferences and print nothing. The host's three
  hand-overs to them are pinned whole. Each door, each signature, each save,
  the stop's read and the deletion has one call site. The function that
  reads each try's end is pinned whole and has one call site. The remembered
  names are read on one line, from NapCat's own preferences alone, and
  written on one.

## Replies: how a reply reaches a session (#395)

#395 lets the Mac read the reply to an offer it made and hand it to the
link that offer was made for. All of it runs behind the Replies switch,
which is off by default. Nothing is armed.

- **What is asked for.** One fetch names the stop record and the reply of
  each open offer whose save iCloud confirmed, by those offers' own names.
  Nothing is listed, and no other name is asked for. One fetch is out at a
  time: every 2.5 seconds while the newest offer is under two minutes old,
  every ten seconds until ten minutes, every minute after that, and none
  while no offer is open and no try waits for one. While a report waits for
  its next try, no fetch runs on its account (#429).
  When iCloud asks for a pause, no fetch begins before it is over; NapCat
  holds it to a minute at most.
- **The stop first.** No fetch begins while a stop is in force. The stop is
  judged before any reply of the same fetch. Found: the one handler that
  approvals use runs, and no reply of that fetch is handed on. Not read as
  absent: no reply of it is handed on either. Nor is a reply of a fetch
  that began before Replies were switched off or stopped on this Mac: none
  of them is read.
- **Each reply by itself.** Right before a reply is handed to the link's
  host, NapCat reads again that no stop was asked since the fetch began,
  and last that none is in force. It does so for each reply of a fetch. A
  reply is read only once both hold.
- **What is read.** A reply only from a record of its type, in the
  approvals' zone, under the name asked for, with exactly the wire's
  fields. A record outside that is handed on as no reply: the host gets the
  slot it was asked for and nothing of the record.
- **On the host.** It reads the switch, takes the open slot and hands both
  to the verifier ("Replies: the wire core"). A reply that verifies is
  taken by its open slot alone, and a slot takes one. The link first gets
  the digest of the text. It gets the text once it has answered that it is
  ready, within two seconds, for that slot, that idle report and that
  session, and only while the switch still reads on. The text goes out in
  one frame, unchanged, to that link and no other.
- **Once an off is asked.** When Replies are switched off or stopped on
  this Mac, NapCat starts no further write to a session. A slot whose text
  went out before ends `unconfirmed`.
- **Deletion.** Each reply record NapCat has read is deleted, by its own
  name alone, whatever became of it, and its name is not asked for again
  until that deletion is confirmed. The name is deleted again with the
  offer's when the slot ends.
- **Claims.** The label is the session's own statement. No reply is matched
  by it: a reply belongs to its slot, and the slot to its link.
- **Logs.** Closed codes and counts: never a label, a message, a text, a
  digest, a key or a signature.
- **Fail closed.** Anything above that is missing, late or not readable
  delivers nothing. Nothing is repaired.
- **Locks.** The fetch, the stop's answer, the hand-over of a reply and
  that of a record that is not one each have one call site. The steps
  before a fetch, when it returns and before a hand-over are pinned whole,
  in their order.

## Replies: installing the plugin (#390)

#390 adds two user-run scripts: one puts the reply plugin into Claude Code,
the other takes it out. Nothing arms: the scripts turn nothing on in
NapCat, and the Replies switch, off by default, alone makes the file the
plugin looks for.

- **The installer** (`scripts/install-claude-plugin.sh`) is run as the
  owner's own user: never as root, no sudo, no argument, and with a home
  folder that exists. The place, the names and the team are its own text.
  It checks the bundle, then the receipt's folder, then what Claude Code
  has registered, and registers nothing until all three have passed. It
  calls Claude Code only after the first two.
- **The place.** The app is a real folder at exactly
  `/Applications/NapCat.app`, spelled so, on the startup volume. Every
  folder from `/` down to the helper's and the plugin's own is a real
  folder, and the helper and the plugin's four files are regular files.
  Each is owned by root or by the user, is not writable by others, is
  group-writable only for wheel or admin, and has no access-control entry
  that allows a change. The helper is executable and has one name on disk.
  The marketplace folder holds the four files and their folders, and
  nothing else.
- **The signatures.** The helper's and the app's verify, and the app's
  seal covers the helper and the plugin's files. The helper is signed
  under its own identifier. Both name NapCat's team, and each satisfies,
  for its own identifier, the requirement the channel's installer sets, so
  an ad-hoc build, an Apple Development build, or another team's, is
  refused. The helper has the hardened runtime's flag, and codesign prints
  no entitlements for it.
- **The manifests**, read once the seal has verified. The Info.plist names
  NapCat. The plugin's three manifests name the marketplace `napcat-app`
  with the one plugin `napcat` at `./plugins/napcat`, a version of three
  numbers and the one module `./register.js`. A value that is missing, is
  another one or is no text is refused.
- **The receipt's folder** is a real directory of the owner's, created if
  missing and forced to 0700, and the receipt is a regular file if it
  exists. It is checked before Claude Code is found or read, so a run that
  stops later can leave the folder in place.
- **Reading Claude Code.** Both scripts run Claude Code from `/` and read
  `claude plugin marketplace list --json` and `claude plugin list --json`
  through one reader, the same fixed text in both, which `osascript` runs.
  It takes one JSON value of the documented shape and prints a few fixed
  words, never the name of another plugin. Any other answer is unknown: it
  stops the installer, and is an error in the uninstaller, never "nothing
  to remove".
- **What the installer leaves alone.** A marketplace named `napcat-app`
  that is not the bundle's folder, a plugin named `napcat` from another
  marketplace or at another scope, and this plugin when the user disabled
  it each stay as they are, and the installer stops.
- **The registration** is made through Claude Code's own commands, at user
  scope: `claude plugin marketplace add` for the folder in the bundle, then
  `claude plugin install`. Each must answer that it was done. The list is
  then read back: the plugin once, at user scope, enabled, loaded from the
  bundle's own folder, without an error. When it is registered that way
  already, nothing is changed. A step that fails stops the run with an
  error that says what may be registered, and no receipt is written.
- **The receipt**, `napcat-link-registration` in the approvals folder
  (0600), is written last and replaced by rename. It holds the plugin's
  version as its manifest in the bundle names it, the marketplace folder
  and the date. NapCat does not read it.
- **After it.** New Claude Code sessions load the plugin by themselves,
  from the folder in the app. If the app is moved or renamed, the plugin
  stops until the app is back and the script is run again. Replies need
  Claude Code 2.1.355 or later: on an older version the plugin opens no
  link, and no reply reaches a session.
- **The uninstaller** (`scripts/uninstall-claude-plugin.sh`) uninstalls
  the plugin only when it is installed at user scope, the marketplace is
  NapCat's folder and the receipt records that same folder. The receipt is
  removed with the plugin, or when nothing is registered; in every other
  case it is kept, so that a later run can match it. No receipt is read or
  removed through a symlinked approvals folder, and a receipt that is
  itself a symlink is left alone, unread. Anything else named `napcat` or
  `napcat-app` is left alone and reported as an error, without saying what
  it is.
- **The marketplace's declaration** is removed by no script. The
  uninstaller reports it, ends with status 1 and names the command that
  removes it, `claude plugin marketplace remove napcat-app --scope user`.
  That command is the user's to run: Claude Code then also uninstalls every
  plugin installed from that marketplace, this plugin at another scope or
  for one project included, and deletes what those plugins saved. A second
  run checks that nothing is left.
- **Never-sent floor.** NapCat's privileged footprint gains
  `install-claude-plugin`, which stands in both scripts' names. A prompt
  that holds it is never sent (`floor.privilegedFootprint`, under every
  setting). No name is removed or changed, and the floor can only keep a
  prompt.
- **Fail closed.** A check that cannot be read counts as failed. When one
  of Claude Code's lists cannot be read, the installer registers nothing,
  and the uninstaller removes nothing and keeps the receipt.
- **Tests and locks.** `ReplyPluginInstallStructureTests` pins the house
  guards of both scripts, each function, the one place, the lines that name
  the helper, the reader's text, the order of the installer's steps and the
  conditions of the uninstaller's removal. It holds the team, the
  requirement, the identifier, the place, the names and the files to the
  ones defined elsewhere. `ReplyPluginInstallScriptTests` runs copies of
  both scripts in a scratch folder, with a scratch home and with `codesign`
  and `claude` stubbed: never this machine's Claude Code configuration,
  receipt or installed app.
