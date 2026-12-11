#!/bin/bash
# build_all.sh
# first edit: 02-20-2026
# last edit: 12-10-2026
#
# makes one big csv per site from every "written" file in the manifest
# pull_new.sh runs this, it only does something if there were new files
# parses all the files together so closures split between two files get put back together
#
# by hand:  ./build_all.sh de

source "$(dirname "$0")/config.sh" || exit 1
mkdir -p "$BASE/logs" "$BASE/all/archive"

exec 8> "$BASE/.build_all.lock"
if ! flock -n 8; then
    echo "$(date) build_all is already running, skipping" >> "$LOG"
    exit 0
fi

# site given by hand = build it even if nothing is new
if [ -n "$1" ]; then
    SITES="$1"
    touch "$BASE/all/$1.new"
fi

for SITE in $SITES; do

    FLAG="$BASE/all/${SITE}.new"
    ALL="$BASE/all/${SITE}_all.csv"
    ARCHIVE="$BASE/all/archive"
    MANIFEST="$BASE/manifest/${SITE}_manifest.csv"
    NEWNAME="${SITE}_${VERSION}_$(date +%m%d%Y)"

    FILES=$(awk -F, '$2 == "written" { print $3 }' "$MANIFEST")

    # nothing new (or nothing at all)
    if [ -z "$FILES" ]; then
        continue
    fi
    if [ -e "$ALL" ] && [ ! -e "$FLAG" ]; then
        continue
    fi
    rm -f "$FLAG"

    echo "===== $(date) build_all $SITE start" >> "$LOG"


    #unzip everything
    TMP=$(mktemp -d)
    mkdir "$TMP/usf"
    for NAME in $FILES; do
        if [ -e "$BASE/usf/$SITE/$NAME" ]; then
            gzip -dc "$BASE/usf/$SITE/$NAME" > "$TMP/usf/${NAME%.gz}"
        else
            echo "WARNING $SITE: $NAME is in the manifest but not on soilnode" >> "$LOG"
        fi
    done


    #parse
    if ! python3 "$PARSER" "$TMP/usf" "$TMP/all.csv" 2> "$TMP/all.log"; then
        cat "$TMP/all.log" >> "$LOG"
        echo "ERROR $SITE: parser failed, kept the old csv" >> "$LOG"
        touch "$FLAG"
        rm -rf "$TMP"
        continue
    fi
    mv "$TMP/all.csv" "$ALL"
    mv "$TMP/all.log" "$BASE/all/${SITE}_all.log"
    rm -rf "$TMP"
    echo "$SITE: $(grep "^Summary" "$BASE/all/${SITE}_all.log")" >> "$LOG"


    #keep the last few on soilnode
    gzip -c "$ALL" > "$ARCHIVE/$NEWNAME.csv.gz"
    for OLD in $(ls -t "$ARCHIVE/${SITE}_${VERSION}_"*.csv.gz | tail -n +$((KEEP_ARCHIVE + 1))); do
        rm -f "$OLD"
    done


    #upload
    if ! rclone copyto "$ARCHIVE/$NEWNAME.csv.gz" "$ALL_CSV/$NEWNAME.csv.gz" >> "$LOG" 2>&1; then
        echo "ERROR $SITE: upload failed, will try again next run" >> "$LOG"
        touch "$FLAG"
        continue
    fi
    rclone copyto "$BASE/all/${SITE}_all.log" "$LOGS_DRIVE/$NEWNAME.log" >> "$LOG" 2>&1
    echo "$SITE: $NEWNAME.csv.gz uploaded" >> "$LOG"

    # only the newest one stays on the drive
    for OLD in $(rclone lsf "$ALL_CSV" --include "${SITE}_${VERSION}_*" 2>> "$LOG"); do
        if [ "$OLD" != "$NEWNAME.csv.gz" ]; then
            rclone deletefile "$ALL_CSV/$OLD" >> "$LOG" 2>&1
        fi
    done
    for OLD in $(rclone lsf "$LOGS_DRIVE" --include "${SITE}_${VERSION}_*" 2>> "$LOG"); do
        if [ "$OLD" != "$NEWNAME.log" ]; then
            rclone deletefile "$LOGS_DRIVE/$OLD" >> "$LOG" 2>&1
        fi
    done

    echo "===== $(date) build_all $SITE done" >> "$LOG"
done
