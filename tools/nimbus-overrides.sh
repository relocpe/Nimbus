#!/bin/sh
# Nimbus changes on top of Flowseal strategies. Runs after every sync and can be run again safely:
#  - "Domain Quic" also takes list-google (youtube.com over QUIC is only in that list)
#  - ALT5 from Flowseal has no "Discord Media" profile, Nimbus adds the same one the other strategies use
#  - Google domains over TCP: the "Youtube" profile on list-google, unless Domain TLS already takes that list
# Usage: nimbus-overrides.sh file.conf.in...
set -eu

for FILE in "$@"; do
    TMP="$FILE.tmp.$"
    NEED_YOUTUBE=1
    if grep -q '^--name="Youtube"' "$FILE" \
        || awk '/^--name="Domain TLS"/ { t = 1; next } /^--new/ { t = 0 } t && /list-google\.txt/ { f = 1 } END { exit !f }' "$FILE"; then
        NEED_YOUTUBE=0
    fi
    awk -v need_youtube="$NEED_YOUTUBE" '
        function flush_quic() {
            for (i = 1; i <= n; i++) {
                print buf[i]
                if (!has_google && buf[i] ~ /list-general-user\.txt/) {
                    print "--hostlist=\"@LISTS@/list-google.txt\" "
                    has_google = 1
                    added = 1
                }
            }
            if (!has_google) {
                print "--hostlist=\"@LISTS@/list-google.txt\" "
            }
            n = 0
        }
        /^--name="Youtube"/ { seen_youtube = 1 }
        /^--name="Domain TLS"/ && need_youtube == 1 && !seen_youtube {
            print "--name=\"Youtube\" "
            print "--filter-tcp=443 "
            print "--hostlist=\"@LISTS@/list-google.txt\" "
            print "--payload=tls_client_hello "
            print "--lua-desync=multisplit:pos=1:seqovl=681:seqovl_pattern=tls_google:ip_id=zero "
            print "--new "
            print ""
            seen_youtube = 1
        }
        /^--name="Domain Quic"/ { in_quic = 1; has_google = 0; n = 0 }
        in_quic {
            if ($0 ~ /^--new/) {
                # keep the list block together: flush up to the --import/--payload lines
                flush_quic()
                in_quic = 0
                print
                next
            }
            if ($0 ~ /list-google\.txt/) has_google = 1
            buf[++n] = $0
            next
        }
        { print }
    ' "$FILE" >"$TMP"
    if cmp -s "$FILE" "$TMP"; then rm -f "$TMP"; else mv "$TMP" "$FILE"; fi
done

# Flowseal ALT5 has no Discord Media profile; put it back after Discord Voice
for FILE in "$@"; do
    [ "$(basename "$FILE")" = general-alt5.conf.in ] || continue
    grep -q '^--name="Discord Media"' "$FILE" && continue
    grep -q '^--name="Discord Voice"' "$FILE" || continue
    TMP="$FILE.tmp.$"
    awk '
        { print }
        /^--name="Discord Voice"/ { voice = 1 }
        voice && /^--new/ && !done {
            print ""
            print "--name=\"Discord Media\" "
            print "--filter-tcp=2053,2083,2087,2096,8443 "
            print "--hostlist-domains=discord.media "
            print "--payload=tls_client_hello "
            print "--lua-desync=fake:blob=tls_google:tcp_ts=-600000:repeats=6 "
            print "--new "
            done = 1
            voice = 0
        }
    ' "$FILE" >"$TMP"
    mv "$TMP" "$FILE"
done
