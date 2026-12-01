#!/bin/sh
set -eu

LABEL=io.github.nimbus.engine
PLIST=/Library/LaunchDaemons/$LABEL.plist
ENGINE='/Library/Application Support/ZapretMac/run.sh'

if [ ! -f "$PLIST" ]; then
    for plist in /Library/LaunchDaemons/*.plist; do
        [ -f "$plist" ] || continue
        program=$(/usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$plist" 2>/dev/null || true)
        case "$program" in
            "$ENGINE")
                PLIST=$plist
                LABEL=$(/usr/libexec/PlistBuddy -c 'Print :Label' "$plist")
                break
                ;;
        esac
    done
fi
if [ ! -f "$PLIST" ]; then exit 0; fi
/bin/launchctl enable "system/$LABEL"
if ! /bin/launchctl print "system/$LABEL" >/dev/null 2>&1; then
    /bin/launchctl bootstrap system "$PLIST"
fi
/bin/launchctl kickstart -k "system/$LABEL"
