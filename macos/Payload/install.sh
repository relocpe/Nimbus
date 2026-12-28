#!/bin/sh
set -eu

SOURCE=$1
DATA_ROOT=$2
DEST='/Library/Application Support/ZapretMac'
LABEL=io.github.nimbus.engine
PLIST=/Library/LaunchDaemons/$LABEL.plist
ANCHOR=com.apple/zapret-macos
KEEPINIT_FILE=/var/db/zapret-macos.keepinit
ENGINE='/Library/Application Support/ZapretMac/run.sh'

case "$DATA_ROOT" in
    /Users/*/'Library/Application Support/ZapretMac') ;;
    *) echo 'invalid user data path'; exit 1 ;;
esac

/bin/launchctl bootout "system/$LABEL" >/dev/null 2>&1 || true
for plist in /Library/LaunchDaemons/*.plist; do
    [ -f "$plist" ] || continue
    program=$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$plist" 2>/dev/null || true)
    case "$program" in
        "$ENGINE")
            old=$(/usr/libexec/PlistBuddy -c 'Print :Label' "$plist" 2>/dev/null || true)
            if [ -n "$old" ]; then
                /bin/launchctl bootout "system/$old" >/dev/null 2>&1 || true
            fi
            /bin/rm -f "$plist"
            ;;
    esac
done
/sbin/pfctl -a "$ANCHOR" -F all >/dev/null 2>&1 || true
/usr/bin/pkill -9 -x utunws2 >/dev/null 2>&1 || true
/usr/bin/pkill -9 -x utunws >/dev/null 2>&1 || true
/bin/mkdir -p "$DEST"
/usr/bin/rsync -a --delete "$SOURCE/" "$DEST/"
/usr/bin/touch "$DEST/ipset-any.txt"
/usr/sbin/chown -R root:wheel "$DEST"
/bin/chmod 755 "$DEST/install.sh" "$DEST/run.sh" "$DEST/restart.sh" "$DEST/stop.sh" "$DEST/test-strategies.sh" "$DEST/update-app.sh" "$DEST/watchdog.sh" "$DEST/diagnose.sh" "$DEST/upgrade-payload.sh" "$DEST/dns-guard.sh" "$DEST/uninstall.sh" "$DEST/bin/utunws2"
/usr/bin/find "$DEST/lua" -type f -name '*.lua' -exec /bin/chmod 644 {} + 2>/dev/null || true
if [ -f "$SOURCE/engine-generation" ]; then
    /usr/bin/install -m 0644 "$SOURCE/engine-generation" "$DATA_ROOT/engine-generation"
    OWNER_UID=$(/usr/bin/stat -f %u "$DATA_ROOT")
    /usr/sbin/chown "$OWNER_UID" "$DATA_ROOT/engine-generation" 2>/dev/null || true
fi
/usr/bin/sed "s|@DATA_ROOT@|$DATA_ROOT|g" "$DEST/io.github.nimbus.engine.plist.in" > "$PLIST"
/usr/sbin/chown root:wheel "$PLIST"
/bin/chmod 644 "$PLIST"
if [ ! -s "$KEEPINIT_FILE" ]; then
    /usr/sbin/sysctl -n net.inet.tcp.keepinit > "$KEEPINIT_FILE"
    /bin/chmod 600 "$KEEPINIT_FILE"
fi
/usr/sbin/sysctl -w net.inet.tcp.keepinit=7000 >/dev/null
/bin/launchctl enable "system/$LABEL"
I=0
while ! /bin/launchctl bootstrap system "$PLIST"; do
    I=$((I + 1))
    if [ "$I" -gt 10 ]; then
        /bin/sh "$DEST/stop.sh"
        exit 1
    fi
    sleep 0.5
done
/bin/launchctl kickstart -k "system/$LABEL"

I=0
while ! /sbin/ifconfig utun50 >/dev/null 2>&1; do
    I=$((I + 1))
    if [ "$I" -gt 100 ]; then
        /bin/sh "$DEST/stop.sh"
        echo 'utunws2 did not stay running' >&2
        /usr/bin/tail -40 "$DEST/engine.log" >&2 2>/dev/null || true
        exit 1
    fi
    sleep 0.1
done
