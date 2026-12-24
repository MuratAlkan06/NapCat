APP_NAME := NapCat
DIST     := dist
APP      := $(DIST)/$(APP_NAME).app
BINARY   := .build/release/$(APP_NAME)

# F4 remote approvals: the channel server Claude Code spawns (the
# napcat-channel product) ships inside the bundle as a helper tool,
# Contents/MacOS/napcat-channel. It is signed BEFORE the app (nested code
# first), with the same CODESIGN command (so the same identity, and the
# hardened runtime with a real one), under its own identifier and with no
# entitlements, ever. ChannelInstallStructureTests keeps every copy of the
# identifier byte-identical to this one.
CHANNEL            := napcat-channel
CHANNEL_BINARY     := .build/release/$(CHANNEL)
CHANNEL_IDENTIFIER := com.muratalkan.napcat.channel

# F4 replies: the reply link's helper (the napcat-link product) ships inside
# the bundle as Contents/MacOS/napcat-link, signed like the channel server:
# after it and before the app, with the same CODESIGN command, under its own
# identifier and with no entitlements, ever. Nothing in the app starts it.
# ChannelInstallStructureTests keeps every copy of the identifier
# byte-identical to this one.
LINK            := napcat-link
LINK_BINARY     := .build/release/$(LINK)
LINK_IDENTIFIER := com.muratalkan.napcat.link

# F4 replies: Claude Code's plugin for replies, a local marketplace of four
# files, ships inside the bundle as Contents/Resources/claude. `make` copies
# the committed files and compares each copy with its source before anything
# is signed; a copy that differs stops the build. Nothing here or in the app
# puts the plugin into Claude Code: scripts/install-claude-plugin.sh does,
# when the user runs it.
PLUGIN_SOURCE := Resources/claude
PLUGIN_COPY   := $(APP)/Contents/Resources/claude

# Code-signing identity for the bundle. The default `-` is the ad-hoc signature
# a plain `make` has always produced: no certificate, no network. The release
# workflow passes a Developer ID identity instead (make SIGN_IDENTITY="...");
# any identity other than `-` also gets the hardened runtime and a secure
# timestamp, both of which notarization requires (the timestamp needs network).
# The ad-hoc branch spells out the exact command `make` has always run.
SIGN_IDENTITY := -

# CloudKit entitlements and the provisioning profile that grants them, for a
# Developer ID build only: the release workflow passes
# ENTITLEMENTS=Resources/NapCat.entitlements and PROVISIONING_PROFILE=<decoded
# .provisionprofile>. Both are empty by default, so a plain `make` stays
# unentitled (the app's entitlement probe then keeps it on ntfy). When set, the
# profile is installed as Contents/embedded.provisionprofile before signing and
# codesign gets --entitlements. Never commit a .provisionprofile.
# With SIGN_IDENTITY=- (the default, ad hoc), setting either one (on the
# command line or in the environment) is refused: AMFI kills an ad-hoc binary
# that claims restricted entitlements as soon as it launches.
ENTITLEMENTS ?=
PROVISIONING_PROFILE ?=

ifeq ($(strip $(SIGN_IDENTITY)),-)
CODESIGN := codesign --force -s -
ifneq ($(strip $(ENTITLEMENTS)$(PROVISIONING_PROFILE)),)
$(error ENTITLEMENTS and PROVISIONING_PROFILE need a real SIGN_IDENTITY: an ad-hoc signed (SIGN_IDENTITY=-) NapCat that claims restricted entitlements is killed by AMFI at launch. Unset both for a local build, or pass SIGN_IDENTITY=<Developer ID identity>)
endif
else
CODESIGN := codesign --force --options runtime --timestamp -s "$(SIGN_IDENTITY)"
endif

# With Command Line Tools only (no Xcode.app), SwiftPM fails to pass -F for
# the toolchain's Testing.framework to its derived test-runner target, so a
# bare `swift test` builds but silently SKIPS test execution (exit 0 with no
# tests run — do not trust it as green). `make test` passes the flags at the
# CLI level, which reaches every target, so tests really execute.
# See PLAN.md decision log 2026-07-09.
CLT_FRAMEWORKS := /Library/Developer/CommandLineTools/Library/Developer/Frameworks

# The SwiftPM flags of both test phases, chosen once, here: build-tests
# compiles with exactly these and run-tests looks for what was built with
# exactly these, so the two phases cannot disagree. Build flags only: a
# run-only option such as --filter would break `swift build`.
ifneq ($(wildcard $(CLT_FRAMEWORKS)),)
SWIFT_TEST_FLAGS := -Xswiftc -F"$(CLT_FRAMEWORKS)" \
	-Xlinker -F"$(CLT_FRAMEWORKS)" \
	-Xlinker -rpath -Xlinker "$(CLT_FRAMEWORKS)"
else
SWIFT_TEST_FLAGS :=
endif

.PHONY: all run test build-tests run-tests clean frames appicon iosicon smc release-artifacts

all: smc
	swift build -c release
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources/frames
	cp $(BINARY) $(APP)/Contents/MacOS/$(APP_NAME)
	install -m 0755 $(CHANNEL_BINARY) $(APP)/Contents/MacOS/$(CHANNEL)
	install -m 0755 $(LINK_BINARY) $(APP)/Contents/MacOS/$(LINK)
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	install -m 0755 Resources/napcat-watchdog.sh $(APP)/Contents/Resources/napcat-watchdog.sh
	install -m 0644 Resources/frames/*.png $(APP)/Contents/Resources/frames/
	iconutil -c icns Resources/AppIcon.iconset -o $(APP)/Contents/Resources/AppIcon.icns
	mkdir -p $(PLUGIN_COPY)/.claude-plugin $(PLUGIN_COPY)/plugins/napcat/.claude-plugin $(PLUGIN_COPY)/plugins/napcat/hooks
	install -m 0644 $(PLUGIN_SOURCE)/.claude-plugin/marketplace.json $(PLUGIN_COPY)/.claude-plugin/marketplace.json
	install -m 0644 $(PLUGIN_SOURCE)/plugins/napcat/.claude-plugin/plugin.json $(PLUGIN_COPY)/plugins/napcat/.claude-plugin/plugin.json
	install -m 0644 $(PLUGIN_SOURCE)/plugins/napcat/hooks/hooks.json $(PLUGIN_COPY)/plugins/napcat/hooks/hooks.json
	install -m 0644 $(PLUGIN_SOURCE)/plugins/napcat/hooks/register.js $(PLUGIN_COPY)/plugins/napcat/hooks/register.js
	cmp $(PLUGIN_SOURCE)/.claude-plugin/marketplace.json $(PLUGIN_COPY)/.claude-plugin/marketplace.json
	cmp $(PLUGIN_SOURCE)/plugins/napcat/.claude-plugin/plugin.json $(PLUGIN_COPY)/plugins/napcat/.claude-plugin/plugin.json
	cmp $(PLUGIN_SOURCE)/plugins/napcat/hooks/hooks.json $(PLUGIN_COPY)/plugins/napcat/hooks/hooks.json
	cmp $(PLUGIN_SOURCE)/plugins/napcat/hooks/register.js $(PLUGIN_COPY)/plugins/napcat/hooks/register.js
	$(CODESIGN) --identifier $(CHANNEL_IDENTIFIER) $(APP)/Contents/MacOS/$(CHANNEL)
	$(CODESIGN) --identifier $(LINK_IDENTIFIER) $(APP)/Contents/MacOS/$(LINK)
	$(if $(strip $(PROVISIONING_PROFILE)),install -m 0644 "$(strip $(PROVISIONING_PROFILE))" $(APP)/Contents/embedded.provisionprofile)
	$(CODESIGN)$(if $(strip $(ENTITLEMENTS)), --entitlements "$(strip $(ENTITLEMENTS))") $(APP)

# pkill only SIGNALS the running instance; `open` issued while it is still
# exiting can hand off to the dying process, and nothing launches. So wait for
# it to be gone first — bounded: up to ~5 s (50 polls of 0.1 s), then `open`
# regardless.
run: all
	pkill -x $(APP_NAME) || true
	@i=0; while pgrep -x $(APP_NAME) >/dev/null && [ $$i -lt 50 ]; do sleep 0.1; i=$$((i + 1)); done
	open $(APP)

# Release packaging: the bundle (`all`, signed with SIGN_IDENTITY — ad-hoc by
# default), then scripts/make-dmg.sh wraps it into dist/NapCat-<version>.dmg
# plus a .sha256 next to it. Unprivileged; the dmg itself is not signed here.
release-artifacts: all
	./scripts/make-dmg.sh

# make test = build-tests, then run-tests. CI runs `make test`.
#
# build-tests compiles the package and its tests (swift build --build-tests).
# A compile that fails with the known intermittent TestingMacros error below
# is retried ONCE, with a line saying so; any other failure, or a second
# failure, fails. If the flake outlasts the retry: rm -rf .build (keeps
# dist/), then make clean.
#
# run-tests runs what build-tests last built (swift test --skip-build): it
# never compiles and is never retried. It fails when there is no test build,
# and it fails a run that reports no test at all: swift test exits 0 then,
# as in the bare-`swift test` trap above.
#
# Only the run is sensitive to machine load, so a caller sharing this Mac can
# hold its test slot for the run alone:
#   make build-tests && <take the slot> && make run-tests
# Each phase keeps its output in .build/make-<phase>.log and starts by
# removing the old log, so its checks read only what this run printed. A
# phase that cannot remove the old log or start a new one says so and fails
# before anything is built or run. A log that could not be written whole
# fails the phase too, whatever swift returned. When the compile is retried,
# the first attempt's log is kept as .build/make-build-tests.first.log until
# the next build-tests.
#
# run-tests takes an optional test filter, read from the make command line
# only:
#   make run-tests TEST_FILTER=<pattern>
# runs only the tests whose names match <pattern> (swift test --filter). The
# pattern reaches swift as one unchanged argument: the recipe reads it from
# the shell variable RUN_TESTS_FILTER and never holds its text. A filtered
# run says so in its first and last lines (it is not a whole-suite result)
# and still fails when no test ran, naming the pattern. A TEST_FILTER from
# the environment never narrows a run: one line says it is ignored. An empty
# TEST_FILTER=, or one given to `make test` (which always runs the whole
# suite), stops make before anything runs.
TEST_COMPILE_FLAKE := plugin for module 'TestingMacros' not found

ifeq ($(origin TEST_FILTER),command line)
ifeq ($(strip $(value TEST_FILTER)),)
$(error TEST_FILTER is empty: give a pattern (make run-tests TEST_FILTER=<pattern>) or leave it out to run the whole suite)
endif
ifneq ($(filter test,$(MAKECMDGOALS)),)
$(error make test always runs the whole suite and takes no TEST_FILTER: run make build-tests, then make run-tests TEST_FILTER=<pattern>)
endif
unexport TEST_FILTER
override RUN_TESTS_FILTER := $(value TEST_FILTER)
export RUN_TESTS_FILTER
override RUN_TESTS_FILTERED := yes
else
override RUN_TESTS_FILTERED :=
endif
override RUN_TESTS_FILTER_FIRST := printf 'run-tests: filtered run, TEST_FILTER=%s: only the matching tests run; not a whole-suite result\n' "$$RUN_TESTS_FILTER"; trap 'printf "run-tests: end of the filtered run, TEST_FILTER=%s: not a whole-suite result\n" "$$RUN_TESTS_FILTER"' EXIT;
override RUN_TESTS_FILTER_NONE := printf 'run-tests: no test matched TEST_FILTER=%s\n' "$$RUN_TESTS_FILTER";
override RUN_TESTS_ENV_FILTER = $(if $(filter environment%,$(origin TEST_FILTER)),$(info run-tests: TEST_FILTER from the environment is ignored (a filter is read from the make command line only); running the whole suite))

define RUN_TESTS
$(RUN_TESTS_ENV_FILTER)$(if $(RUN_TESTS_FILTERED),$(RUN_TESTS_FILTER_FIRST))log=.build/make-run-tests.log; st=.build/make-run-tests.status; \
if ! { mkdir -p .build && rm -f "$$log" && touch "$$log"; } 2>/dev/null; then \
	echo "run-tests: could not remove the old $$log or start a new one; nothing was run"; \
	exit 1; \
fi; \
bin=`swift build --show-bin-path $(SWIFT_TEST_FLAGS)` || exit 1; \
if ! ls -d "$$bin"/*.xctest >/dev/null 2>&1; then \
	echo "run-tests: no test build in $$bin; run make build-tests first"; \
	exit 1; \
fi; \
rm -f "$$st"; \
{ swift test --skip-build $(SWIFT_TEST_FLAGS)$(if $(RUN_TESTS_FILTERED), --filter "$$RUN_TESTS_FILTER"); echo $$? > "$$st"; } 2>&1 | tee "$$log"; logged=$$?; \
rc=`cat "$$st" 2>/dev/null`; rm -f "$$st"; \
if [ $$logged != 0 ]; then \
	echo "run-tests: $$log does not hold everything the run printed, so the run does not count"; \
	exit 1; \
fi; \
[ "$$rc" = 0 ] || exit $${rc:-1}; \
if ! grep -Eq 'Test run with [1-9][0-9]* tests? .*passed' "$$log"; then \
	$(if $(RUN_TESTS_FILTERED),$(RUN_TESTS_FILTER_NONE))echo "run-tests: swift test exited 0 but reported no test run (no \"Test run with N tests ... passed\" line with N >= 1)"; \
	exit 1; \
fi
endef

build-tests:
	@log=.build/make-build-tests.log; first=.build/make-build-tests.first.log; st=.build/make-build-tests.status; \
	if ! { mkdir -p .build && rm -f "$$log" "$$first" && touch "$$log"; } 2>/dev/null; then \
		echo "build-tests: could not remove the old $$log and $$first or start a new log; nothing was built"; \
		exit 1; \
	fi; \
	attempt=1; \
	while :; do \
		rm -f "$$st"; \
		{ swift build --build-tests $(SWIFT_TEST_FLAGS); echo $$? > "$$st"; } 2>&1 | tee "$$log"; logged=$$?; \
		rc=`cat "$$st" 2>/dev/null`; rm -f "$$st"; \
		if [ $$logged != 0 ]; then \
			echo "build-tests: $$log does not hold everything the build printed, so the build does not count"; \
			exit 1; \
		fi; \
		[ "$$rc" = 0 ] && exit 0; \
		if [ $$attempt = 1 ] && grep -F 'error:' "$$log" | grep -Fq "$(TEST_COMPILE_FLAKE)"; then \
			if ! mv -f "$$log" "$$first" 2>/dev/null; then \
				echo "build-tests: could not keep the first attempt's log as $$first, so the compile is not retried"; \
				exit $${rc:-1}; \
			fi; \
			echo "build-tests: the compile failed with the known flake ($(TEST_COMPILE_FLAKE)); retrying it once"; \
			attempt=2; \
		else \
			[ $$attempt = 2 ] && echo "build-tests: the retry failed too; not retrying again"; \
			exit $${rc:-1}; \
		fi; \
	done

run-tests:
	@$(RUN_TESTS)

test: build-tests
	@$(RUN_TESTS)

clean:
	rm -rf .build $(DIST)

# Regenerates Resources/frames/*.png: idle from art/idle/idle00…idle16.png (the
# hand-drawn groom→sit cycle), run, rare, rise and down from art/run/.
# Output is byte-deterministic (self-contained PNG encoder + pure processing,
# no timestamps), so rerunning leaves `git status` clean. Frames are committed AND
# regenerable; `make all` copies the committed PNGs into the app bundle without
# re-rendering.
frames:
	swift scripts/render_frames.swift

# Regenerates Resources/AppIcon.iconset/*.png, the app icon ("Night Groom"):
# the grooming cat from art/groom-source.png re-inked on a night-blue squircle,
# with hand-tuned 32/16 px cells. Byte-deterministic like `frames`; the iconset
# PNGs are committed AND regenerable. `make all` compiles the committed iconset
# into the bundle's AppIcon.icns with iconutil; the .icns is never committed
# (iconutil's container bytes are not stable across macOS versions).
appicon:
	swift scripts/render_appicon.swift Resources/AppIcon.iconset

# Regenerates the iPhone app's icon, ios/NapCatPhone/.../AppIcon.appiconset/
# AppIcon.png: variant b of scripts/render_ios_icon.swift, the Night Groom
# composition full bleed in a tight crop on the cat, one 1024x1024 8-bit RGB
# PNG with no alpha.
# Byte-deterministic like `frames`; the PNG is committed AND regenerable.
# `make` never builds ios/ (Xcode's actool compiles the asset catalog).
iosicon:
	swift scripts/render_ios_icon.swift --variant b ios/NapCatPhone/NapCatPhone/Assets.xcassets/AppIcon.appiconset/AppIcon.png

# Vendored GPL-2.0 smc CLI (third_party/smc/PROVENANCE.md). Native arch build;
# NOT bundled into the .app and NOT installed anywhere — the user-run
# scripts/setup.sh copies it to /usr/local/napcat/smc (P3b). It runs as root
# via sudoers, so it is built with warnings on, format-security as an error
# (no user text as a format string) and FORTIFY_SOURCE bounds checks.
smc: $(DIST)/smc

$(DIST)/smc: third_party/smc/smc.c third_party/smc/smc.h
	mkdir -p $(DIST)
	cc -Wall -Wformat-security -Werror=format-security -O2 -D_FORTIFY_SOURCE=2 -DCMD_TOOL_BUILD third_party/smc/smc.c -framework IOKit -framework CoreFoundation -o $(DIST)/smc
