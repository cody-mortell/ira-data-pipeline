#!/bin/bash
# pull_new.sh
# first edit: 02-20-2026
# last edit: 12-10-2026
#
# runs every hour on soilnode (pull-new.timer)
# gets new files off the drive, checks them, adds them to the manifest, parses them

source "$(dirname "$0")/config.sh" || exit 1
mkdir -p "$BASE/logs" "$BASE/manifest" "$BASE/all"

# stop if the last run is still going
exec 9> "$BASE/.pull_new.lock"
if ! flock -n 9; then
    echo "$(date) still running from last time, skipping" >> "$LOG"
    exit 0
fi

echo "===== $(date) pull_new start" >> "$LOG"
TMP=$(mktemp -d)

for SITE in $SITES; do

    USF="$BASE/usf/$SITE"
    CSV="$BASE/csv/$SITE"
    MANIFEST="$BASE/manifest/${SITE}_manifest.csv"
    mkdir -p "$USF" "$CSV"


    #download
    if ! rclone copy "$RAW/$SITE" "$USF" --include "*.USF.gz" >> "$LOG" 2>&1; then
        echo "ERROR $SITE: couldn't copy from the drive, skipping" >> "$LOG"
        continue
    fi

    # the manifest on the drive is the real one, get it every time
    if ! rclone lsf "$RAW" > "$TMP/list.txt" 2>> "$LOG"; then
        echo "ERROR $SITE: can't see $RAW, skipping" >> "$LOG"
        continue
    fi
    if grep -q "^${SITE}_manifest.csv" "$TMP/list.txt"; then
        if ! rclone copyto "$RAW/${SITE}_manifest.csv" "$MANIFEST" >> "$LOG" 2>&1; then
            echo "ERROR $SITE: couldn't get the manifest, skipping" >> "$LOG"
            continue
        fi
    else
        # new site
        printf "%s\r\n" "$MANIFEST_HEADER" > "$MANIFEST"
    fi


    #check new files + add to manifest
    NEW=0
    for GZ in "$USF"/*.USF.gz; do

        NAME=$(basename "$GZ")

        if [ ! -e "$GZ" ] || grep -q ",$NAME," "$MANIFEST"; then
            continue
        fi

        # de_MP20250033_20261120T1300Z_0123.USF.gz
        if ! echo "$NAME" | grep -qE "^${SITE}_MP[0-9]+_([0-9]{8}T[0-9]{4}Z|nodata)_[0-9]+(_dup[0-9a-f]+)?\.USF\.gz$"; then
            echo "WARNING $SITE: $NAME isn't named right, skipping it" >> "$LOG"
            continue
        fi
        MX=$(echo "$NAME" | cut -d_ -f2)
        COUNTER=$(echo "$NAME" | cut -d_ -f4 | cut -d. -f1)

        if ! gzip -dc "$GZ" > "$TMP/new.USF" 2>> "$LOG"; then
            echo "ERROR $SITE: $NAME is damaged, will download it again next run" >> "$LOG"
            rm -f "$GZ"
            continue
        fi

        MD5=$(md5sum < "$TMP/new.USF" | cut -d' ' -f1)
        BYTES=$(stat -c %s "$TMP/new.USF")
        BYTES_GZ=$(stat -c %s "$GZ")

        # every record starts with a 10 digit unix time
        grep -aoE "^[0-9]{10}\s" "$TMP/new.USF" > "$TMP/times.txt"
        N=$(wc -l < "$TMP/times.txt")

        if [ "$N" -gt 0 ]; then
            STATUS="written"
            FIRST=$(date -u -d "@$(head -n 1 "$TMP/times.txt")" "+%F %T")
            LAST=$(date -u -d "@$(tail -n 1 "$TMP/times.txt")" "+%F %T")
        else
            STATUS="nodata"
            FIRST=""
            LAST=""
        fi

        if grep -q ",$MD5," "$MANIFEST"; then
            STATUS="duplicate"
            echo "WARNING $SITE: $NAME is a copy of a file that's already there" >> "$LOG"
        fi

        ROW="$(date -u +%FT%TZ),$STATUS,$NAME,MX,eosMX_log_${MX}_${COUNTER}.USF,$MX,$COUNTER"
        ROW="$ROW,$FIRST,$LAST,$N,$MD5,$BYTES,$BYTES_GZ,added by soilnode"
        printf "%s\r\n" "$ROW" >> "$MANIFEST"
        echo "$SITE: added $NAME ($STATUS)" >> "$LOG"
        NEW=$((NEW + 1))

    done


    #parse
    # one csv per file, the morning email uses these. only need the last 40 days
    CUTOFF=$(date -u -d "$EMAIL_DAYS days ago" "+%F %T")
    for NAME in $(awk -F, -v cutoff="$CUTOFF" '$2 == "written" && $8 >= cutoff { print $3 }' "$MANIFEST"); do

        GZ="$USF/$NAME"
        OUT="$CSV/${NAME%.USF.gz}.csv"

        if [ ! -e "$GZ" ] || [ -e "$OUT" ]; then
            continue
        fi

        # the parser reads a whole folder, so give it a folder with one file
        rm -rf "$TMP/one"
        mkdir "$TMP/one"
        gzip -dc "$GZ" > "$TMP/one/${NAME%.gz}"

        if python3 "$PARSER" "$TMP/one" "$TMP/one.csv" 2> "$TMP/parser.log"; then
            mv "$TMP/one.csv" "$OUT"
            echo "$SITE: parsed $NAME" >> "$LOG"
        else
            cat "$TMP/parser.log" >> "$LOG"
            echo "ERROR $SITE: couldn't parse $NAME" >> "$LOG"
        fi

    done


    #put the manifest back
    if [ "$NEW" -gt 0 ]; then
        if rclone copyto "$MANIFEST" "$RAW/${SITE}_manifest.csv" >> "$LOG" 2>&1; then
            echo "$SITE: manifest uploaded, $NEW new" >> "$LOG"
        else
            echo "ERROR $SITE: manifest upload failed, will try again next run" >> "$LOG"
        fi
        # tells build_all.sh there's something new
        touch "$BASE/all/${SITE}.new"
    fi

done

rm -rf "$TMP"
echo "===== $(date) pull_new done" >> "$LOG"

"$(dirname "$0")/build_all.sh"

find "$BASE/logs" -name "*.log" -mtime +"$KEEP_LOGS_DAYS" -delete
rclone copy "$BASE/logs" "$LOGS_DRIVE" --max-age 2d >> "$LOG" 2>&1
