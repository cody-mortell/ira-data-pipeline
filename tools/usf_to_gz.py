#!/usr/bin/env python3
# usf_to_gz.py
# first edit: 11-20-2026
# last edit: 12-10-2026
#
# for old USF files. zips + renames them the same way the MX does, and makes the manifest
# only reads the originals, never changes them. ok to run again, finished files get skipped
#
#   python3 usf_to_gz.py <site> <folder> [<folder> ...] <out folder>

import csv
import gzip
import hashlib
import os
import re
import sys
from datetime import datetime, timezone

COLUMNS = ["run_utc", "status", "new_name", "original_folder", "original_name",
           "mp_serial", "counter", "first_utc", "last_utc", "n_records",
           "md5_usf", "bytes_usf", "bytes_gz", "note"]


def utc(seconds, how):
    return datetime.fromtimestamp(seconds, timezone.utc).strftime(how)


if len(sys.argv) < 4:
    sys.exit("python3 usf_to_gz.py <site> <folder> [<folder> ...] <out folder>")
site = sys.argv[1]
folders = sys.argv[2:-1]
out_folder = sys.argv[-1]
manifest = os.path.join(out_folder, site + "_manifest.csv")

os.makedirs(out_folder, exist_ok=True)

# files that are already done
done = {}
if os.path.exists(manifest):
    with open(manifest, newline="") as f:
        for row in csv.DictReader(f):
            if row["status"] != "duplicate" and row["new_name"] != "":
                done[row["md5_usf"]] = row["new_name"]
else:
    with open(manifest, "w", newline="") as f:
        csv.writer(f).writerow(COLUMNS)

for folder in folders:
    for name in sorted(os.listdir(folder)):
        if not name.lower().endswith(".usf"):
            continue

        path = os.path.join(folder, name)
        with open(path, "rb") as f:
            data = f.read()
        md5 = hashlib.md5(data).hexdigest()

        # every record starts with a 10 digit unix time
        times = re.findall(rb"^(\d{10})\s", data, re.MULTILINE)

        # eosMX_log_MP20250033_0123.USF
        mx = re.search(r"MP\d+", name)
        mx = mx.group() if mx else "MPunknown"
        counter = re.search(r"MP\d+_(\d+)", name)
        counter = counter.group(1) if counter else "x"

        row = {"run_utc": utc(datetime.now().timestamp(), "%Y-%m-%dT%H:%M:%SZ"),
               "original_folder": os.path.abspath(folder), "original_name": name,
               "mp_serial": mx, "counter": counter, "n_records": len(times),
               "md5_usf": md5, "bytes_usf": len(data)}

        if len(times) > 0:
            first = int(times[0])
            last = int(times[-1])
            row["first_utc"] = utc(first, "%Y-%m-%d %H:%M:%S")
            row["last_utc"] = utc(last, "%Y-%m-%d %H:%M:%S")
            row["status"] = "written"
            stamp = utc(first, "%Y%m%dT%H%MZ")
        else:
            row["status"] = "nodata"
            stamp = "nodata"

        new_name = f"{site}_{mx}_{stamp}_{counter}.USF.gz"

        if md5 in done:
            row["status"] = "duplicate"
            row["new_name"] = done[md5]
        else:
            # same name but different data, keep both
            if new_name in done.values():
                new_name = new_name.replace(".USF.gz", f"_dup{md5[:8]}.USF.gz")
                row["status"] = "conflict"
                row["note"] = "same start time as another file, different data"

            new_path = os.path.join(out_folder, new_name)
            with gzip.open(new_path, "wb") as f:
                f.write(data)

            # unzip it again to make sure it's the same
            with gzip.open(new_path, "rb") as f:
                if f.read() != data:
                    sys.exit(f"{new_name} didn't zip right, delete it and run again")

            row["new_name"] = new_name
            row["bytes_gz"] = os.path.getsize(new_path)
            done[md5] = new_name

        with open(manifest, "a", newline="") as f:
            csv.DictWriter(f, COLUMNS).writerow(row)
        print(row["status"], name, "->", row["new_name"])
