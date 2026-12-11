#!/bin/bash
# mx_boot_alert.sh
# first edit: 11-15-2026
# last edit: 12-10-2026
#
# runs 5 min after every boot (mx-boot-alert.timer)
# puts a note on the drive saying the MX restarted, soilnode emails it

# site, MX and drive folders are in config.sh
source "$(dirname "$0")/config.sh" || exit 1

BOOTED=$(uptime -s)
TIME=$(date -d "$BOOTED" "+%Y-%m-%d %H:%M %Z")
NAME="${SITE}_boot_$(date -d "$BOOTED" +%Y%m%d_%H%M%S).txt"

# was it shut down properly before this, or did it just lose power/crash
PREV=$(last -x -n 2 reboot shutdown | sed -n 2p | awk '{print $1}')
if [ "$PREV" = "shutdown" ]; then
    HOW="clean shutdown"
else
    HOW="NO clean shutdown (power or crash)"
fi

echo "MX restart - $SITE $MX - $TIME - $HOW" > /tmp/$NAME

# no internet yet = fails, systemd tries again in 10 min
if rclone copyto "/tmp/$NAME" "$STATUS/$NAME"; then
    rm /tmp/$NAME
else
    exit 1
fi
