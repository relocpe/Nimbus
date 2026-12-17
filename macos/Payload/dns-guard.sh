#!/bin/sh
# Encrypted DNS: points the active network service at Nimbus' resolver on 127.0.0.1 and always puts
# the user's servers back.
#   start <data-root> <app-pid>   (root) start the watcher; it follows <data-root>/dns-want
#   watch <data-root> <app-pid>   (internal) apply or restore on every change of dns-want; restore when the app is gone
#   restore                       put back what the backup holds
#   boot                          (launchd at startup) restore what a crash or power cut left behind
# dns-want holds "on <service>" or "off". The backup is "<service><TAB><servers or Empty>".
set -u

STATE=${NIMBUS_DNS_STATE:-'/Library/Application Support/ZapretMac/dns'}
NS=${NIMBUS_NETWORKSETUP:-/usr/sbin/networksetup}
SELF=${NIMBUS_DNS_SELF:-'/Library/Application Support/ZapretMac/dns-guard.sh'}
PLIST=${NIMBUS_DNS_PLIST:-/Library/LaunchDaemons/io.github.nimbus.dnsguard.plist}
BACKUP=$STATE/backup
PIDFILE=$STATE/watch.pid
TAB=$(printf '\t')

flush() {
    [ -n "${NIMBUS_DNS_STATE:-}" ] && return 0
    /usr/bin/dscacheutil -flushcache >/dev/null 2>&1 || true
    /usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1 || true
}

known_service() {
    "$NS" -listallnetworkservices 2>/dev/null | /usr/bin/sed 1d | /usr/bin/sed 's/^\*//' | /usr/bin/grep -Fxq -- "$1"
}

backup_service() {
    [ -s "$BACKUP" ] || return 1
    /usr/bin/head -n 1 "$BACKUP" | /usr/bin/cut -f 1
}

restore() {
    [ -s "$BACKUP" ] || return 0
    # sh has no locals: restore runs inside apply, so its names differ
    old_service=$(backup_service)
    old_servers=$(/usr/bin/head -n 1 "$BACKUP" | /usr/bin/cut -f 2)
    [ -n "$old_servers" ] || old_servers=Empty
    # one argument per address
    # shellcheck disable=SC2086
    "$NS" -setdnsservers "$old_service" $old_servers >/dev/null 2>&1 || true
    /bin/rm -f "$BACKUP"
    flush
    echo "nimbus: DNS of $old_service restored"
}

apply() {
    service=$1
    known_service "$service" || return 1
    current=$(backup_service || true)
    if [ -n "$current" ] && [ "$current" != "$service" ]; then
        restore
    fi
    if [ ! -s "$BACKUP" ]; then
        servers=$("$NS" -getdnsservers "$service" 2>/dev/null | /usr/bin/grep -E '^[0-9a-fA-F:.]+$' | /usr/bin/grep -vx -e 127.0.0.1 -e ::1 | /usr/bin/tr '\n' ' ' | /usr/bin/sed 's/ *$//')
        [ -n "$servers" ] || servers=Empty
        /bin/mkdir -p "$STATE"
        printf '%s%s%s\n' "$service" "$TAB" "$servers" >"$BACKUP.tmp" && /bin/mv "$BACKUP.tmp" "$BACKUP"
    fi
    "$NS" -setdnsservers "$service" 127.0.0.1 ::1 >/dev/null 2>&1 || return 1
    flush
    echo "nimbus: DNS of $service set to the local resolver"
}

follow() {
    want=$1
    case "$want" in
        on\ *) apply "${want#on }" || restore ;;
        *) restore ;;
    esac
}

write_plist() {
    [ -f "$PLIST" ] && return 0
    /bin/cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>io.github.nimbus.dnsguard</string>
    <key>ProgramArguments</key><array><string>/bin/sh</string><string>$SELF</string><string>boot</string></array>
    <key>RunAtLoad</key><true/>
</dict>
</plist>
EOF
    /bin/chmod 644 "$PLIST" 2>/dev/null || true
}

valid_root() {
    [ -n "${NIMBUS_DNS_STATE:-}" ] && return 0
    case "$1" in
        /Users/*/'Library/Application Support/ZapretMac') return 0 ;;
        *) return 1 ;;
    esac
}

watch() {
    root=$1
    pid=$2
    last=
    while /bin/kill -0 "$pid" 2>/dev/null; do
        want=$(/bin/cat "$root/dns-want" 2>/dev/null || echo off)
        if [ "$want" != "$last" ]; then
            follow "$want"
            last=$want
        fi
        /bin/sleep "${NIMBUS_DNS_TICK:-1}"
    done
    restore
    /bin/rm -f "$PIDFILE"
}

case "${1:-}" in
    start)
        root=${2:?}
        pid=${3:?}
        valid_root "$root" || { echo 'invalid user data path'; exit 1; }
        # the app runs a staged copy; the watcher and the boot job use the one next to the engine
        if [ -z "${NIMBUS_DNS_STATE:-}" ] && [ "$0" != "$SELF" ] && [ -f "$0" ]; then
            /bin/mkdir -p "$(/usr/bin/dirname "$SELF")"
            /bin/cp "$0" "$SELF" && /bin/chmod 755 "$SELF"
        fi
        /bin/mkdir -p "$STATE"
        write_plist
        if [ -s "$PIDFILE" ]; then
            /bin/kill "$(/bin/cat "$PIDFILE")" >/dev/null 2>&1 || true
        fi
        /usr/bin/nohup /bin/sh "$SELF" watch "$root" "$pid" >/dev/null 2>&1 &
        echo $! >"$PIDFILE"
        ;;
    watch) watch "${2:?}" "${3:?}" ;;
    restore|boot) restore ;;
    follow) follow "${2:-off}" ;;
    *) echo "usage: dns-guard.sh start|restore|boot"; exit 2 ;;
esac
