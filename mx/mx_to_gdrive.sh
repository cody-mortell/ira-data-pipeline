#!/bin/bash
# mx_to_gdrive.sh
# first edit: 01-01-2026
# last edit: 12-10-2026
#
# runs every 6 h on the MX (mx-to-gdrive.timer)
# zips each finished USF, renames it, puts it on the drive
# plus a little snapshot of the file still being written
# never changes the USF files

set -u

# settings. site, MX and drive folders are in config.sh
source "$(dirname "$0")/config.sh" || exit 1
QUIET_MIN=10
WORK="$HOME/mx_upload"

mkdir -p "$WORK/gz"
mkdir -p "$WORK/logs"

LOG="$WORK/logs/mx_to_gdrive_$(date +%F).log"
echo "===== $(date) start" >> "$LOG"

ERRORS=0
NOW=$(date +%s)

# newest file = the one still being written, leave it alone
NEWEST=$(ls -t "$SRC"/*"$MX"*.USF 2> /dev/null | head -n 1)

if [ -z "$NEWEST" ]; then
    echo "ERROR no USF files for $MX in $SRC" >> "$LOG"
    exit 1
fi


#zip
for F in "$SRC"/*"$MX"*.USF; do

    NAME=$(basename "$F")

    if [ "$F" = "$NEWEST" ]; then
        continue
    fi

    # minutes since it last changed
    CHANGED=$(stat -c %Y "$F")
    AGE_MIN=$(( (NOW - CHANGED) / 60 ))

    # older than DAYS, already done
    if [ "$AGE_MIN" -gt $(( DAYS * 24 * 60 )) ]; then
        continue
    fi

    # changed in the last few min, might still be writing
    if [ "$AGE_MIN" -lt "$QUIET_MIN" ]; then
        continue
    fi

    # first record time for the name (10 digit unix time at the start of the line)
    # file dates on the MX are junk and the counter resets, so use this
    FIRST=$(awk '$1 ~ /^[0-9]+$/ && length($1) == 10 { print $1; exit }' "$F")

    if [ -n "$FIRST" ]; then
        STAMP=$(date -u -d "@$FIRST" +%Y%m%dT%H%MZ)
    else
        STAMP="nodata"
    fi

    # eosMX_log_MP20250033_0123.USF -> 0123
    COUNTER=$(basename "$F" .USF | awk -F_ '{ print $NF }')

    GZ="$WORK/gz/${SITE}_${MX}_${STAMP}_${COUNTER}.USF.gz"

    if [ -f "$GZ" ]; then
        continue
    fi

    # gzip -c leaves the USF alone
    gzip -c "$F" > "$GZ.tmp"

    # only keep the zip if it unzips back to the same thing
    MD5_USF=$(md5sum < "$F")
    MD5_ZIP=$(gzip -dc "$GZ.tmp" | md5sum)

    if [ "$MD5_USF" = "$MD5_ZIP" ]; then
        mv "$GZ.tmp" "$GZ"
        echo "zipped $NAME -> $(basename "$GZ")" >> "$LOG"
    else
        rm -f "$GZ.tmp"
        echo "ERROR zip check failed for $NAME, will try again next run" >> "$LOG"
        ERRORS=$((ERRORS + 1))
    fi

done


#upload
# .done next to a zip = already on the drive
for GZ in "$WORK"/gz/"${SITE}"_*.USF.gz; do

    if [ ! -e "$GZ" ]; then
        continue
    fi

    if [ -e "$GZ.done" ]; then
        continue
    fi

    # --ignore-existing so it never overwrites raw data on the drive
    if rclone copyto "$GZ" "$DEST/$(basename "$GZ")" --ignore-existing >> "$LOG" 2>&1; then
        touch "$GZ.done"
        echo "uploaded $(basename "$GZ")" >> "$LOG"
    else
        echo "ERROR upload failed for $(basename "$GZ"), will try again next run" >> "$LOG"
        ERRORS=$((ERRORS + 1))
    fi

done


#snapshot
# header + last 600 records (~30 min), same name every time
SNAP="$WORK/${SITE}_latest.USF"
head -n 1 "$NEWEST" > "$SNAP"
tail -n +2 "$NEWEST" | tail -n 600 >> "$SNAP"
gzip -c "$SNAP" > "$SNAP.gz"

if rclone copyto "$SNAP.gz" "$STATUS/${SITE}_latest.USF.gz" >> "$LOG" 2>&1; then
    echo "snapshot uploaded ($(basename "$NEWEST"))" >> "$LOG"
else
    echo "ERROR snapshot upload failed" >> "$LOG"
    ERRORS=$((ERRORS + 1))
fi


#clean up
# logs after 10 days
find "$WORK/logs" -name "*.log" -mtime +10 -delete

# zips 10 days after they went up. ones that never went up stay
for DONE in "$WORK"/gz/*.USF.gz.done; do
    if [ ! -e "$DONE" ]; then
        continue
    fi
    if [ -n "$(find "$DONE" -mtime +10)" ]; then
        rm -f "${DONE%.done}"
        rm -f "$DONE"
    fi
done


if [ "$ERRORS" -gt 0 ]; then
    echo "===== $(date) done, with $ERRORS error(s)" >> "$LOG"
    exit 1
fi

echo "===== $(date) done" >> "$LOG"
