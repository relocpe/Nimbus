#!/bin/sh
# Stops Nimbus, restores DNS and pf, removes LaunchDaemons, system payload, and user settings.
set -eu

DATA_ROOT=${1:-}
DEST='/Library/Application Support/ZapretMac'
ENGINE_LABEL=io.github.nimbus.engine
ENGINE_PLIST=/Library/LaunchDaemons/$ENGINE_LABEL.plist
DNS_LABEL=io.github.nimbus.dnsguard
DNS_PLIST=/Library/LaunchDaemons/$DNS_LABEL.plist
ENGINE='/Library/Application Support/ZapretMac/run.sh'
SCRIPT_DIR=$(/usr/bin/dirname "$0")

case "$DATA_ROOT" in
    /Users/*/'Library/Application Support/ZapretMac') ;;
    *) echo 'invalid user data path' >&2; exit 1 ;;
esac

# Stop dns-guard watcher and restore user DNS before removing files
if [ -s "$DEST/dns/watch.pid" ]; then
    /bin/kill "$(/bin/cat "$DEST/dns/watch.pid" 2>/dev/null || true)" >/dev/null 2>&1 || true
fi
if [ -f "$SCRIPT_DIR/dns-guard.sh" ]; then
    /bin/sh "$SCRIPT_DIR/dns-guard.sh" restore >/dev/null 2>&1 || true
elif [ -f "$DEST/dns-guard.sh" ]; then
    /bin/sh "$DEST/dns-guard.sh" restore >/dev/null 2>&1 || true
fi
/bin/launchctl bootout "system/$DNS_LABEL" >/dev/null 2>&1 || true
/bin/rm -f "$DNS_PLIST"

# Stop engine, flush pf anchor, restore pf token and keepinit
if [ -f "$SCRIPT_DIR/stop.sh" ]; then
    /bin/sh "$SCRIPT_DIR/stop.sh" >/dev/null 2>&1 || true
elif [ -f "$DEST/stop.sh" ]; then
    /bin/sh "$DEST/stop.sh" >/dev/null 2>&1 || true
fi

# Remove engine LaunchDaemon and any legacy plists pointing at ZapretMac/run.sh
/bin/launchctl bootout "system/$ENGINE_LABEL" >/dev/null 2>&1 || true
/bin/rm -f "$ENGINE_PLIST"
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

/bin/rm -rf "$DEST"
/bin/rm -rf "$DATA_ROOT"
exit 0
