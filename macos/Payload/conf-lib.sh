#!/bin/sh
# Builds the utunws config run.sh starts the engine with. Sourced, not executed.
# macos/tests/conf-lib-test.sh checks it without root or the engine.

# $1 base dir, $2 lists dir, $3 ipset file, $4 strategy template, $5 Discord media template
# stdout: the strategy, then the always-on Discord media profile, with paths filled in.
# The user's bypass ipset and the Valve exclude are attached right after every "ipset-exclude-user" line.
conf_assemble() {
    {
        /usr/bin/sed -e "s|@BASE@|$1|g" -e "s|@LISTS@|$2|g" -e "s|@IPSET@|$3|g" "$4"
        printf '\n--new\n'
        /usr/bin/sed -e "s|@BASE@|$1|g" -e "s|@LISTS@|$2|g" -e "s|@IPSET@|$3|g" "$5"
    } | /usr/bin/awk -v lists="$2" '
        NF { print }
        /--ipset-exclude=.*ipset-exclude-user\.txt/ {
            print "--ipset=\"" lists "/ipset-all-user.txt\""
            print "--ipset-exclude=\"" lists "/ipset-valve.txt\""
        }
    '
}
