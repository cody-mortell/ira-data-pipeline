#!/bin/bash
# check_restarts.sh
# first edit: 11-15-2026
# last edit: 12-10-2026
#
# every 10 min (qaqc-restarts.timer)
# takes the MX notes (restarts, LI-7820) off the drive and emails each one

source "$(dirname "$0")/config.sh" || exit 1

LOG="$BASE/logs/restarts.log"
NEW="$BASE/restarts/new"
SENT="$BASE/restarts/sent"
mkdir -p "$NEW" "$SENT" "$BASE/logs"

rclone move "$STATUS" "$NEW" --include "*_boot_*.txt" --include "*_li7820_*.txt" >> "$LOG" 2>&1

for NOTE in "$NEW"/*.txt; do

    if [ ! -e "$NOTE" ]; then
        continue
    fi

    NAME=$(basename "$NOTE" .txt)
    mkdir -p "$SENT/$NAME"

    # the note is one line, use it for the subject and the email
    cp "$NOTE" "$SENT/$NAME/subject.txt"
    echo "<html><body><p>$(cat "$NOTE")</p></body></html>" > "$SENT/$NAME/report.html"

    # if it doesn't send, the note stays in new and gets tried again
    if python3 "$BASE/scripts/send_report.py" "$SENT/$NAME" "$EMAIL_TO" >> "$LOG" 2>&1; then
        mv "$NOTE" "$SENT/$NAME/"
        echo "$(date) emailed $NAME" >> "$LOG"
    else
        echo "$(date) ERROR couldn't email $NAME" >> "$LOG"
    fi

done
