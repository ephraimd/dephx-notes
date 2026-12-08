#!/bin/bash
# Renews Dephx Notes on an iPad that was installed with a free Apple Account, whose installs
# stop opening after 7 days. Instructions for people and AI agents: SKILL.md in this folder.
#
#   reinstall.sh now            renew now (build the committed app and install it)
#   reinstall.sh status         when the install expires, and whether the schedule is on
#   reinstall.sh schedule-on    check once a day on this Mac and renew when 3 days are left
#   reinstall.sh schedule-off   stop the daily check and remove it completely
#   reinstall.sh scheduled      what the daily check runs (renews only when due)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
LABEL="com.yconsoft.dephx-notes.reinstall"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
WORK="$HOME/Library/Caches/DephxNotes-reinstall"
STATE="$HOME/Library/Application Support/DephxNotes-reinstall"
LOG="$HOME/Library/Logs/DephxNotes-reinstall.log"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
BUNDLE_ID="com.dephx.notes"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

# Defaults; config.local (kept out of git) overrides them. See config.example.
TEAM_ID=""
DEVICE=""
BRANCH="main"
RENEW_DAYS_BEFORE=3
SCHEDULE_HOUR=20
if [ -f "$HERE/config.local" ]; then . "$HERE/config.local"; fi

mkdir -p "$WORK" "$STATE" "$(dirname "$LOG")"

# Writes to the log, and to the screen too except in the background daily check.
log() {
    local line
    line="$(date '+%Y-%m-%d %H:%M')  $*"
    printf '%s\n' "$line" >>"$LOG"
    if [ -z "${QUIET:-}" ]; then printf '%s\n' "$line"; fi
}
fail() { log "FAILED: $*"; exit 1; }

notify() {
    local title=${1//\"/\'} message=${2//\"/\'}
    osascript -e "display notification \"$message\" with title \"$title\"" >/dev/null 2>&1 || true
}

epoch() { date -j -u -f "%Y-%m-%dT%H:%M:%SZ" "$1" +%s; }
pretty() { date -j -f %s "$(epoch "$1")" "+%a %-d %b, %H:%M"; }

profile_field() { # profile_field <file> <key>
    security cms -D -i "$1" 2>/dev/null | plutil -extract "$2" raw -o - - 2>/dev/null || true
}

installed_expiry() { cat "$STATE/expires" 2>/dev/null || true; }

# Prints "<identifier>\t<name>" for the iPad to use, or fails with a plain reason.
find_ipad() {
    local json="$WORK/devices.json"
    xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 \
        || fail "could not list devices (is Xcode installed?)"
    /usr/bin/python3 - "$json" "$DEVICE" <<'PY'
import json, sys
devices = json.load(open(sys.argv[1]))["result"]["devices"]
wanted = sys.argv[2].strip()
ipads = [d for d in devices if d["hardwareProperties"].get("deviceType") == "iPad"
         and d["connectionProperties"].get("pairingState") == "paired"]
if wanted:
    ipads = [d for d in ipads if wanted in (d["identifier"], d["deviceProperties"].get("name"))]
if not ipads:
    sys.exit("no paired iPad found" + (f" named {wanted}" if wanted else "")
             + ". Connect it with a cable once, unlock it and tap Trust.")
if len(ipads) > 1:
    sys.exit("more than one iPad is paired: set DEVICE in config.local to one of: "
             + ", ".join(d["deviceProperties"].get("name", d["identifier"]) for d in ipads))
d = ipads[0]
if d["connectionProperties"].get("tunnelState") == "unavailable":
    sys.exit(d["deviceProperties"].get("name", "The iPad") + " cannot be reached right now. "
             "Unlock it and keep it on the same Wi-Fi as this Mac, or connect the cable.")
print(d["identifier"] + "\t" + d["deviceProperties"].get("name", "iPad"))
PY
}

renew() {
    [ -n "$TEAM_ID" ] || fail "TEAM_ID is not set. Copy config.example to config.local and fill it in."
    local found id name
    found="$(find_ipad 2>&1)" || fail "$found"
    id="${found%%$'\t'*}"; name="${found#*$'\t'}"
    log "Renewing Dephx Notes on $name from branch $BRANCH"

    # Build the committed branch, never whatever is half-edited in the working folder.
    git -C "$REPO" rev-parse --verify --quiet "$BRANCH" >/dev/null || fail "branch $BRANCH does not exist"
    rm -rf "$WORK/src" && mkdir -p "$WORK/src"
    git -C "$REPO" archive "$BRANCH" | tar -x -C "$WORK/src"
    (cd "$WORK/src/apple" && xcodegen generate --quiet) >>"$LOG" 2>&1 || fail "could not create the Xcode project (is XcodeGen installed?)"

    # Xcode keeps reusing this app's signing profile until it expires, so a reinstall alone
    # adds no days. Moving the old profile aside makes Xcode fetch a fresh 7-day one.
    mkdir -p "$WORK/old-profiles"
    for f in "$PROFILES"/*.mobileprovision; do
        [ -e "$f" ] || continue
        if [ "$(profile_field "$f" Name)" = "iOS Team Provisioning Profile: $BUNDLE_ID" ]; then
            mv -f "$f" "$WORK/old-profiles/"
        fi
    done

    xcodebuild -project "$WORK/src/apple/DephxNotes.xcodeproj" -scheme DephxNotes -configuration Debug \
        -destination 'generic/platform=iOS' -derivedDataPath "$WORK/build" \
        -allowProvisioningUpdates -allowProvisioningDeviceRegistration \
        DEVELOPMENT_TEAM="$TEAM_ID" build >>"$LOG" 2>&1 \
        || fail "the build failed. Open Xcode > Settings > Accounts and check the Apple Account is signed in. Details: $LOG"

    local app="$WORK/build/Build/Products/Debug-iphoneos/DephxNotes.app" expires
    expires="$(profile_field "$app/embedded.mobileprovision" ExpirationDate)"
    [ -n "$expires" ] || fail "the built app has no signing profile"

    xcrun devicectl device install app --device "$id" "$app" >>"$LOG" 2>&1 \
        || fail "could not install on $name. Unlock it and keep it on the same Wi-Fi as this Mac, or connect the cable."

    rm -rf "$WORK/old-profiles"
    printf '%s' "$expires" >"$STATE/expires"
    printf '%s' "$name" >"$STATE/device"
    log "Done. Dephx Notes opens on $name until $(pretty "$expires")."
    notify "Dephx Notes renewed" "It opens on $name until $(pretty "$expires")."
}

# True when Dephx Notes is running on the iPad. Installing replaces the app, and iPadOS closes
# it on the spot, so a renewal while someone is writing would cut them off mid-sentence.
app_running() {
    local json="$WORK/processes.json"
    xcrun devicectl device info processes --device "$1" --json-output "$json" >/dev/null 2>&1 || return 1
    grep -q '/DephxNotes.app/' "$json"
}

scheduled() {
    local expires left found
    expires="$(installed_expiry)"
    if [ -n "$expires" ]; then
        left=$(( ($(epoch "$expires") - $(date +%s)) / 86400 ))
        if [ "$left" -gt "$RENEW_DAYS_BEFORE" ]; then
            log "Daily check: $left days left, nothing to do."
            return 0
        fi
        # With more than a day to spare, wait rather than close the app while it is open.
        if [ "$left" -ge 1 ] && found="$(find_ipad 2>/dev/null)" && app_running "${found%%$'\t'*}"; then
            log "Daily check: $left days left, but Dephx Notes is open on the iPad. Trying again tomorrow."
            return 0
        fi
    fi
    if ! (renew); then
        local reason
        reason="$(tail -n 1 "$LOG" | sed 's/^.*FAILED: //')"
        notify "Could not renew Dephx Notes" "${expires:+It stops opening $(pretty "$expires"). }$reason"
        return 1
    fi
}

schedule_on() {
    [ -n "$TEAM_ID" ] || fail "TEAM_ID is not set. Copy config.example to config.local and fill it in."
    mkdir -p "$(dirname "$PLIST")"
    # If this project folder is ever moved or deleted, the job removes itself instead of
    # failing quietly every day.
    local guard="if [ -f '$HERE/reinstall.sh' ]; then exec /bin/bash '$HERE/reinstall.sh' scheduled; else launchctl bootout gui/\$(id -u)/$LABEL; rm -f '$PLIST'; fi"
    cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/sh</string><string>-c</string><string>$guard</string></array>
  <key>StartCalendarInterval</key>
  <dict><key>Hour</key><integer>$SCHEDULE_HOUR</integer><key>Minute</key><integer>0</integer></dict>
  <key>StandardOutPath</key><string>$WORK/schedule-output.txt</string>
  <key>StandardErrorPath</key><string>$WORK/schedule-output.txt</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
    launchctl bootstrap "gui/$(id -u)" "$PLIST"
    log "Schedule on: checks daily at $SCHEDULE_HOUR:00 and renews when $RENEW_DAYS_BEFORE days or fewer are left."
    echo "Turn it off any time with: $HERE/reinstall.sh schedule-off"
}

schedule_off() {
    launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
    rm -f "$PLIST"
    log "Schedule off: nothing will run on this Mac until schedule-on is used again."
}

status() {
    local expires device
    expires="$(installed_expiry)"; device="$(cat "$STATE/device" 2>/dev/null || echo "the iPad")"
    if [ -n "$expires" ]; then
        local left=$(( ($(epoch "$expires") - $(date +%s)) / 3600 ))
        if [ "$left" -gt 0 ]; then
            echo "Install: Dephx Notes opens on $device until $(pretty "$expires") ($((left / 24)) days, $((left % 24)) hours left)."
        else
            echo "Install: expired on $(pretty "$expires"). Run: $HERE/reinstall.sh now"
        fi
    else
        echo "Install: not renewed by this script yet. Run: $HERE/reinstall.sh now"
    fi
    if launchctl print "gui/$(id -u)/$LABEL" >/dev/null 2>&1; then
        echo "Schedule: ON. Checks daily at $SCHEDULE_HOUR:00 (or when the Mac next wakes) and renews when $RENEW_DAYS_BEFORE days or fewer are left."
        echo "          Turn off with: $HERE/reinstall.sh schedule-off"
    else
        echo "Schedule: off. Nothing runs on its own."
    fi
    echo "Log: $LOG"
    if [ -f "$LOG" ]; then echo "Last entries:"; grep -E '^[0-9]{4}-' "$LOG" | tail -n 3 | sed 's/^/  /'; fi
}

case "${1:-}" in
    now) renew ;;
    status) status ;;
    schedule-on) schedule_on ;;
    schedule-off) schedule_off ;;
    scheduled) QUIET=1; scheduled ;;
    *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
