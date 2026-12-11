#!/bin/bash
# daily_email.sh
# first edit: 02-20-2026
# last edit: 12-10-2026
#
# every morning (qaqc-email.timer)
# gets the MX snapshots, makes the email (daily_email.R), sends it

source "$(dirname "$0")/config.sh" || exit 1

OUT="$BASE/email/$(date +%F)"
ELOG="$BASE/logs/email.log"
mkdir -p "$OUT" "$BASE/logs"
echo "===== $(date) daily email start" >> "$ELOG"

# snapshot = last ~30 min the MX logged. parse it so R can read it
for SITE in $SITES; do
    rm -f "$OUT/${SITE}_latest.csv"
    if rclone copyto "$STATUS/${SITE}_latest.USF.gz" "$OUT/${SITE}_latest.USF.gz" >> "$ELOG" 2>&1; then
        TMP=$(mktemp -d)
        mkdir "$TMP/usf"
        gzip -dc "$OUT/${SITE}_latest.USF.gz" > "$TMP/usf/${SITE}_latest.USF"
        python3 "$PARSER" "$TMP/usf" "$OUT/${SITE}_latest.csv" 2>> "$ELOG"
        rm -rf "$TMP"
    else
        echo "no snapshot for $SITE" >> "$ELOG"
    fi
done

if ! Rscript "$BASE/scripts/daily_email.R" "$BASE" "$OUT" >> "$ELOG" 2>&1; then
    echo "ERROR daily_email.R failed, no email" >> "$ELOG"
    exit 1
fi

if ! python3 "$BASE/scripts/send_report.py" "$OUT" "$EMAIL_TO" >> "$ELOG" 2>&1; then
    echo "ERROR sending failed" >> "$ELOG"
    exit 1
fi

# old emails after 30 days
find "$BASE/email" -mindepth 1 -maxdepth 1 -type d -mtime +30 -exec rm -rf {} +

echo "===== $(date) daily email done" >> "$ELOG"
