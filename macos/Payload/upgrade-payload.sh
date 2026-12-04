#!/bin/sh
# Sync bundled Payload into /Library/Application Support/ZapretMac and restart the engine if it is installed.
set -eu

SOURCE=$1
DATA_ROOT=$2
DEST='/Library/Application Support/ZapretMac'
LABEL=io.github.nimbus.engine
PLIST=/Library/LaunchDaemons/$LABEL.plist
ENGINE="$DEST/run.sh"

case "$DATA_ROOT" in
    /Users/*/'Library/Application Support/ZapretMac') ;;
    *) echo 'invalid user data path'; exit 1 ;;
esac
[ -d "$SOURCE" ]
[ -x "$SOURCE/bin/utunws2" ] || { echo 'bundled utunws2 missing'; exit 1; }
/bin/mkdir -p "$DATA_ROOT"

/usr/bin/rsync -a --delete "$SOURCE/" "$DEST/"
/usr/bin/touch "$DEST/ipset-any.txt"
/usr/sbin/chown -R root:wheel "$DEST"
/bin/chmod 755 "$DEST/install.sh" "$DEST/run.sh" "$DEST/restart.sh" "$DEST/stop.sh" \
    "$DEST/test-strategies.sh" "$DEST/update-app.sh" "$DEST/watchdog.sh" "$DEST/diagnose.sh" \
    "$DEST/upgrade-payload.sh" "$DEST/bin/utunws2"
/usr/bin/find "$DEST/lua" -type f -name '*.lua' -exec /bin/chmod 644 {} + 2>/dev/null || true

if [ -f "$DEST/io.github.nimbus.engine.plist.in" ]; then
    /usr/bin/sed "s|@DATA_ROOT@|$DATA_ROOT|g" "$DEST/io.github.nimbus.engine.plist.in" > "$PLIST"
    /usr/sbin/chown root:wheel "$PLIST"
    /bin/chmod 644 "$PLIST"
fi

if [ -f "$PLIST" ]; then
    /bin/launchctl enable "system/$LABEL" 2>/dev/null || true
    if /bin/launchctl print "system/$LABEL" >/dev/null 2>&1; then
        /bin/sh "$DEST/restart.sh"
    fi
fi

if [ -f "$SOURCE/engine-generation" ]; then
    /usr/bin/install -m 0644 "$SOURCE/engine-generation" "$DATA_ROOT/engine-generation"
    OWNER_UID=$(/usr/bin/stat -f %u "$DATA_ROOT")
    /usr/sbin/chown "$OWNER_UID" "$DATA_ROOT/engine-generation" 2>/dev/null || true
fi
exit 0