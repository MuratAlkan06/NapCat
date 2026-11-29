#!/bin/bash
# NapCat "Claude is busy" hook installer (Track B, slice B1).
#
# USER-RUN, sudo-free:   ./scripts/install-claude-busy-hook.sh
# Agents must NEVER run this and must NEVER edit ~/.claude/settings.json.
#
# What it does:
#   1. copies claude-busy-hook.sh to the STABLE path
#      ~/.claude/hooks/napcat-busy-hook.sh (NOT under dist/, so `make clean`
#      never removes it) and chmods it 755 — written under a temporary name,
#      checked with `bash -n` and for its final `exit 0` line, then renamed
#      into place in one step;
#   2. creates the marker directory 700 if absent;
#   3. PRINTS the exact EXEC-FORM registration JSON to paste into
#      ~/.claude/settings.json BY HAND. This installer NEVER edits settings.json.
#
# EXEC FORM is the security control: `/usr/bin/env -i HOME=<home> /bin/bash
# <script>` strips $BASH_ENV and every exported BASH_FUNC_* before bash starts.
# Registering the bare script path (shell form) would reopen that
# pre-interpreter code-execution hole, so the printed registration is exec
# form only.

umask 022

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SRC="$SCRIPT_DIR/claude-busy-hook.sh"
HOOK_DIR="$HOME/.claude/hooks"
HOOK_DEST="$HOOK_DIR/napcat-busy-hook.sh"
MARKER_DIR="$HOME/Library/Application Support/NapCat/claude-busy"

# $1 as a JSON string literal, quotes included (audit F-7): backslash and
# double quote are escaped, and a control character is refused (status 1)
# instead of being printed into JSON you paste into settings.json by hand.
json_string() {
    case "$1" in
        *[[:cntrl:]]*) return 1 ;;
    esac
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    printf '"%s"' "$value"
}

# The test the hook's own damaged-file guard makes (its line 4), byte for
# byte: within the last 256 bytes of $1, the last non-blank line is exactly
# the final `exit 0` (spaces, tabs and blank lines may follow it). A copy
# cut short can still parse — at the end of a function, say — and the hook
# would then do nothing at all, so the installer refuses it. LC_ALL is C
# here, as it is for the hook under its `env -i` registration.
GUARD_RE=$'\nexit 0[\t\n ]*$'
ends_with_final_line() {
    local LC_ALL=C
    [[ $(/usr/bin/tail -c 256 -- "$1" 2>/dev/null) =~ $GUARD_RE ]]
}

if [ ! -f "$SRC" ]; then
    echo "error: $SRC not found — run this from the NapCat checkout." >&2
    exit 1
fi

# The exec-form command object, with this user's absolute paths as JSON
# string literals (F-7): never interpolated raw, so a quote or backslash in
# $HOME cannot break — or add to — the registration you paste.
if ! HOME_ARG_JSON="$(json_string "HOME=$HOME")" || ! HOOK_DEST_JSON="$(json_string "$HOOK_DEST")"; then
    echo "error: your home directory path contains a control character — nothing was installed." >&2
    exit 1
fi
EXEC_CMD='{"type":"command","command":"/usr/bin/env","args":["-i",'"$HOME_ARG_JSON"',"/bin/bash",'"$HOOK_DEST_JSON"'],"timeout":5}'

mkdir -p "$HOOK_DIR" || { echo "error: could not create $HOOK_DIR" >&2; exit 1; }
# The new copy is written under a temporary name in the same folder, checked
# with `bash -n` and for its final line, then renamed over the old copy in
# one step: a Claude session never runs a half-written hook, and a copy that
# does not parse, or does not end with its final `exit 0`, never replaces
# the one already installed.
HOOK_TMP="$(/usr/bin/mktemp "$HOOK_DIR/.napcat-busy-hook.XXXXXX")" || {
    echo "error: could not create a temporary file in $HOOK_DIR" >&2
    exit 1
}
if ! /usr/bin/install -m 755 "$SRC" "$HOOK_TMP"; then
    /bin/rm -f "$HOOK_TMP"
    echo "error: could not install the hook to $HOOK_DEST" >&2
    exit 1
fi
if ! /bin/bash -n "$HOOK_TMP" 2>/dev/null; then
    /bin/rm -f "$HOOK_TMP"
    echo "error: the copied hook does not parse as a bash script, so $HOOK_DEST was left as it was." >&2
    echo "       Check $SRC (a fresh checkout has an intact copy) and run this again." >&2
    exit 1
fi
if ! ends_with_final_line "$HOOK_TMP"; then
    /bin/rm -f "$HOOK_TMP"
    echo "error: the copied hook does not end with its final line, exit 0, so $HOOK_DEST was left as it was." >&2
    echo "       Check $SRC (a fresh checkout has an intact copy) and run this again." >&2
    exit 1
fi
if ! /bin/mv -f "$HOOK_TMP" "$HOOK_DEST"; then
    /bin/rm -f "$HOOK_TMP"
    echo "error: could not install the hook to $HOOK_DEST" >&2
    exit 1
fi
# The machine-readable stamp on line 2 of the hook — the same value NapCat's
# menu compares against to flag an out-of-date installed copy.
HOOK_VERSION="$(/usr/bin/sed -n 's/^# napcat-hook-version: \([0-9][0-9]*\)$/\1/p' "$HOOK_DEST" | /usr/bin/head -n 1)"
echo "installed: $HOOK_DEST (755, hook version ${HOOK_VERSION:-unknown})"

mkdir -p "$MARKER_DIR" && chmod 700 "$MARKER_DIR"
echo "ready:     $MARKER_DIR (700)"

cat <<JSON

Add these eight entries to the "hooks" object in ~/.claude/settings.json
(merge with any existing hooks; do not remove yours). Paste EXACTLY — the
exec form (/usr/bin/env -i …) is a security requirement, not cosmetic:

  "UserPromptSubmit": [ { "hooks": [ $EXEC_CMD ] } ],
  "Stop": [ { "hooks": [ $EXEC_CMD ] } ],
  "StopFailure": [ { "hooks": [ $EXEC_CMD ] } ],
  "SubagentStop": [ { "hooks": [ $EXEC_CMD ] } ],
  "SessionEnd": [ { "hooks": [ $EXEC_CMD ] } ],
  "Notification": [ { "hooks": [ $EXEC_CMD ] } ],
  "PreToolUse": [ { "matcher": "AskUserQuestion", "hooks": [ $EXEC_CMD ] } ],
  "PostToolUse": [ { "matcher": "AskUserQuestion", "hooks": [ $EXEC_CMD ] } ]

If you already have "PreToolUse" or "PostToolUse" entries, add the NapCat
object to that array instead of a second key. Keep the "AskUserQuestion"
matcher on both: the hook only needs that one tool.

JSON
echo "UPDATE: PreToolUse and PostToolUse are NEW in hook version 9. If you"
echo "        registered an earlier NapCat hook, ADD both entries above, each with"
echo "        its \"matcher\": \"AskUserQuestion\" — they let NapCat's waiting alert"
echo "        say when Claude is asking you a direct question. They never block or"
echo "        change the question. A NEW Claude Code session is needed to load them."

echo "UPDATE: SubagentStop is NEW in this version. If you registered an earlier"
echo "        NapCat hook, ADD the SubagentStop entry above — it keeps NapCat"
echo "        'busy' while a background subagent is still running after the main"
echo "        turn ends. A NEW Claude Code session is needed to load it."
echo "UPDATE: the Notification entry no longer has a matcher. If you registered an"
echo "        earlier NapCat hook, REMOVE  \"matcher\": \"idle_prompt\",  from your"
echo "        Notification entry — the hook now tells waiting-on-you notifications"
echo "        (permission prompts, MCP input requests) apart from idle ones, so it"
echo "        must receive every type. This run already refreshed the installed"
echo "        script copy. A NEW Claude Code session is needed to load it."
echo "Reminder: relaunch NapCat from this checkout before starting a new Claude session, so the app matches this hook's marker format."
echo "NOTE: hooks load at session start — open a NEW Claude Code session for"
echo "      this to take effect. Pause anytime by creating:"
echo "          $MARKER_DIR/DISABLED"
echo "      (or use NapCat's menu → Pause detection). Remove with"
echo "      scripts/uninstall-claude-busy-hook.sh."
exit 0
