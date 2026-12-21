#!/bin/bash
# Keeps Blunt alive on the owner's iPhone under a free Apple account, whose signing lasts seven days.
# Builds the `phone` branch and installs it when the installed signing has under three days left,
# or when `phone` has moved since the last install. Does nothing when the phone is out of reach.
#
#   ios/reinstall.sh                 check, and reinstall if needed
#   ios/reinstall.sh --force         reinstall now
#   ios/reinstall.sh --install-agent run the check every two hours through launchd
#   ios/reinstall.sh --remove-agent  stop running it
#
# The phone's UDID is read from BLUNT_DEVICE in ios/Config/Local.xcconfig, which git ignores.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
LOCAL="$REPO/ios/Config/Local.xcconfig"
STATE="$HOME/Library/Application Support/BluntReinstall"
WORK="$HOME/Library/Caches/BluntReinstall"
LOG="$HOME/Library/Logs/blunt-reinstall.log"
AGENT="$HOME/Library/LaunchAgents/local.blunt.reinstall.plist"
LABEL="local.blunt.reinstall"
REF="phone"
MARGIN=$((3 * 86400))

mkdir -p "$STATE" "$WORK" "$(dirname "$LOG")"
log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }
notify() { /usr/bin/osascript -e "display notification \"$1\" with title \"Blunt reinstall\"" >/dev/null 2>&1 || true; }

case "${1:-}" in
--install-agent)
    mkdir -p "$(dirname "$AGENT")"
    cat >"$AGENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key><array><string>/bin/bash</string><string>$REPO/ios/reinstall.sh</string></array>
    <key>StartInterval</key><integer>7200</integer>
    <key>RunAtLoad</key><true/>
    <key>StandardOutPath</key><string>/dev/null</string>
    <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$AGENT"
    echo "installed $AGENT; log at $LOG"
    exit 0 ;;
--remove-agent)
    launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
    rm -f "$AGENT"
    echo "removed"
    exit 0 ;;
--force | "") ;;
*) echo "unknown option $1" >&2; exit 2 ;;
esac

mkdir "$STATE/lock" 2>/dev/null || { log "another run is going; skipping"; exit 0; }
trap 'rmdir "$STATE/lock"' EXIT

DEVICE="$(sed -n 's/^BLUNT_DEVICE *= *//p' "$LOCAL" 2>/dev/null | tr -d ' ')"
[ -n "$DEVICE" ] || { log "no BLUNT_DEVICE in $LOCAL"; exit 1; }
COMMIT="$(git -C "$REPO" rev-parse --verify -q "$REF^{commit}")" || { log "no $REF branch"; exit 1; }

now=$(date +%s)
read -r had expires 2>/dev/null <"$STATE/installed" || { had=""; expires=0; }
if [ "${1:-}" != --force ] && [ "$had" = "$COMMIT" ] && [ $((expires - now)) -gt $MARGIN ]; then
    exit 0
fi

if ! xcrun devicectl --timeout 30 --quiet device info details --device "$DEVICE" >/dev/null 2>&1; then
    log "phone out of reach; signing ends $(date -r "$expires" '+%F %R' 2>/dev/null || echo unknown)"
    exit 0
fi

expiry_of() { security cms -D -i "$1" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null; }
epoch_of() { date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s; }

# Xcode reuses a cached profile while it is still valid, so drop ours when it is close to running out.
if [ $((expires - now)) -le $MARGIN ]; then
    ids="$(sed -n 's/^BLUNT_BUNDLE_ID *= *//p' "$LOCAL" | tr -d ' ')"
    for p in "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/"*.mobileprovision; do
        [ -e "$p" ] || continue
        app="$(security cms -D -i "$p" 2>/dev/null | plutil -extract Entitlements.application-identifier raw - 2>/dev/null || true)"
        case "$app" in *".$ids" | *".$ids.keyboard") rm -f "$p"; log "dropped old profile for $app" ;; esac
    done
fi

log "building $REF at ${COMMIT:0:7}"
rm -rf "$WORK/src"
mkdir -p "$WORK/src"
git -C "$REPO" archive "$COMMIT" | tar -x -C "$WORK/src"
cp "$LOCAL" "$WORK/src/ios/Config/Local.xcconfig"
if ! xcrun xcodebuild build -project "$WORK/src/ios/Blunt.xcodeproj" -scheme Blunt -configuration Release \
    -destination "id=$DEVICE" -derivedDataPath "$WORK/dd" -allowProvisioningUpdates >"$WORK/build.log" 2>&1; then
    log "build failed; see $WORK/build.log"
    notify "Build failed, nothing installed. See $WORK/build.log"
    exit 1
fi

APP="$WORK/dd/Build/Products/Release-iphoneos/Blunt.app"
codesign --verify --deep --strict "$APP"
ends="$(expiry_of "$APP/embedded.mobileprovision")"
ends_at=$(epoch_of "$ends")
for ext in "$APP"/PlugIns/*.appex; do
    e=$(epoch_of "$(expiry_of "$ext/embedded.mobileprovision")")
    [ "$e" -lt "$ends_at" ] && ends_at=$e
done

if ! xcrun devicectl --timeout 300 --quiet device install app --device "$DEVICE" "$APP" >>"$LOG" 2>&1; then
    log "install failed"
    notify "Install on the phone failed. See $LOG"
    exit 1
fi

echo "$COMMIT $ends_at" >"$STATE/installed"
log "installed ${COMMIT:0:7}; signing ends $(date -r "$ends_at" '+%F %R')"
if [ $((ends_at - now)) -le $MARGIN ]; then
    notify "Installed, but the signing still ends $(date -r "$ends_at" '+%a %R'). Open Xcode once to renew it."
fi
