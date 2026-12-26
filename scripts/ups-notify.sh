#!/bin/sh
# Post a UPS event to Discord. Called by the event hooks in /etc/apcupsd, which
# apccontrol runs before its own action. Always exits 0 and is time-limited, so
# a dead network can never hold up a shutdown.
# Usage: ups-notify.sh EVENT
ping=--ping tries=3
case "$1" in
    onbattery)   title="Power failure: server is running on the UPS battery" ;;
    offbattery)  title="Mains power is back" ping= ;;
    doshutdown)  title="UPS battery is low: shutting the server down" tries=1 ;;
    commfailure) title="Lost contact with the UPS (USB)" ;;
    commok)      title="Contact with the UPS restored" ping= ;;
    changeme)    title="UPS battery needs replacing" ;;
    *) echo "unknown event: $1" >&2; exit 0 ;;
esac
# apcupsd starts its hooks with a read-only stdout and stderr. Without this, printing
# "Posted" fails after a successful post, and the loop below posts it again.
exec >/dev/null 2>&1
[ -n "$UPS_TEST" ] && title="[TEST] $title" ping=
body=$(timeout 5 /usr/sbin/apcaccess status 2>&1 | grep -E '^(STATUS|LINEV|LOADPCT|BCHARGE|TIMELEFT|LASTXFER|TONBATT)')
while :; do
    timeout 10 /usr/bin/python3 -I /usr/local/bin/discord-notify.py $ping "$title" "$body" && break
    tries=$((tries - 1))
    [ "$tries" -gt 0 ] || break
    sleep 20
done
exit 0
