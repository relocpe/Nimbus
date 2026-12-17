#!/bin/sh
# Builds zapret2 engine config for run.sh.

# $1 base, $2 lists, $3 ipset file, $4 strategy template, $5 youtube ws mode,
# $6/$7 game filter tcp/udp ports (12 = off, matches nothing)
conf_assemble() {
    BASE=$1
    LISTS=$2
    IPSET=$3
    TEMPLATE=$4
    YTWS=${5:-ws-disorder}
    GAME_TCP=${6:-12}
    GAME_UDP=${7:-12}
    LUA="$BASE/lua"

    /usr/bin/sed -e "s|@BASE@|$BASE|g" \
        -e "s|@LISTS@|$LISTS|g" \
        -e "s|@LUA@|$LUA|g" \
        -e "s|@IPSET@|$IPSET|g" \
        -e "s|@GAME_FILTER_TCP@|$GAME_TCP|g" \
        -e "s|@GAME_FILTER_UDP@|$GAME_UDP|g" \
        -e "s|\"$LISTS/ipset-all.txt\"|\"$IPSET\"|g" \
        -e "s|$LISTS/ipset-all.txt|$IPSET|g" \
        "$TEMPLATE" | /usr/bin/awk -v ytws="$YTWS" -v lists="$LISTS" -v lua="$LUA" -v ipset="$IPSET" '
BEGIN {
    if (ytws != "disabled") {
        print "--lua-init=@\"" lua "/wssize-compensate.lua\""
        print "--lua-init=@\"" lua "/wssize-retry.lua\""
    }
}
function ytws_profile() {
    if (ytws == "disabled") return
    print "--name=GooglevideoWS"
    print "--filter-tcp=443"
    print "--hostlist-domains=googlevideo.com"
    print "--payload=all"
    print "--in-range=-s1"
    print "--lua-desync=wssize_first_retry"
    print "--lua-desync=wssize_compensate"
    print "--in-range=x"
    print "--lua-desync=wssize:wsize=1:scale=1"
    print "--payload=tls_client_hello"
    if (ytws == "ws-fake") {
        print "--lua-desync=fake:blob=gz:tcp_seq=-10000:tcp_ack=-66000:ip_id=zero:repeats=5"
        print "--lua-desync=multidisorder:pos=1,midsld:ip_id=zero"
    } else if (ytws == "ws-disorder2") {
        print "--lua-desync=multidisorder:pos=1,sld+2,midsld+2,endhost-3:ip_id=zero"
    } else {
        print "--lua-desync=multidisorder:pos=1,midsld-1:ip_id=zero"
    }
    print "--new"
}
function emit_token(tok) {
    sub(/[ \t\r]+$/, "", tok)
    if (tok == "") return
    print tok
    # Telegram WebSocket and DoH hosts of the built-in proxy and DNS ride every domain profile
    if (tok ~ /^--hostlist=.*list-general-user\.txt"?$/)
        print "--hostlist=\"" lists "/list-nimbus.txt\""
    if (tok ~ /ipset-exclude-user\.txt/)
        print "--ipset-exclude=\"" lists "/ipset-valve.txt\""
    # user subnets only widen the IP profiles; in template i they narrowed every domain profile
    if (tok == "--ipset=\"" ipset "\"" || tok == "--ipset=" ipset)
        print "--ipset=\"" lists "/ipset-all-user.txt\""
}
function emit_line(line,    i, n, parts) {
    sub(/^[ \t]+/, "", line)
    sub(/[ \t]+$/, "", line)
    if (line == "" || line ~ /^#/) return
    if (line ~ /^@YOUTUBE_WS_PROFILE@/) { ytws_profile(); return }
    n = split(line, parts, / --/)
    for (i = 1; i <= n; i++) {
        if (i == 1) emit_token(parts[i])
        else emit_token("--" parts[i])
    }
}
{ emit_line($0) }
'
}