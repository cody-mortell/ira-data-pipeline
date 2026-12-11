#!/usr/bin/env python3
# usf2csv.py
# first edit: 02-20-2026
# last edit: 12-10-2026
#
# turns eosMX .USF files into one csv, closed chamber rows only
# notes on the USF format are in docs/usf2csv.md
#
#   python3 usf2csv.py <folder> [<folder> ...] out.csv

import csv
import os
import re
import sys
from datetime import datetime
from zoneinfo import ZoneInfo

# settings
TZ = ZoneInfo("America/New_York")
MAX_GAP = 30        # s between files, closer than this = same closure can continue
MAX_BAD = 0.01      # more broken lines than this = skip the file

# the end of the header says which layout it is
HEADER_END = {
    "A": "2 66 LI-7820 2 66 67 81 LI850 2 80 83 0",
    "B": "2 66 LI-7820 4 77 78 66 67 81 LI850 4 93 94 80 83 0",
}
N_FIELDS = {"A": 65, "B": 73}

# where things are in each row (python counts from 0)
TIME = 0
CHAMBER = 1
MX = 3
PORT = 4
STATE = 5
PHASE = 6
AIR_TEMP = 8
PRESSURE = 9
VOLUME = 33
AREA = 34
TUBING = 35
FIELD37 = 36

# the analyzer part is different in A and B
GAS = {
    "A": {"st7820": 55, "n2o": 56, "h2o_7820": 58, "st850": 60, "co2": 61, "h2o_850": 63},
    "B": {"st7820": 55, "n2o": 60, "h2o_7820": 62, "st850": 64, "co2": 69, "h2o_850": 71},
}

COLUMNS = [
    "source_folder", "source_file", "mp_serial", "format_version",
    "measurement_id", "MeasurementNumber", "EpochTime(s)", "ChamberNumber", "chamber_serial",
    "state_code", "phase_code", "partial_measurement", "duration_s",
    "CO2(ppm)", "CH4(ppm)", "N2O(ppm)", "H2O_LI7820(%)", "H2O_LI850(%)",
    "LI7820_status", "LI850_status",
    "air_temp_C", "pressure_kPa", "AirTemp_t0(K)", "Pressure_t0(kPa)",
    "SurfaceArea(m^2)", "footprint_cm2", "chamber_volume_cm3", "tubing_length_m", "usf_field37",
    "StartDate", "StartTime", "StartUTCOffset",
    "TDR_VWC(%)", "TDR_SoilTemp(C)", "TDR_Permittivity",
    "TDR2_VWC(%)", "TDR2_SoilTemp(C)", "TDR2_Permittivity",
    "LI7820_var77", "LI7820_var78", "LI850_var93", "LI850_var94",
]

total = {"rows": 0, "measurements": 0, "partial": 0}


def log(text):
    print(text, file=sys.stderr)


def open_usf(path):
    return open(path, encoding="ascii", errors="replace")


def good_row(row, layout, mx):
    if len(row) != N_FIELDS[layout]:
        return False
    if not row[TIME].isdigit() or row[MX] != mx:
        return False
    # both soil sensor slots always have a 3 here
    return row[19] == "3" and row[24] == "3"


# read through a file once to see what it is. returns None if it can't be used
def check_file(path):
    with open_usf(path) as f:
        line = f.readline()
        row = line.split()
        if len(row) == 0:
            log(f"SKIP {path}: empty")
            return None

        layout = None
        has_header = line.startswith("~2 ")
        if has_header:
            names = re.findall("<(.*?)>", line)
            mx = names[1] if len(names) > 1 else ""
            for x in HEADER_END:
                if " ".join(row).endswith(" " + HEADER_END[x]):
                    layout = x
        else:
            # no header (SD card damage), go by the number of fields
            mx = row[MX] if len(row) > MX else ""
            for x in N_FIELDS:
                if len(row) == N_FIELDS[x]:
                    layout = x
            f.seek(0)

        if layout is None:
            log(f"SKIP {path}: don't know this layout")
            return None

        good = 0
        bad = 0
        for line in f:
            row = line.split()
            if len(row) == 0:
                continue
            if good_row(row, layout, mx):
                if good == 0:
                    first = int(row[TIME])
                last = int(row[TIME])
                good += 1
            else:
                bad += 1

    if good == 0:
        log(f"SKIP {path}: no data")
        return None
    if bad > 2 and bad > MAX_BAD * (good + bad):
        log(f"SKIP {path}: {bad} of {good + bad} lines are broken")
        return None

    log(f"OK {path}: {mx}, layout {layout}, {good} rows, {bad} broken lines skipped")
    return {"path": path, "mx": mx, "layout": layout, "has_header": has_header,
            "first": first, "last": last}


# only trust a file with no header if the file before or after it has the same layout
def drop_bad_headerless(files):
    keep = []
    for i, f in enumerate(files):
        if not f["has_header"]:
            before = [x["layout"] for x in files[:i] if x["has_header"]]
            after = [x["layout"] for x in files[i + 1:] if x["has_header"]]
            if f["layout"] not in before[-1:] + after[:1]:
                log(f"SKIP {f['path']}: no header, doesn't match the files around it")
                continue
            log(f"NOTE {f['path']}: no header, read as layout {f['layout']}")
        keep.append(f)
    return keep


# closure = list of (file, row). cut_start / cut_end = it's at the edge of a gap in the data
def write_closure(out, closure, number, cut_start, cut_end):
    # stop after phase 2, the rest is post-purge
    rows = []
    ended = False
    for f, row in closure:
        if row[PHASE] == "2":
            ended = True
        elif ended:
            break
        rows.append((f, row))

    # nothing but post-purge
    phases = set(row[PHASE] for f, row in rows)
    if phases <= {"0", "12", "14"}:
        return False

    first = rows[0][1]
    partial = (cut_start and first[PHASE] != "3") or (cut_end and not ended)

    # start to the first phase 2 row, or the last row if there isn't one
    end = rows[-1][1]
    for f, row in rows:
        if row[PHASE] == "2":
            end = row
            break
    duration = int(end[TIME]) - int(first[TIME])

    start = datetime.fromtimestamp(int(first[TIME]), TZ)
    offset = start.strftime("%z")
    start_cols = [start.strftime("%Y-%m-%d"), start.strftime("%H:%M:%S"), offset[:3] + ":" + offset[3:]]

    temp_t0 = "%.6f" % (float(first[AIR_TEMP]) + 273.15)
    pressure_t0 = "%.6f" % float(first[PRESSURE])

    for f, row in rows:
        gas = GAS[f["layout"]]
        version = f["layout"]
        if not f["has_header"]:
            version = version + "_noheader"

        soil = row[20:23] + row[25:28]
        soil = ["" if x == "-0.000" else x for x in soil]

        extra = ["", "", "", ""]
        if f["layout"] == "B":
            extra = [row[56], row[58], row[65], row[67]]

        out.writerow([
            os.path.dirname(f["path"]), os.path.basename(f["path"]), f["mx"], version,
            f["mx"] + "_" + first[TIME], number, row[TIME], row[PORT], row[CHAMBER],
            row[STATE], row[PHASE], int(partial), duration,
            row[gas["co2"]], "", row[gas["n2o"]], row[gas["h2o_7820"]], row[gas["h2o_850"]],
            row[gas["st7820"]], row[gas["st850"]],
            row[AIR_TEMP], row[PRESSURE], temp_t0, pressure_t0,
            "%.6f" % (float(row[AREA]) / 10000), row[AREA], row[VOLUME], row[TUBING], row[FIELD37],
        ] + start_cols + soil + extra)

    total["rows"] += len(rows)
    total["measurements"] += 1
    total["partial"] += int(partial)
    return True


# all the files from one MX, in order, read like one long file
def parse_mx(files, out):
    number = 1
    closure = []
    cut_start = False
    last_time = None      # last record of the files already done

    for f in files:
        first_row = True
        with open_usf(f["path"]) as usf:
            for line in usf:
                row = line.split()
                if not good_row(row, f["layout"], f["mx"]):
                    continue

                # already have it from another copy
                time = int(row[TIME])
                if last_time is not None and time <= last_time:
                    continue

                # is there a gap between this file and the last one
                gap = False
                if first_row:
                    first_row = False
                    gap = last_time is None or time - last_time > MAX_GAP

                # state 11 = closed, 10 = open. a few 10s inside a closure are ok
                same = (len(closure) > 0 and not gap
                        and row[PORT] == closure[0][1][PORT]
                        and row[CHAMBER] == closure[0][1][CHAMBER])
                if same and row[STATE] in ("10", "11"):
                    closure.append((f, row))
                    continue

                # closure is over
                if len(closure) > 0:
                    if write_closure(out, closure, number, cut_start, gap):
                        number += 1
                    closure = []

                if row[STATE] == "11":
                    closure = [(f, row)]
                    cut_start = gap

        if last_time is None or f["last"] > last_time:
            last_time = f["last"]

    if len(closure) > 0:
        write_closure(out, closure, number, cut_start, True)


if len(sys.argv) < 3 or not sys.argv[-1].endswith(".csv"):
    sys.exit("python3 usf2csv.py <folder> [<folder> ...] out.csv")
folders = sys.argv[1:-1]
out_file = sys.argv[-1]

# check every file, sort them by MX
by_mx = {}
n_files = 0
for i, folder in enumerate(folders):
    for name in sorted(os.listdir(folder)):
        if not name.lower().endswith(".usf"):
            continue
        n_files += 1
        f = check_file(os.path.join(folder, name))
        if f is not None:
            # same start time = first folder wins, then the one that isn't a "name (1).USF" copy
            f["order"] = (f["first"], i, " (" in name)
            by_mx.setdefault(f["mx"], []).append(f)

n_parsed = 0
with open(out_file, "w", newline="") as o:
    out = csv.writer(o)
    out.writerow(COLUMNS)
    for mx in sorted(by_mx):
        files = sorted(by_mx[mx], key=lambda f: f["order"])
        files = drop_bad_headerless(files)
        parse_mx(files, out)
        n_parsed += len(files)

log(f"Summary: {n_parsed} file(s) parsed, {n_files - n_parsed} skipped, "
    f"{total['measurements']} measurements ({total['partial']} partial), {total['rows']} rows")
