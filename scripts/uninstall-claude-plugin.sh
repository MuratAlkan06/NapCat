#!/bin/bash
# NapCat remote approvals: reverses scripts/install-claude-plugin.sh.
#
# USER-RUN, as yourself (never as root):
#     ./scripts/uninstall-claude-plugin.sh
# Agents must NEVER run this.
#
# Touches only what the installer registered. It reads both of Claude Code's
# lists,
#     claude plugin marketplace list --json
#     claude plugin list --json
# and goes on ONLY when all three hold: napcat@napcat-app is installed at user
# scope; the marketplace "napcat-app" is a directory source at NapCat's own
# marketplace folder; and the receipt records that same folder. Then:
#   1. the plugin is uninstalled, through Claude Code's own command line:
#          claude plugin uninstall napcat@napcat-app --scope user --json
#   2. the receipt, ~/Library/Application Support/NapCat/approvals/
#      napcat-link-registration, is removed with the plugin, or when nothing
#      is registered. In every other case it is kept, so that a later run
#      matches the registration against it. A symlink there is reported,
#      never followed, and so is a symlinked approvals folder, which the
#      installer refuses;
#   3. the marketplace's declaration is left as it is: this script never
#      removes one. The run reports it and ends with status 1, naming the
#      command that removes it:
#          claude plugin marketplace remove napcat-app --scope user
#      That command is yours to run: Claude Code then also uninstalls every
#      plugin you installed from that marketplace, this plugin at another
#      scope or for one project included, and deletes what those plugins
#      saved. To check that nothing is left, run this script again.
# Anything else named "napcat-app" or "napcat" is left alone and reported as
# an error, without saying what it is: this script cannot show the installer
# registered it. An answer it cannot read strictly is an error, never
# "nothing to remove". It removes no folder, and touches nothing in NapCat.app:
# the app may be gone, or elsewhere, when this runs.
#
# Error-collecting: it is safe to run when nothing was installed. It never
# edits Claude Code's configuration files or a shell profile by hand, and
# needs no administrator rights.
#
# Exit status: 0 when nothing the installer made is left (or none was
# there); 1 for an argument, as root, without a home folder, or when a step
# failed or something was left, each listed under "uninstall-claude-plugin
# finished WITH ERRORS". The run that uninstalls the plugin ends with 1: the
# marketplace is still declared. When that declaration is the only thing
# left, "Finished. One step is left for you" stands in place of the errors.

set -euo pipefail
# Your own PATH, kept only to find and run Claude Code, your own tool (an npm
# install of it needs `node` from your PATH). Every other command here runs on
# the pinned PATH below.
CALLER_PATH="$PATH"
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
umask 022
unset CDPATH

die() {
    echo "uninstall-claude-plugin: error: $*" >&2
    exit 1
}

# The one place the installer registers from. Only its text is used here.
APP="/Applications/NapCat.app"
MARKETPLACE_ROOT="$APP/Contents/Resources/claude"
PLUGIN_ROOT="$MARKETPLACE_ROOT/plugins/napcat"
MARKETPLACE_NAME="napcat-app"
PLUGIN_NAME="napcat"
PLUGIN_ID="$PLUGIN_NAME@$MARKETPLACE_NAME"
FAILURES=()

[ "$#" -eq 0 ] || die "usage: $0 (it takes no argument). Nothing was removed."
[ "$(id -u)" -ne 0 ] || die "run this as yourself, not as root: Claude Code keeps one configuration per user. Nothing was removed."
case "${HOME:-}" in
    /*) [ -d "$HOME" ] || die "your home directory $HOME does not exist. Nothing was removed." ;;
    *) die "HOME is not an absolute path. Nothing was removed." ;;
esac
# The app's seam folder (SeamPaths.directoryRelativePath); the receipt sits in it.
APPROVALS_DIR="$HOME/Library/Application Support/NapCat/approvals"
RECEIPT="$APPROVALS_DIR/napcat-link-registration"

# --- 1. The registration ---
CLAUDE_BIN="$(/usr/bin/env PATH="$CALLER_PATH" /usr/bin/which claude 2> /dev/null)" || CLAUDE_BIN=""
case "$CLAUDE_BIN" in
    /*) [ -x "$CLAUDE_BIN" ] || CLAUDE_BIN="" ;;
    *) CLAUDE_BIN="" ;;
esac

# Claude Code on your own PATH, run from / so that no project's own settings
# in the folder you ran this from can stand in for the user-scope ones the
# installer made.
claude_cli() {
    (cd / && /usr/bin/env PATH="$CALLER_PATH" "$CLAUDE_BIN" "$@")
}

# The one reader of Claude Code's answers, run by osascript, which macOS ships.
# Standard input must be UTF-8 holding one JSON value of the shape Claude
# Code documents for that command; anything else is an error, so the answer is
# unknown. It prints only the fixed words below, never a name or a path:
#   marketplaces: none (no marketplace has the name), ours (a directory
#     source at the marketplace folder) or other;
#   plugins: none, exact (one at user scope, enabled, loaded from the
#     plugin's folder, without an error), disabled or differs; then
#     "elsewhere" when it is also, or only, installed at another scope, and
#     "foreign" when another marketplace's plugin has the name;
#   marketplace-add, install, uninstall: ok.
ANSWER_READER='
function run(argv) {
    const [kind, marketplaceName, pluginName, marketplaceRoot, pluginRoot] = argv;
    const need = (holds) => { if (!holds) { throw new Error("unknown answer"); } };
    const isObject = (value) => typeof value === "object" && value !== null && !Array.isArray(value);
    const isText = (value) => typeof value === "string" && value !== "";

    const bytes = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
    const text = $.NSString.alloc.initWithDataEncoding(bytes, $.NSUTF8StringEncoding);
    need(!text.isNil() && text.dataUsingEncoding($.NSUTF8StringEncoding).isEqualToData(bytes));
    const answer = JSON.parse(text.js);

    if (kind === "marketplaces") {
        need(Array.isArray(answer));
        for (const entry of answer) { need(isObject(entry) && isText(entry.name) && isText(entry.source)); }
        const named = answer.filter((entry) => entry.name === marketplaceName);
        need(named.length <= 1);
        if (named.length === 0) { return "none"; }
        if (named[0].source !== "directory") { return "other"; }
        need(isText(named[0].path));
        return named[0].path === marketplaceRoot ? "ours" : "other";
    }

    if (kind === "plugins") {
        need(Array.isArray(answer));
        const named = [];
        for (const entry of answer) {
            need(isObject(entry) && isText(entry.id) && isText(entry.scope) && typeof entry.enabled === "boolean");
            const parts = entry.id.split("@");
            need(parts.length === 2 && parts.every(isText));
            if (parts[0] === pluginName) { named.push({ entry: entry, from: parts[1] }); }
        }
        const own = named.filter((plugin) => plugin.from === marketplaceName).map((plugin) => plugin.entry);
        const atUser = own.filter((entry) => entry.scope === "user");
        need(atUser.length <= 1);
        let words = ["none"];
        if (atUser.length === 1) {
            const { enabled, readFromFolder, errors } = atUser[0];
            need(readFromFolder === undefined || isText(readFromFolder));
            need(errors === undefined || (Array.isArray(errors) && errors.every((line) => typeof line === "string")));
            const loads = readFromFolder === pluginRoot && (errors === undefined || errors.length === 0);
            words = [!enabled ? "disabled" : (loads ? "exact" : "differs")];
        }
        if (own.length > atUser.length) { words.push("elsewhere"); }
        if (named.length > own.length) { words.push("foreign"); }
        return words.join(" ");
    }

    need(isObject(answer) && answer.command === kind && answer.outcome === "ok");
    if (kind === "marketplace-add") {
        need(answer.marketplace === marketplaceName);
    } else {
        need(kind === "install" || kind === "uninstall");
        need(answer.pluginId === pluginName + "@" + marketplaceName && answer.scope === "user");
    }
    return "ok";
}
'
# Every word the reader may print, after its kind. Any other word is an
# unknown answer too.
ANSWER_WORDS='^(marketplaces (none|ours|other)|plugins (none|exact|disabled|differs)( elsewhere)?( foreign)?|(marketplace-add|install|uninstall) ok)$'
read_answer() {
    local word
    word="$(osascript -l JavaScript -e "$ANSWER_READER" "$1" "$MARKETPLACE_NAME" "$PLUGIN_NAME" "$MARKETPLACE_ROOT" "$PLUGIN_ROOT" 2> /dev/null)" || return 1
    [[ "$1 $word" =~ $ANSWER_WORDS ]] || return 1
    printf '%s\n' "$word"
}

# Both lists. A command that ends in any status but 0 is unknown too
# (pipefail). Its messages are not shown: they may name your other plugins.
registered_marketplace() {
    claude_cli plugin marketplace list --json 2> /dev/null | read_answer marketplaces
}
registered_plugin() {
    claude_cli plugin list --json 2> /dev/null | read_answer plugins
}

# The marketplace folder the receipt records: its one "path=" line, read from
# at most its first 1 KiB, byte by byte (sed under LC_ALL=C, the same in every
# locale). Status 1 (nothing printed) when the approvals folder is a symlink,
# the receipt is missing, a symlink or not a regular file, or it holds no
# single path line.
receipt_path() {
    local found
    if [ -L "$APPROVALS_DIR" ] || [ -L "$RECEIPT" ] || [ ! -f "$RECEIPT" ]; then
        return 1
    fi
    found="$(head -c 1024 "$RECEIPT" | LC_ALL=C sed -n 's/^path=//p')" || return 1
    case "$found" in
        "" | *$'\n'*) return 1 ;;
    esac
    printf '%s\n' "$found"
}

# Set when a registration may be left that the receipt still names.
KEEP_RECEIPT=""
leave() {
    FAILURES+=("$1")
    KEEP_RECEIPT=1
}
SEE_LISTS="See them with: claude plugin marketplace list, and: claude plugin list"
# A marketplace that stays declared: what removes it, and what else that
# command does.
MARKETPLACE_ADVICE="This script never removes a marketplace's declaration. To remove it yourself: claude plugin marketplace remove $MARKETPLACE_NAME --scope user (Claude Code then also uninstalls every plugin you installed from that marketplace, this plugin at another scope or for one project included, and deletes what those plugins saved). To check that nothing is left, run this script again"

if [ -z "$CLAUDE_BIN" ]; then
    leave "cannot find the claude command on your PATH; nothing was removed. Run this from the shell you start Claude Code in"
elif ! MARKETPLACE="$(registered_marketplace)" || ! PLUGIN="$(registered_plugin)"; then
    leave "cannot read Claude Code's marketplaces and plugins: it answered in a way this script does not recognise; nothing was removed. $SEE_LISTS"
else
    RECORDED="$(receipt_path)" || RECORDED=""
    case "$PLUGIN" in
        *" elsewhere"*)
            FAILURES+=("left alone: $PLUGIN_ID is installed at another scope, where the installer never puts it. $SEE_LISTS") ;;
    esac
    case "$PLUGIN" in
        *" foreign"*) FAILURES+=("left alone: a plugin named $PLUGIN_NAME is installed from another marketplace. $SEE_LISTS") ;;
    esac
    if [ "$MARKETPLACE" = "other" ]; then
        leave "left alone: the marketplace registered as $MARKETPLACE_NAME is not NapCat's folder $MARKETPLACE_ROOT; nothing was removed. $SEE_LISTS"
    elif [ "$MARKETPLACE" = "none" ] && [ "${PLUGIN%% *}" = "none" ]; then
        echo "ok: neither the marketplace $MARKETPLACE_NAME nor the plugin $PLUGIN_ID (user scope) is registered; nothing to remove"
    elif [ "$MARKETPLACE" != "ours" ]; then
        leave "left alone: the plugin $PLUGIN_ID (user scope) is registered without the marketplace $MARKETPLACE_NAME, not as the installer leaves them. $SEE_LISTS"
    elif [ "${PLUGIN%% *}" = "none" ]; then
        leave "left alone: the marketplace $MARKETPLACE_NAME is declared, at $MARKETPLACE_ROOT, without the plugin $PLUGIN_ID (user scope). $MARKETPLACE_ADVICE"
    elif [ "$RECORDED" != "$MARKETPLACE_ROOT" ]; then
        leave "left alone: $PLUGIN_ID is registered, but no readable receipt records $MARKETPLACE_ROOT, so this script cannot show the installer registered it. To uninstall it yourself: claude plugin uninstall $PLUGIN_ID --scope user; then run this script again. $SEE_LISTS"
    elif UNINSTALLED="$(claude_cli plugin uninstall "$PLUGIN_ID" --scope user --json | read_answer uninstall)" && [ "$UNINSTALLED" = "ok" ]; then
        echo "removed: the plugin $PLUGIN_ID (user scope)"
        # The marketplace's declaration stays: this script never removes one.
        FAILURES+=("the marketplace $MARKETPLACE_NAME is still declared, at $MARKETPLACE_ROOT. $MARKETPLACE_ADVICE")
    else
        leave "claude plugin uninstall did not answer that $PLUGIN_ID was removed (any message of its own is above). $SEE_LISTS"
    fi
fi

# --- 2. The receipt ---
if [ -L "$APPROVALS_DIR" ]; then
    FAILURES+=("$APPROVALS_DIR is a symlink, which the installer refuses; no receipt was read or removed through it, check it by hand")
elif [ -n "$KEEP_RECEIPT" ]; then
    if [ -e "$RECEIPT" ] || [ -L "$RECEIPT" ]; then
        echo "kept: $RECEIPT, for the registration reported below"
    fi
elif [ -L "$RECEIPT" ]; then
    FAILURES+=("$RECEIPT is a symlink, which the installer never writes; left alone, check it and remove it by hand")
elif [ -f "$RECEIPT" ]; then
    if rm -f "$RECEIPT"; then
        echo "removed: $RECEIPT"
    else
        FAILURES+=("could not remove $RECEIPT")
    fi
elif [ -e "$RECEIPT" ]; then
    FAILURES+=("$RECEIPT is not a regular file, which the installer never writes; left alone")
else
    echo "ok: $RECEIPT not present; nothing to remove"
fi

if [ "${#FAILURES[@]}" -gt 0 ]; then
    echo "" >&2
    # The marketplace's declaration is the only thing left: nothing failed,
    # and the step is yours. Beside a second entry of any kind, or with a
    # receipt still there, it is listed as an error like the rest.
    if [ "${#FAILURES[@]}" -eq 1 ] && [[ "${FAILURES[0]}" == *"$MARKETPLACE_ADVICE" ]] \
        && [ ! -e "$RECEIPT" ] && [ ! -L "$RECEIPT" ]; then
        echo "${FAILURES[0]}" >&2
        echo "Finished. One step is left for you: see above." >&2
        exit 1
    fi
    echo "uninstall-claude-plugin finished WITH ERRORS:" >&2
    for failure in "${FAILURES[@]}"; do
        echo "  - $failure" >&2
    done
    exit 1
fi

echo "Done. New Claude Code sessions start without the plugin."
exit 0
