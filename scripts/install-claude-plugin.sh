#!/bin/bash
# NapCat remote approvals: registers the reply plugin bundled in NapCat.app
# with Claude Code.
#
# USER-RUN, as yourself (never as root):
#     ./scripts/install-claude-plugin.sh
# It takes no argument and no option, and the place, the names and the team it
# checks are its own text: NapCat is accepted at one place,
# /Applications/NapCat.app. Agents must NEVER run this.
#
# What it does, in order, stopping at the first failure:
#   1. checks itself: no argument, not root, a home folder that exists;
#   2. checks the place, before anything in it is used: the app is a real
#      folder at exactly that path, on the startup volume; every folder from /
#      down to the helper's and the plugin's own is a real folder, owned by
#      root or by you, not writable by others, and group-writable only for
#      the groups wheel and admin; the helper and the plugin's four files are
#      regular files under the same rule; the helper is executable and has
#      exactly one name on disk; no access-control entry on any of them allows
#      a change; and the marketplace folder, Contents/Resources/claude, holds
#      the four files and their folders, and nothing else;
#   3. verifies the signatures: `codesign --verify --strict` on the helper,
#      Contents/MacOS/napcat-link, then on the app (whose seal covers the
#      helper and the plugin's files); the helper's signing identifier; the
#      team, NapCat's own (TEAM_IDENTIFIER below), named by both; a code
#      requirement for each that only a Developer ID Application certificate
#      Apple issued to that team meets, so an ad-hoc build, an Apple
#      Development build, or another team's, is refused; the helper carries
#      the hardened-runtime flag and no entitlement; only then does it read
#      the bundle's Info.plist (NapCat's bundle identifier) and the plugin's
#      three manifests, which must name the marketplace "napcat-app" with
#      the one plugin "napcat" at ./plugins/napcat, a version of three
#      numbers, and the one module ./register.js;
#   4. checks the receipt's folder, BEFORE anything is registered: the
#      approvals folder must be a real directory of yours, not a symlink (it
#      is created if missing, and its mode forced to 0700, before Claude Code
#      is found or read, so a run that stops before registering may leave that
#      folder behind), and the receipt in it, if any, a regular file;
#   5. reads what Claude Code has registered, with
#          claude plugin marketplace list --json
#          claude plugin list --json
#      A marketplace named "napcat-app" that is not this bundle's folder, a
#      plugin named "napcat" from anywhere else or at another scope, and this
#      plugin when you disabled it, are each left as they are, and the script
#      stops. An answer it cannot read strictly stops it too;
#   6. registers the plugin at user scope, through Claude Code's own commands:
#          claude plugin marketplace add <the marketplace folder> --scope user --json
#          claude plugin install napcat@napcat-app --scope user --json
#      and reads the list back: exactly one napcat@napcat-app, at user scope,
#      enabled, loaded from the bundle's own folder, without an error. When it
#      is registered that way already, nothing is changed;
#   7. writes the receipt, mode 0600, holding the plugin's version as its
#      manifest in the bundle names it, the marketplace folder and the date
#      (UTC): ~/Library/Application Support/NapCat/approvals/
#      napcat-link-registration (replaced by rename, never written through).
#
# It never edits Claude Code's configuration files or a shell profile by hand
# (only Claude Code's own commands change its configuration), never prints
# what another plugin or marketplace is, turns nothing on in NapCat, and needs
# no administrator rights. Undo with ./scripts/uninstall-claude-plugin.sh and
# the one command it names.
#
# Exit status: 0 once the plugin is registered (or already was) and the
# receipt is written; 1 when it refuses or a step fails, after one
# "install-claude-plugin: error:" line that says why and what changed (every
# refusal before step 6 says "Nothing was registered.").

set -euo pipefail
# Your own PATH, kept only to find and run Claude Code, your own tool (an npm
# install of it needs `node` from your PATH). Every other command here runs on
# the pinned PATH below.
CALLER_PATH="$PATH"
PATH=/usr/bin:/bin:/usr/sbin:/sbin; export PATH
umask 022
unset CDPATH

die() {
    echo "install-claude-plugin: error: $*" >&2
    exit 1
}
# A refusal before anything is registered.
refuse() {
    die "$* Nothing was registered."
}

# The one place NapCat is accepted from. Every other path in the bundle is
# built from it.
APP="/Applications/NapCat.app"
LINK_HELPER="$APP/Contents/MacOS/napcat-link"
MARKETPLACE_ROOT="$APP/Contents/Resources/claude"
PLUGIN_ROOT="$MARKETPLACE_ROOT/plugins/napcat"
# The plugin's four files: the marketplace's manifest, then the plugin's own.
PLUGIN_FILES=(
    "$MARKETPLACE_ROOT/.claude-plugin/marketplace.json"
    "$PLUGIN_ROOT/.claude-plugin/plugin.json"
    "$PLUGIN_ROOT/hooks/hooks.json"
    "$PLUGIN_ROOT/hooks/register.js"
)
MARKETPLACE_NAME="napcat-app"
PLUGIN_NAME="napcat"
PLUGIN_ID="$PLUGIN_NAME@$MARKETPLACE_NAME"
# What the marketplace's manifest calls the plugin's folder, and the hooks
# file its module.
PLUGIN_SOURCE="./plugins/napcat"
PLUGIN_MODULE="./register.js"
LINK_IDENTIFIER="com.muratalkan.napcat.link"
BUNDLE_IDENTIFIER="com.muratalkan.napcat"
# NapCat's signing team, as in install-channel.sh.
TEAM_IDENTIFIER="HJSC985877"

# --- 1. This run ---
[ "$#" -eq 0 ] || refuse "usage: $0 (it takes no argument: NapCat is accepted only at $APP)."
MY_UID="$(id -u)" || refuse "cannot tell which user this is."
[ "$MY_UID" -ne 0 ] || refuse "run this as yourself, not as root: Claude Code keeps one configuration per user."
case "${HOME:-}" in
    /*) [ -d "$HOME" ] || refuse "your home directory $HOME does not exist." ;;
    *) refuse "HOME is not an absolute path." ;;
esac
# The app's seam folder (SeamPaths.directoryRelativePath); the receipt sits in it.
APPROVALS_DIR="$HOME/Library/Application Support/NapCat/approvals"
RECEIPT="$APPROVALS_DIR/napcat-link-registration"

# --- 2. The place ---
if [ -L "$APP" ] || [ ! -d "$APP" ]; then
    refuse "$APP is missing or is not a bundle directory (a symlink is refused)."
fi
# /bin/pwd prints the folder's name as the volume holds it, letter case
# included. Command substitution drops trailing newlines; the sentinel keeps
# every byte pwd printed for the comparison.
PHYSICAL_APP="$(cd -P -- "$APP" && /bin/pwd -P && echo .)" || refuse "cannot resolve $APP."
PHYSICAL_APP="${PHYSICAL_APP%??}"
[ "$PHYSICAL_APP" = "$APP" ] || refuse "$APP does not resolve to itself (a folder above it is a symlink, or its name is spelled another way)."

# The startup volume: the device of its data volume, where /Applications is,
# or that of /.
device_of() {
    stat -f %d "$1" 2> /dev/null
}
APP_DEVICE="$(device_of "$APP")" || refuse "cannot tell which volume $APP is on."
DATA_DEVICE="$(device_of /System/Volumes/Data)" || DATA_DEVICE="none"
ROOT_DEVICE="$(device_of /)" || ROOT_DEVICE="none"
if [ "$APP_DEVICE" != "$DATA_DEVICE" ] && [ "$APP_DEVICE" != "$ROOT_DEVICE" ]; then
    refuse "$APP is not on the startup volume."
fi

# Every folder on the way: from / down to the app, then those in the bundle
# that hold the helper and the plugin's files.
FOLDERS=(
    "$APP"
    "$APP/Contents"
    "$APP/Contents/MacOS"
    "$APP/Contents/Resources"
    "$MARKETPLACE_ROOT"
    "$MARKETPLACE_ROOT/.claude-plugin"
    "$MARKETPLACE_ROOT/plugins"
    "$PLUGIN_ROOT"
    "$PLUGIN_ROOT/.claude-plugin"
    "$PLUGIN_ROOT/hooks"
)
ABOVE="$APP"
while [ "$ABOVE" != "/" ]; do
    ABOVE="${ABOVE%/*}"
    ABOVE="${ABOVE:-/}"
    FOLDERS=("$ABOVE" "${FOLDERS[@]}")
done

# What is wrong with $1, or nothing: `stat` reads the entry itself, never what
# a link points to. $2 is the type it must have (4 a folder, 10 a regular
# file), $3 that type's name.
ownership_fault() {
    local found type mode owner group
    found="$(stat -f '%Hp %Lp %u %g' "$1" 2> /dev/null)" || { echo "is missing"; return 0; }
    if [[ ! "$found" =~ ^([0-7]+)\ ([0-7]{1,3})\ ([0-9]+)\ ([0-9]+)$ ]]; then
        echo "cannot be checked"
        return 0
    fi
    type="${BASH_REMATCH[1]}"
    mode=$((8#${BASH_REMATCH[2]}))
    owner="${BASH_REMATCH[3]}"
    group="${BASH_REMATCH[4]}"
    if [ "$type" != "$2" ]; then
        echo "is not a $3 (a symlink is refused)"
    elif [ "$owner" -ne 0 ] && [ "$owner" -ne "$MY_UID" ]; then
        echo "is owned by neither root nor you"
    elif [ $((mode & 8#002)) -ne 0 ]; then
        echo "is writable by others"
    elif [ $((mode & 8#020)) -ne 0 ] && [ "$group" -ne 0 ] && [ "$group" -ne 80 ]; then
        echo "is writable by a group other than wheel or admin"
    fi
}

# The access-control entries that change nothing: any that denies, and one
# that allows only reading (with how it is inherited).
DENY_ENTRY='^ *[0-9]+: .+ deny [a-z_,]+$'
READ_RIGHT='(read|list|execute|search|readattr|readextattr|readsecurity|file_inherit|directory_inherit|limit_inherit|only_inherit)'
READ_ENTRY="^ *[0-9]+: .+ allow $READ_RIGHT(,$READ_RIGHT)*\$"
# What is wrong with $1's access-control entries, or nothing. `ls -e` prints
# one a line after the entry's own line; a line that is neither of the two
# kinds above is a fault.
access_fault() {
    local listing line
    listing="$(LC_ALL=C ls -lden "$1" 2> /dev/null)" || { echo "cannot be checked"; return 0; }
    case "$listing" in
        *$'\n'*) listing="${listing#*$'\n'}" ;;
        *) return 0 ;;
    esac
    while IFS= read -r line; do
        if [[ ! "$line" =~ $DENY_ENTRY ]] && [[ ! "$line" =~ $READ_ENTRY ]]; then
            echo "carries an access-control entry that allows a change"
            return 0
        fi
    done <<< "$listing"
}

for folder in "${FOLDERS[@]}"; do
    FAULT="$(ownership_fault "$folder" 4 folder)" || refuse "cannot check $folder."
    [ -z "$FAULT" ] || refuse "the folder $folder $FAULT."
done
for file in "$LINK_HELPER" "${PLUGIN_FILES[@]}"; do
    FAULT="$(ownership_fault "$file" 10 "regular file")" || refuse "cannot check $file."
    [ -z "$FAULT" ] || refuse "the file $file $FAULT."
done
[ -x "$LINK_HELPER" ] || refuse "the file $LINK_HELPER is not executable."
# The link count of the helper itself; one that cannot be read is refused.
LINK_COUNT="$(stat -f %l "$LINK_HELPER" 2> /dev/null)" || LINK_COUNT=""
[ "$LINK_COUNT" = "1" ] || refuse "the file $LINK_HELPER must have exactly one name on disk."
for entry in "${FOLDERS[@]}" "$LINK_HELPER" "${PLUGIN_FILES[@]}"; do
    FAULT="$(access_fault "$entry")" || refuse "cannot check $entry."
    [ -z "$FAULT" ] || refuse "$entry $FAULT."
done
# The marketplace folder holds the four files and their folders alone: `find`
# prints every entry in it that is neither. A listing that fails is refused.
KNOWN=()
for known in "${FOLDERS[@]}" "${PLUGIN_FILES[@]}"; do
    KNOWN+=(! -path "$known")
done
STRAY="$(find "$MARKETPLACE_ROOT" "${KNOWN[@]}" 2> /dev/null)" || STRAY="unread"
[ -z "$STRAY" ] || refuse "the folder $MARKETPLACE_ROOT must hold the plugin's four files and their folders, and nothing else."

# --- 3. The signatures, before anything in the bundle is used ---
codesign --verify --strict "$LINK_HELPER" || refuse "$LINK_HELPER fails codesign --verify --strict."
codesign --verify --strict "$APP" || refuse "$APP fails codesign --verify --strict."
HELPER_SIGNATURE="$(codesign -d --verbose=2 "$LINK_HELPER" 2>&1)" || refuse "codesign cannot describe $LINK_HELPER."
APP_SIGNATURE="$(codesign -d --verbose=2 "$APP" 2>&1)" || refuse "codesign cannot describe $APP."
grep -qxF "Identifier=$LINK_IDENTIFIER" <<< "$HELPER_SIGNATURE" \
    || refuse "$LINK_HELPER is not signed as $LINK_IDENTIFIER."

# The team a description names: its one TeamIdentifier line when that is an
# Apple team ID (ten capital letters and digits); nothing for an ad-hoc or
# unsigned build ("not set") or no such line; status 1 for anything else,
# or when sed fails. The local LC_ALL sets only this shell's own locale;
# sed gets its own, so a byte that is not UTF-8 reads the same everywhere.
signature_team() {
    local LC_ALL=C team
    team="$(LC_ALL=C sed -n 's/^TeamIdentifier=//p' <<< "$1")" || return 1
    case "$team" in
        "" | "not set") return 0 ;;
    esac
    [[ "$team" =~ ^[A-Z0-9]{10}$ ]] || return 1
    printf '%s\n' "$team"
}

# How an error names a team, or the lack of one.
team_label() {
    if [ -n "$1" ]; then
        echo "team $1"
    else
        echo "no team (an ad-hoc or unsigned build)"
    fi
}

HELPER_TEAM="$(signature_team "$HELPER_SIGNATURE")" || refuse "codesign names a malformed team for $LINK_HELPER."
APP_TEAM="$(signature_team "$APP_SIGNATURE")" || refuse "codesign names a malformed team for $APP."
[ "$HELPER_TEAM" = "$APP_TEAM" ] \
    || refuse "$LINK_HELPER is signed for $(team_label "$HELPER_TEAM"), but $APP for $(team_label "$APP_TEAM")."
[ "$APP_TEAM" = "$TEAM_IDENTIFIER" ] \
    || refuse "$APP and its helper are signed for $(team_label "$APP_TEAM"), not NapCat's team $TEAM_IDENTIFIER."
# Those lines are what each signature claims. Each must also satisfy a
# requirement anchored at Apple, for its own identifier: a Developer ID
# Application certificate, issued by Apple's Developer ID Certification
# Authority to NapCat's team (install-channel.sh names the two fields).
TEAM_REQUIREMENT="anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"$TEAM_IDENTIFIER\""
codesign --verify --strict -R "=identifier \"$LINK_IDENTIFIER\" and $TEAM_REQUIREMENT" "$LINK_HELPER" \
    || refuse "$LINK_HELPER is not signed as $LINK_IDENTIFIER with a Developer ID Application certificate Apple issued to team $TEAM_IDENTIFIER."
codesign --verify --strict -R "=identifier \"$BUNDLE_IDENTIFIER\" and $TEAM_REQUIREMENT" "$APP" \
    || refuse "$APP is not signed as $BUNDLE_IDENTIFIER with a Developer ID Application certificate Apple issued to team $TEAM_IDENTIFIER."
# The helper's own entitlements as an XML plist; no output at all means none.
HELPER_ENTITLEMENTS="$(codesign -d --entitlements - --xml "$LINK_HELPER" 2> /dev/null)" \
    || refuse "codesign cannot read the entitlements of $LINK_HELPER."
[ -z "$HELPER_ENTITLEMENTS" ] || refuse "$LINK_HELPER carries entitlements."
HELPER_FLAGS="$(LC_ALL=C sed -n 's/^CodeDirectory .* flags=0x[0-9a-f]*(\([^)]*\)).*$/\1/p' <<< "$HELPER_SIGNATURE")" \
    || refuse "cannot read the signature flags of $LINK_HELPER."
case ",$HELPER_FLAGS," in
    *,runtime,*) ;;
    *) refuse "$LINK_HELPER is signed without the hardened runtime." ;;
esac

# Read after the seal that covers it verified.
INFO_PLIST="$APP/Contents/Info.plist"
FOUND_BUNDLE_IDENTIFIER="$(plutil -extract CFBundleIdentifier raw -o - "$INFO_PLIST" 2> /dev/null)" || FOUND_BUNDLE_IDENTIFIER=""
[ "$FOUND_BUNDLE_IDENTIFIER" = "$BUNDLE_IDENTIFIER" ] || refuse "$APP is not NapCat (its bundle identifier is not $BUNDLE_IDENTIFIER)."

# The plugin in the bundle is not the one this script registers.
manifests_differ() {
    refuse "the plugin in $MARKETPLACE_ROOT is not the one this script registers: its manifests do not name the marketplace $MARKETPLACE_NAME with the one plugin $PLUGIN_NAME at $PLUGIN_SOURCE, a version of three numbers and the one module $PLUGIN_MODULE."
}
# The plugin's three manifests, read as Info.plist is, after the seal that
# covers them verified: they must name what this script registers. The
# plugin's version is kept for the receipt.
FOUND_MARKETPLACE_NAME="$(plutil -extract name raw -expect string -o - "${PLUGIN_FILES[0]}" 2> /dev/null)" || FOUND_MARKETPLACE_NAME=""
[ "$FOUND_MARKETPLACE_NAME" = "$MARKETPLACE_NAME" ] || manifests_differ
FOUND_PLUGIN_COUNT="$(plutil -extract plugins raw -o - "${PLUGIN_FILES[0]}" 2> /dev/null)" || FOUND_PLUGIN_COUNT=""
[ "$FOUND_PLUGIN_COUNT" = "1" ] || manifests_differ
FOUND_PLUGIN_ENTRY="$(plutil -extract plugins.0.name raw -expect string -o - "${PLUGIN_FILES[0]}" 2> /dev/null)" || FOUND_PLUGIN_ENTRY=""
[ "$FOUND_PLUGIN_ENTRY" = "$PLUGIN_NAME" ] || manifests_differ
FOUND_PLUGIN_SOURCE="$(plutil -extract plugins.0.source raw -expect string -o - "${PLUGIN_FILES[0]}" 2> /dev/null)" || FOUND_PLUGIN_SOURCE=""
[ "$FOUND_PLUGIN_SOURCE" = "$PLUGIN_SOURCE" ] || manifests_differ
FOUND_PLUGIN_NAME="$(plutil -extract name raw -expect string -o - "${PLUGIN_FILES[1]}" 2> /dev/null)" || FOUND_PLUGIN_NAME=""
[ "$FOUND_PLUGIN_NAME" = "$PLUGIN_NAME" ] || manifests_differ
PLUGIN_VERSION="$(plutil -extract version raw -expect string -o - "${PLUGIN_FILES[1]}" 2> /dev/null)" || PLUGIN_VERSION=""
[[ "$PLUGIN_VERSION" =~ ^[0-9]{1,9}[.][0-9]{1,9}[.][0-9]{1,9}$ ]] || manifests_differ
FOUND_MODULE_COUNT="$(plutil -extract modules raw -o - "${PLUGIN_FILES[2]}" 2> /dev/null)" || FOUND_MODULE_COUNT=""
[ "$FOUND_MODULE_COUNT" = "1" ] || manifests_differ
FOUND_MODULE="$(plutil -extract modules.0 raw -expect string -o - "${PLUGIN_FILES[2]}" 2> /dev/null)" || FOUND_MODULE=""
[ "$FOUND_MODULE" = "$PLUGIN_MODULE" ] || manifests_differ

# --- 4. The receipt's folder, before anything is registered ---
# The approvals folder is NapCat's seam folder too: a real directory of yours
# that nobody else can enter, the app's own rule.
[ ! -L "$APPROVALS_DIR" ] || refuse "$APPROVALS_DIR is a symlink; refusing to write the receipt through it."
mkdir -p "${APPROVALS_DIR%/*}" 2> /dev/null || refuse "cannot create ${APPROVALS_DIR%/*}."
[ -d "$APPROVALS_DIR" ] || mkdir -m 700 "$APPROVALS_DIR" 2> /dev/null || refuse "cannot create $APPROVALS_DIR."
if [ -L "$APPROVALS_DIR" ] || [ ! -d "$APPROVALS_DIR" ] || [ "$(stat -f %u "$APPROVALS_DIR")" != "$MY_UID" ]; then
    refuse "$APPROVALS_DIR is not a directory of yours; refusing to write the receipt there."
fi
chmod 700 "$APPROVALS_DIR" || refuse "cannot make $APPROVALS_DIR private."
if [ -L "$RECEIPT" ] || { [ -e "$RECEIPT" ] && [ ! -f "$RECEIPT" ]; }; then
    refuse "$RECEIPT is a symlink or not a regular file; refusing to write through it."
fi

# --- 5. What Claude Code has registered ---
CLAUDE_BIN="$(/usr/bin/env PATH="$CALLER_PATH" /usr/bin/which claude 2> /dev/null)" || CLAUDE_BIN=""
case "$CLAUDE_BIN" in
    /*) [ -x "$CLAUDE_BIN" ] || CLAUDE_BIN="" ;;
    *) CLAUDE_BIN="" ;;
esac
[ -n "$CLAUDE_BIN" ] || refuse "cannot find the claude command on your PATH. Run this from the shell you start Claude Code in."

# Claude Code on your own PATH, run from / so that no project's own settings
# in the folder you ran this from can stand in for the user-scope ones this
# script manages.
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

MARKETPLACE="$(registered_marketplace)" \
    || refuse "cannot read Claude Code's marketplaces: claude plugin marketplace list --json answered in a way this script does not recognise."
PLUGIN="$(registered_plugin)" \
    || refuse "cannot read Claude Code's plugins: claude plugin list --json answered in a way this script does not recognise."
[ "$MARKETPLACE" != "other" ] \
    || refuse "another marketplace is registered as $MARKETPLACE_NAME; it was left alone. See it with: 'claude plugin marketplace list'."
case "$PLUGIN" in
    *" elsewhere"* | *" foreign"*)
        refuse "a plugin named $PLUGIN_NAME is already installed from another marketplace or at another scope; it was left alone. See it with: 'claude plugin list'." ;;
    disabled)
        refuse "$PLUGIN_ID is installed but disabled; it was left as you set it. Enable it with: 'claude plugin enable $PLUGIN_ID --scope user'." ;;
esac

# --- 6. The registration ---
if [ "$MARKETPLACE" = "ours" ] && [ "$PLUGIN" = "exact" ]; then
    echo "ok:         $PLUGIN_ID is already registered from $MARKETPLACE_ROOT (user scope); registration unchanged."
else
    ADDED="$(claude_cli plugin marketplace add "$MARKETPLACE_ROOT" --scope user --json | read_answer marketplace-add)" || ADDED=""
    [ "$ADDED" = "ok" ] \
        || die "claude plugin marketplace add did not answer that $MARKETPLACE_NAME was added. No plugin was installed and no receipt was written; the marketplace may be declared. See it with: claude plugin marketplace list"
    INSTALLED="$(claude_cli plugin install "$PLUGIN_ID" --scope user --json | read_answer install)" || INSTALLED=""
    [ "$INSTALLED" = "ok" ] \
        || die "claude plugin install did not answer that $PLUGIN_ID was installed. The marketplace $MARKETPLACE_NAME is declared, the plugin may be installed, and no receipt was written. See what is left with ./scripts/uninstall-claude-plugin.sh."
    PLUGIN="$(registered_plugin)" || PLUGIN=""
    [ "$PLUGIN" = "exact" ] \
        || die "Claude Code does not list $PLUGIN_ID once, at user scope, enabled, loaded from $PLUGIN_ROOT, without an error. The marketplace $MARKETPLACE_NAME and the plugin may be registered, and no receipt was written. See what is left with ./scripts/uninstall-claude-plugin.sh."
    echo "registered: $PLUGIN_ID at user scope, from the marketplace $MARKETPLACE_NAME at $MARKETPLACE_ROOT"
fi

# --- 7. The receipt ---
receipt_failed() {
    die "cannot write $RECEIPT. $PLUGIN_ID is registered and no receipt was written. See what is left with ./scripts/uninstall-claude-plugin.sh."
}
REGISTERED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)" || receipt_failed
RECEIPT_TMP="$(mktemp "$APPROVALS_DIR/.napcat-link-registration.XXXXXXXX" 2> /dev/null)" || receipt_failed
trap 'rm -f "$RECEIPT_TMP"' EXIT
printf 'version=%s\npath=%s\ndate=%s\n' "$PLUGIN_VERSION" "$MARKETPLACE_ROOT" "$REGISTERED_AT" > "$RECEIPT_TMP" || receipt_failed
chmod 600 "$RECEIPT_TMP" || receipt_failed
# rename(2) replaces the receipt itself, never a file a link points to.
mv -f "$RECEIPT_TMP" "$RECEIPT" || receipt_failed
echo "receipt:    $RECEIPT (0600)"

echo ""
echo "New Claude Code sessions load the plugin by themselves; there is nothing to"
echo "add when you start one. If you move or rename NapCat.app, the plugin stops"
echo "until the app is back at $APP and you run this script again."
echo "Undo with ./scripts/uninstall-claude-plugin.sh and the one command it names."
exit 0
