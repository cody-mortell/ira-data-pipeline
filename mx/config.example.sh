# settings for the MX scripts
# first edit: 2-12-2026
# last edit: 12-10-2026

SITE="de"
MX="MP20250000"

# where the eosMX software puts the USF files
SRC="/home/Eosense/eosMX_Log_Files"

# drive folders. gdrive_lab = the rclone remote, spaces are fine
DEST="gdrive_lab:my project/raw-data/chamber/$SITE"
STATUS="gdrive_lab:my pipeline/logs/status"

# only looks at USF files from the last 3 days. MX was off longer than that = make it bigger for one run
DAYS=3
