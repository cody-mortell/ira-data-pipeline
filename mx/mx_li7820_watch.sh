#!/bin/bash
# mx_li7820_watch.sh
# first edit: 11-15-2026
# last edit: 12-10-2026
#
# every 15 min (mx-li7820-watch.timer)
# checks eosLink is still connected to the LI-7820 (port 1883)
# one note when it drops, one when it's back

# site, MX and drive folders are in config.sh
source "$(dirname "$0")/config.sh" || exit 1

# this file is here while it's down, so I only get one email
DOWN="$HOME/mx_upload/li7820_down"
mkdir -p "$HOME/mx_upload"

NOW=$(date "+%Y-%m-%d %H:%M %Z")
NAME="${SITE}_li7820_$(date +%Y%m%d_%H%M%S).txt"

if ss -tn | grep ESTAB | grep -q ":1883"; then
    CONNECTED="yes"
else
    CONNECTED="no"
fi

# nothing changed
if [ "$CONNECTED" = "yes" ] && [ ! -e "$DOWN" ]; then
    exit 0
fi
if [ "$CONNECTED" = "no" ] && [ -e "$DOWN" ]; then
    exit 0
fi

if [ "$CONNECTED" = "no" ]; then
    echo "LI-7820 not connected, restart eosLink - $SITE $MX - $NOW" > /tmp/$NAME
else
    echo "LI-7820 back - $SITE $MX - $NOW" > /tmp/$NAME
fi

# only change the down file if the note got there, otherwise try again next time
if rclone copyto "/tmp/$NAME" "$STATUS/$NAME"; then
    if [ "$CONNECTED" = "no" ]; then
        touch "$DOWN"
    else
        rm "$DOWN"
    fi
fi
rm /tmp/$NAME
